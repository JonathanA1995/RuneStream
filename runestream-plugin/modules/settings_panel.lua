local M = {}

local settings = require("core/settings")
local api = require("core/api")
local panel = require("modules/panel")

local STATE_ID = "runestream:settings"
local TICKS_PER_SECOND = 50

local view
local parentComponent
local mounting = false
local tickCounter = 0

local connecting = false
local pairingCode
local pairingUri
local pairingError
local pairingPollIntervalTicks = TICKS_PER_SECOND * 3
local nextPollTick = 0

local render
local build
local teardown
local startConnect
local pollPairing
local disconnectTwitch

startConnect = function()
    connecting = true
    pairingError = nil
    pairingCode = nil
    pairingUri = nil
    api.pairStart(function(result, data)
        if not result.ok or data == nil then
            connecting = false
            pairingError = "Could not reach the relay."
            render()
            return
        end
        pairingCode = data.code
        pairingUri = data.verification_uri
        pairingPollIntervalTicks = math.max(50, (data.poll_interval or 3) * TICKS_PER_SECOND)
        nextPollTick = tickCounter + pairingPollIntervalTicks
        render()
    end)
    render()
end

pollPairing = function()
    if pairingCode == nil then
        return
    end
    local code = pairingCode
    api.pairStatus(code, function(result, data)
        if pairingCode ~= code then
            return
        end
        if not result.ok or data == nil then
            return
        end
        if data.status == "completed" then
            settings.setTwitchConnection(data.broadcasterLogin, data.pluginToken)
            connecting = false
            pairingCode = nil
            pairingUri = nil
            render()
        elseif data.status == "expired" or data.status == "error" then
            connecting = false
            pairingCode = nil
            pairingUri = nil
            pairingError = data.error or "The connection attempt expired. Try again."
            render()
        end
    end)
end

disconnectTwitch = function()
    local token = settings.twitchPluginToken()
    settings.clearTwitchConnection()
    render()
    if token ~= nil then
        api.pairDisconnect(token, function() end)
    end
end

