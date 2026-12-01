local M = {}

local settings = require("core/settings")
local api = require("core/api")
local overhead = require("modules/overhead")

local TICKS_PER_SECOND = 50
local POLL_INTERVAL_TICKS = TICKS_PER_SECOND * 3
local SETTINGS_REFRESH_INTERVAL_TICKS = TICKS_PER_SECOND * 30

local tickCounter = 0
local polling = false
local cursor

local eventSettingsCache
local fetchingSettings = false

local function resolveField(fields, path)
    local value = fields
    for part in path:gmatch("[^%.]+") do
        if type(value) ~= "table" then
            return nil
        end
        value = value[part]
    end
    return value
end

local function resolveTemplate(template, event)
    local text = template:gsub("{viewerName}", event.viewer_name or "")
    text = text:gsub("{fields%.([%w%.]+)}", function(path)
        local value = resolveField(event.fields, path)
        if value == nil then
            return ""
        end
        return tostring(value)
    end)
    return text
end

local function dispatch(event)
    if eventSettingsCache == nil then
        return
    end

    local config = eventSettingsCache[event.kind]
    if config == nil or not config.enabled then
        return
    end

    local text = resolveTemplate(config.template or "", event)

    if config.toast then
        pcall(function()
            prettyui.AchievementPopup.show({
                title = "Twitch",
                text = text,
                sound = settings.toastSoundEnabled(),
            })
        end)
    end

    if config.chatbox then
        pcall(function()
            Chat.AddMessage(text)
        end)
    end

    if config.overhead then
        overhead.show(text)
    end

    if config.twitch_chat then
        local token = settings.twitchPluginToken()
        if token ~= nil then
            api.sendTwitchChat(token, text, function() end)
        end
    end
end

local function refreshSettings()
    if fetchingSettings then
        return
    end
    local token = settings.twitchPluginToken()
    if token == nil then
        return
    end

    fetchingSettings = true
    api.fetchSettings(token, function(result, data)
        fetchingSettings = false
        if result.ok and type(data) == "table" then
            eventSettingsCache = data
        end
    end)
end

function M.init() end

function M.tick()
    tickCounter = tickCounter + 1
    overhead.tick()

    if tickCounter % SETTINGS_REFRESH_INTERVAL_TICKS == 0 or (eventSettingsCache == nil and tickCounter % TICKS_PER_SECOND == 0) then
        refreshSettings()
    end

    if tickCounter % POLL_INTERVAL_TICKS ~= 0 then
        return
    end
    if polling then
        return
    end

    local login = settings.twitchConnectedLogin()
    if login == nil then
        return
    end

    polling = true
    api.pollEvents(login, cursor, function(result, data)
        polling = false
        if not result.ok or data == nil then
            return
        end

        if cursor ~= nil and data.events ~= nil then
            for _, event in ipairs(data.events) do
                local ok, err = pcall(dispatch, event)
                if not ok then
                    pcall(function()
                        PersistentDB:SetString("debug.lastError.notificationDispatch", tostring(err))
                    end)
                end
            end
        end
        cursor = data.next_cursor
    end)
end

function M.shutdown()
    overhead.shutdown()
end

function M.close()
    M.shutdown()
end

return M
