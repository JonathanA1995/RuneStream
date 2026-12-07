local M = {}

local CHANNELS_KEY_PREFIX = "runestream.channels."
local TOAST_ENABLED_KEY = "runestream.toastEnabled"
local TOAST_SOUND_KEY = "runestream.toastSound"
local TOAST_SOUND_ID_KEY = "runestream.toastSoundId"
local BORDERLESS_CHAT_KEY = "runestream.borderlessChat"
local DEFAULTS_SEEDED_KEY = "runestream.defaultsSeeded"
local TWITCH_PLUGIN_TOKEN_KEY = "runestream.twitchPluginToken"
local TWITCH_CONNECTED_LOGIN_KEY = "runestream.twitchConnectedLogin"
local STREAMER_LIVE_KEY = "runestream.streamerLive"
local HIDE_WORLD_KEY = "runestream.hideWorld"
local HIDE_GROUP_INFO_KEY = "runestream.hideGroupInfo"

local streamerLiveOverride = nil

local function channelsKey(platform)
    return CHANNELS_KEY_PREFIX .. platform
end

function M.channels(platform)
    local data = PersistentDB:GetStructuredData(channelsKey(platform))
    if type(data) ~= "table" then
        return {}
    end
    return data
end

function M.setChannels(platform, list)
    PersistentDB:SetStructuredData(channelsKey(platform), list)
end

function M.findChannel(platform, channel)
    for _, entry in ipairs(M.channels(platform)) do
        if entry.channel == channel then
            return entry
        end
    end
    return nil
end

function M.addChannel(platform, channel, group)
    local list = M.channels(platform)
    for _, entry in ipairs(list) do
        if entry.channel == channel then
            return list
        end
    end
    list[#list + 1] = { channel = channel, notify = true, chatOpen = false, group = group }
    M.setChannels(platform, list)
    return list
end

function M.seedDefaults()
    if PersistentDB:GetBool(DEFAULTS_SEEDED_KEY) == true then
        return
    end
    PersistentDB:SetBool(DEFAULTS_SEEDED_KEY, true)

    M.addChannel("twitch", "runescape", "runescape")
    M.addChannel("youtube", "@runescape", "runescape")
end

function M.removeChannel(platform, channel)
    local list = M.channels(platform)
    local kept = {}
    for _, entry in ipairs(list) do
        if entry.channel ~= channel then
            kept[#kept + 1] = entry
        end
    end
    M.setChannels(platform, kept)
    return kept
end

function M.setNotify(platform, channel, notify)
    local list = M.channels(platform)
    for _, entry in ipairs(list) do
        if entry.channel == channel then
            entry.notify = notify
        end
    end
    M.setChannels(platform, list)
    return list
end

function M.setChatOpen(platform, channel, chatOpen)
    local list = M.channels(platform)
    for _, entry in ipairs(list) do
        if entry.channel == channel then
            entry.chatOpen = chatOpen
        end
    end
    M.setChannels(platform, list)
    return list
end

function M.toastEnabled()
    return PersistentDB:GetBool(TOAST_ENABLED_KEY) ~= false
end

function M.setToastEnabled(value)
    PersistentDB:SetBool(TOAST_ENABLED_KEY, value)
end

function M.toastSoundEnabled()
    return PersistentDB:GetBool(TOAST_SOUND_KEY) ~= false
end

function M.setToastSoundEnabled(value)
    PersistentDB:SetBool(TOAST_SOUND_KEY, value)
end

function M.toastSoundID()
    local value = PersistentDB:GetString(TOAST_SOUND_ID_KEY)
    if type(value) ~= "string" or not value:match("^%d+$") then
        return tostring(id.Sound.ARCH_INFO_POPUP)
    end
    return value
end

function M.setToastSoundID(value)
    PersistentDB:SetString(TOAST_SOUND_ID_KEY, value)
end

function M.borderlessChat()
    return PersistentDB:GetBool(BORDERLESS_CHAT_KEY) == true
end

function M.setBorderlessChat(value)
    PersistentDB:SetBool(BORDERLESS_CHAT_KEY, value)
end

local function readString(key)
    local value = PersistentDB:GetString(key)
    if value == nil or value == "" then
        return nil
    end
    return value
end

function M.twitchPluginToken()
    return readString(TWITCH_PLUGIN_TOKEN_KEY)
end

function M.twitchConnectedLogin()
    return readString(TWITCH_CONNECTED_LOGIN_KEY)
end

function M.setTwitchConnection(login, token)
    PersistentDB:SetString(TWITCH_CONNECTED_LOGIN_KEY, login or "")
    PersistentDB:SetString(TWITCH_PLUGIN_TOKEN_KEY, token or "")
end

function M.clearTwitchConnection()
    PersistentDB:SetString(TWITCH_CONNECTED_LOGIN_KEY, "")
    PersistentDB:SetString(TWITCH_PLUGIN_TOKEN_KEY, "")
    M.setStreamerLive(false)
end

function M.streamerLive()
    if streamerLiveOverride ~= nil then
        return streamerLiveOverride
    end
    return PersistentDB:GetBool(STREAMER_LIVE_KEY) == true
end

function M.setStreamerLive(value)
    PersistentDB:SetBool(STREAMER_LIVE_KEY, value == true)
end

function M.streamerLiveOverride()
    return streamerLiveOverride
end

function M.setStreamerLiveOverride(value)
    streamerLiveOverride = value
end

function M.hideWorld()
    return PersistentDB:GetBool(HIDE_WORLD_KEY) == true
end

function M.setHideWorld(value)
    PersistentDB:SetBool(HIDE_WORLD_KEY, value == true)
end

function M.hideGroupInfo()
    return PersistentDB:GetBool(HIDE_GROUP_INFO_KEY) == true
end

function M.setHideGroupInfo(value)
    PersistentDB:SetBool(HIDE_GROUP_INFO_KEY, value == true)
end

return M