local function buildTwitchConnection(host)
    host:AddTitle({
        text = "Twitch Connection",
        font = id.Font.CINZEL_13PT_BOLD,
        height = 20,
        maxLines = 1,
        x = 0,
        width = 0,
        widthAnchor = 1,
    })

    local login = settings.twitchConnectedLogin()
    if login ~= nil then
        host:AddText({
            text = "Connected as " .. login,
            colour = 0x5FD35AFF,
            height = 18,
            maxLines = 1,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
        host:AddSimpleButton("Disconnect", function()
            disconnectTwitch()
        end, {
            marginTop = 4,
            x = 0,
            width = 100,
            height = 24,
        })
        return
    end

    if pairingCode ~= nil then
        host:AddText({
            text = "Open this page and approve access: " .. tostring(pairingUri),
            height = 48,
            maxLines = 3,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
        return
    end

    if connecting then
        host:AddText({
            text = "Connecting...",
            height = 18,
            maxLines = 1,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
        return
    end

    if pairingError ~= nil then
        host:AddText({
            text = pairingError,
            colour = 0xD9503AFF,
            height = 18,
            maxLines = 2,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
    end

    host:AddSimpleButton("Connect to Twitch", function()
        startConnect()
    end, {
        marginTop = 4,
        x = 0,
        width = 140,
        height = 24,
    })

    if settings.twitchConnectedLogin() ~= nil then
        host:AddText({
            text = "Configure follow/sub/raid notifications from your Twitch Creator Dashboard, under this Extension's settings.",
            height = 32,
            maxLines = 2,
            marginTop = 6,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
    end
end

build = function(parent)
    local host = prettyui.SimpleView.new(parent, {
        categoryID = "auto",
        width = 0,
        height = 0,
        widthAnchor = 1,
        heightAnchor = 1,
        layout = { startY = 8, paddingLeft = 8, paddingRight = 8, paddingBottom = 8, rowGap = 4 },
    })

    host:AddTitle({
        text = "RuneStream",
        font = id.Font.CINZEL_15PT_BOLD,
        height = 24,
        maxLines = 1,
        alignHorizontal = ui.AlignMode.CENTRE,
        x = 0,
        width = 0,
        widthAnchor = 1,
    })

    host:AddCheckboxButton({
        {
            text = "Show a toast when a followed streamer goes live",
            value = "toast",
            selected = settings.toastEnabled(),
        },
    }, {
        marginTop = 10,
        x = 0,
        width = 0,
        widthAnchor = 1,
        onChange = function(_control, _values, _value, selected)
            settings.setToastEnabled(selected)
            render()
        end,
    })

    host:AddCheckboxButton({
        {
            text = "Play a sound with that toast",
            value = "sound",
            selected = settings.toastSoundEnabled(),
            disabled = not settings.toastEnabled(),
        },
    }, {
        marginTop = 4,
        x = 0,
        width = 0,
        widthAnchor = 1,
        onChange = function(_control, _values, _value, selected)
            settings.setToastSoundEnabled(selected)
        end,
    })

    buildTwitchConnection(host)

    local savedSoundID = settings.toastSoundID()
    host:AddText({
        text = "Sound:",
        marginTop = 12,
        width = 60,
        height = 30,
        maxLines = 1,
        alignVertical = ui.AlignMode.CENTRE,
    })

    local useIDButton
    local playSoundButton
    local soundIDField
    soundIDField = host:AddTextField({
        text = savedSoundID,
        placeholder = "Sound ID",
        maxLength = 10,
        width = 130,
        inline = true,
        columnGap = 6,
        onChange = function(_field, _reason, value)
            value = type(value) == "string" and value or ""
            local containsNonDigit = value:find("%D") ~= nil
            if containsNonDigit then
                soundIDField:SetText(value:gsub("%D", ""), false)
            end
            local hasValue = value ~= "" and not containsNonDigit
            if useIDButton ~= nil then
                useIDButton:SetDisabled(not hasValue)
            end
            if playSoundButton ~= nil then
                playSoundButton:SetDisabled(not hasValue)
            end
        end,
    })

    local function enteredSoundID()
        local value = soundIDField:GetText()
        if type(value) ~= "string" or not value:match("^%d+$") then
            return nil
        end
        local numericID = tonumber(value)
        if numericID ~= nil and numericID >= 0 and numericID == math.floor(numericID) then
            return numericID
        end
        return nil
    end

    local hasSavedID = savedSoundID:match("^%d+$") ~= nil
    useIDButton = host:AddSimpleButton("Use ID", function()
        local numericID = enteredSoundID()
        if numericID ~= nil then
            settings.setToastSoundID(tostring(numericID))
        end
    end, { inline = true, width = 82, height = 30, marginTop = 4, columnGap = 6, disabled = not hasSavedID })

    playSoundButton = host:AddSimpleButton("Play sound", function()
        local soundID = enteredSoundID()
        if soundID ~= nil then
            pcall(function()
                audio.Play(soundID)
            end)
        end
    end, { inline = true, width = 120, height = 30, marginTop = 4, disabled = not hasSavedID })

    host:AddSimpleButton(
        "Test notification",
        function()
            prettyui.AchievementPopup.show({
                title = "RuneStream",
                text = "This is a test go-live notification.",
                sound = settings.toastSoundEnabled(),
                soundID = settings.toastSoundEnabled() and (enteredSoundID() or tonumber(settings.toastSoundID()))
                    or nil,
            })
        end,
        { x = -90, xAnchor = 0.5, width = 180, marginTop = 8 }
    )

    host:AddSimpleButton(
        "Chat preview",
        function()
            panel.openChatPreview()
        end,
        { x = -90, xAnchor = 0.5, width = 180, marginTop = 4 }
    )

    host:SetScrollable(true)
    view = host
end

teardown = function()
    local current = view
    view = nil
    if current ~= nil then
        pcall(function()
            current:Destroy()
        end)
    end
end

render = function()
    if parentComponent == nil then
        return
    end

    teardown()
    local ok = pcall(build, parentComponent)
    if not ok then
        teardown()
    end
end

local function onSettingsLayer(event)
    parentComponent = event.component
    teardown()
    mounting = true
end

function M.init()
    Event.SettingsLayerReady.Subscribe(STATE_ID, onSettingsLayer)
end

function M.tick()
    if mounting then
        mounting = false
        render()
    end

    tickCounter = tickCounter + 1

    if pairingCode ~= nil and tickCounter >= nextPollTick then
        nextPollTick = tickCounter + pairingPollIntervalTicks
        pollPairing()
    end
end

function M.shutdown()
    teardown()
    parentComponent = nil
end

function M.close()
    Event.SettingsLayerReady.Unsubscribe(STATE_ID)
    M.shutdown()
end

return M
