local M = {}

local settings = require("core/settings")
local api = require("core/api")
local request = require("core/request")
local twitchAssetIndex = require("modules/twitch_asset_index")

local LAYER_ID = "runestream:panel:layer"

local PLATFORMS = { "twitch", "youtube" }
local PLATFORM_LABEL = { twitch = "Twitch", youtube = "YouTube" }

local TICKS_PER_SECOND = 50
local LIVE_CHECK_INTERVAL_TICKS = TICKS_PER_SECOND * 5
local CHAT_POLL_INTERVAL_TICKS = math.floor(TICKS_PER_SECOND / 4)
local CHAT_HISTORY_LIMIT = 500

local PANEL_WIDTH = 320
local HEADER_HEIGHT = 32
local FILTER_TABS_HEIGHT = 26
local FOOTER_HEIGHT = 32
local SPLITTER_HEIGHT = 2
local ROW_HEIGHT = 17
local STATUS_COL_WIDTH = 96
local ACTIONS_COL_WIDTH = 34

local COLOUR = {
    panelBg = 0x0E0C09FF,
    subRowBg = 0x15110CFF,
    activeTabBg = 0x1F1912FF,
    rowHover = 0x221C14FF,
    rowSelected = 0x2E2518FF,
    buttonBg = 0x2A2116FF,
    borderOuter = 0x3A2F20FF,
    borderInner = 0x2A2219FF,
    controlBorder = 0x5A4A30FF,
    nameLive = 0xF2E6C8FF,
    textBase = 0xD8CDB4FF,
    textSecondary = 0xC9BC9CFF,
    tabInactive = 0xA99878FF,
    textMuted = 0x8C7A58FF,
    gold = 0xE0A23AFF,
    teal = 0x4FC7BEFF,
    live = 0x5FD35AFF,
    offline = 0xD9503AFF,
    twitchColour = 0x9B6BE8FF,
    youtubeColour = 0xE0413AFF,
    twitchInactive = 0x7A6A9AFF,
    youtubeInactive = 0x9A5A54FF,
    chatBlue = 0x4A9DE0FF,
    chatBlueDisabled = 0x3D5A70FF,
}

local SMALL_FONT = id.Font.MUSEO_SANS_11PT_REGULAR

local view
local parentComponent
local mounting = false
local streamersPageRef

local function key(platform, channel)
    return platform .. "|" .. channel
end

local function splitKey(k)
    local platform, channel = k:match("^(.-)|(.*)$")
    return platform, channel
end

local function currentPageWidth(page)
    local ok, value = pcall(function()
        return page.root.width
    end)
    if ok and type(value) == "number" and value > 0 then
        return value
    end
    return PANEL_WIDTH
end

local function resource(name)
    local resources = Plugin.resources
    if resources == nil then
        return nil
    end
    return resources[name] or resources[name .. ".png"]
end

local function resourcePath(path)
    local current = Plugin.resources
    if current == nil then
        return nil
    end

    local ok, result = pcall(function()
        for part in path:gmatch("[^/]+") do
            local name = part:gsub("%.png$", "")
            current = current[name] or current[part] or current[name .. ".png"]
            if current == nil then
                return nil
            end
        end
        return current
    end)
    return ok and result or nil
end

local function formatViewers(n)
    if n == nil then
        return nil
    end
    if n < 1000 then
        return tostring(n)
    end
    local thousands = n / 1000
    if thousands == math.floor(thousands) then
        return math.floor(thousands) .. "k"
    end
    return string.format("%.1f", thousands) .. "k"
end

local function hexColourToRgba(hex)
    if type(hex) ~= "string" then
        return nil
    end
    local digits = hex:match("^#?(%x%x%x%x%x%x)$")
    if digits == nil then
        return nil
    end
    return tonumber(digits, 16) * 0x100 + 0xFF
end

local filter = "All"
local selected
local hideOffline = false
local adding = false
local draftText = ""
local openChatKey

local liveStatus = {}
local addedLiveCheckSlots = {}
local chatMessages = {}
local chatCursor = {}
local chatBusy = {}
local chatRowComponents = {}
local chatEmoteAnimations = {}
local chatWindow

local streamersComponents = {}
local liveCheckSlot = request.slot()
local tickCounter = 0

local render
local build
local teardown
local buildStreamers
local addChannel
local removeChannel
local toggleAlert
local toggleChat
local closeChatWindow
local pollLiveStatus
local pollChat
local fireLiveToast

local function allChannels()
    local result = {}
    for _, platform in ipairs(PLATFORMS) do
        for _, entry in ipairs(settings.channels(platform)) do
            result[#result + 1] = {
                platform = platform,
                channel = entry.channel,
                entry = entry,
                key = key(platform, entry.channel),
            }
        end
    end
    return result
end

local function filteredAndSorted()
    local items = {}
    for _, item in ipairs(allChannels()) do
        local platformLabel = PLATFORM_LABEL[item.platform]
        if filter == "All" or filter == platformLabel then
            item.status = liveStatus[item.key]
            local isLive = item.status ~= nil and item.status.isLive == true
            if not (hideOffline and not isLive) then
                items[#items + 1] = item
            end
        end
    end
    table.sort(items, function(a, b)
        local aLive = a.status ~= nil and a.status.isLive == true
        local bLive = b.status ~= nil and b.status.isLive == true
        if aLive ~= bLive then
            return aLive
        end
        if aLive then
            local av = (a.status and a.status.viewerCount) or 0
            local bv = (b.status and b.status.viewerCount) or 0
            if av ~= bv then
                return av > bv
            end
        end
        return a.channel:lower() < b.channel:lower()
    end)
    return items
end

local function checkAddedChannel(platform, channel)
    local channelKey = key(platform, channel)
    local previousSlot = addedLiveCheckSlots[channelKey]
    if previousSlot ~= nil then
        previousSlot.cancel()
    end

    local slot = request.slot()
    addedLiveCheckSlots[channelKey] = slot
    slot.hold(api.check({ { platform = platform, channel = channel } }, function(result, list)
        if addedLiveCheckSlots[channelKey] ~= slot then
            return
        end
        slot.release()
        addedLiveCheckSlots[channelKey] = nil
        if not result.ok then
            pcall(function()
                PersistentDB:SetString("debug.addedChannelCheck", tostring(result.message))
            end)
            buildStreamers()
            return
        end

        for _, entry in ipairs(list) do
            local statusKey = key(entry.platform, entry.channel)
            local isLive = entry.is_live == true
            local previous = liveStatus[statusKey]
            local wentLive = (previous == nil or previous.isLive ~= true) and isLive
            liveStatus[statusKey] = {
                isLive = isLive,
                title = entry.title,
                viewerCount = entry.viewer_count,
            }
            if wentLive then
                fireLiveToast(entry.platform, entry.channel)
            end
        end
        buildStreamers()
    end))
end

addChannel = function(platform)
    local text = draftText:gsub("^%s*(.-)%s*$", "%1")
    if text == "" then
        return
    end
    local isNewChannel = settings.findChannel(platform, text) == nil
    settings.addChannel(platform, text)
    draftText = ""
    adding = false
    if isNewChannel then
        checkAddedChannel(platform, text)
    else
        pollLiveStatus()
    end
    buildStreamers()
end

removeChannel = function()
    if selected == nil then
        return
    end
    local platform, channel = splitKey(selected)
    settings.removeChannel(platform, channel)
    liveStatus[selected] = nil
    if openChatKey == selected then
        closeChatWindow()
    end
    selected = nil
    buildStreamers()
end

toggleAlert = function(item)
    settings.setNotify(item.platform, item.channel, not item.entry.notify)
    buildStreamers()
end

local function resetChatHistory(messagesKey)
    chatMessages[messagesKey] = nil
    chatCursor[messagesKey] = nil
    chatBusy[messagesKey] = nil
end

local function clearChatRows()
    for _, component in ipairs(chatRowComponents) do
        pcall(function()
            component:Destroy()
        end)
    end
    chatRowComponents = {}
    chatEmoteAnimations = {}
end

local function badgeResource(channel, badge)
    local setID = type(badge) == "table" and (badge.set_id or badge.setId)
    local badgeID = type(badge) == "table" and badge.id
    if type(setID) ~= "string" or type(badgeID) ~= "string" then
        return nil
    end

    local setName = setID:lower():gsub("[^a-z0-9_]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    local localBadge = resourcePath("twitch/channels/" .. channel .. "/badges/" .. setName .. "/" .. badgeID .. ".png")
    return localBadge or resourcePath("twitch/global/badges/" .. setName .. "/" .. badgeID .. ".png")
end

local function utf8CharacterWidth(firstByte)
    if firstByte >= 0xF0 and firstByte <= 0xF4 then
        return 4
    elseif firstByte >= 0xE0 and firstByte <= 0xEF then
        return 3
    elseif firstByte >= 0xC2 and firstByte <= 0xDF then
        return 2
    end
    return 1
end

local function utf8ByteOffset(text, character)
    local byte = 1
    local current = 1
    while byte <= #text and current < character do
        byte = byte + utf8CharacterWidth(text:byte(byte))
        current = current + 1
    end
    return byte
end

local function utf8CharacterCount(text)
    local count = 0
    local byte = 1
    while byte <= #text do
        byte = byte + utf8CharacterWidth(text:byte(byte))
        count = count + 1
    end
    return count
end

local function utf8Slice(text, firstCharacter, lastCharacter)
    if firstCharacter > lastCharacter then
        return ""
    end

    local firstByte = utf8ByteOffset(text, firstCharacter)
    local nextByte = utf8ByteOffset(text, lastCharacter + 1)
    return text:sub(firstByte, nextByte - 1)
end

local function addChatText(text, colour, inline)
    if text == "" then
        return
    end
    chatRowComponents[#chatRowComponents + 1] = chatWindow:AddText({
        text = text,
        inline = inline == true,
        colour = colour,
    })
end

local function addChatSprite(image, options)
    local size = options.size or 20
    local spacer = chatWindow:AddText({
        text = "",
        inline = options.inline == true,
        width = size,
        height = size,
        columnGap = options.columnGap,
    })
    local ok, sprite = pcall(function()
        if type(prettyui.NewComponent) == "function" then
            return prettyui.NewComponent(ui.Sprite, chatWindow.content)
        end
        return ui.Sprite.new(chatWindow.content)
    end)
    if not ok or sprite == nil then
        pcall(function()
            spacer:Destroy()
        end)
        return false
    end

    sprite:SetPos(spacer.x, spacer.y + math.floor((24 - size) / 2))
    sprite:SetSize(size, size)
    sprite.sprite = image
    sprite.clickthrough = true
    chatRowComponents[#chatRowComponents + 1] = spacer
    chatRowComponents[#chatRowComponents + 1] = sprite
    return sprite
end

local function addChatEmotes(message, channel)
    local text = message.text or ""
    local count = utf8CharacterCount(text)
    local cursor = 1
    for _, emote in ipairs(message.emotes or {}) do
        local first = (tonumber(emote.start) or -1) + 1
        local last = (tonumber(emote["end"]) or -1) + 1
        if first >= cursor and last >= first and last <= count then
            addChatText(utf8Slice(text, cursor, first - 1), nil, true)
            local emoteAssets = twitchAssetIndex.channels[channel]
                and twitchAssetIndex.channels[channel][emote.id]
                or twitchAssetIndex.global[emote.id]
            local frames = {}
            for _, frame in ipairs((emoteAssets and emoteAssets.frames) or {}) do
                local image = resourcePath(frame.path)
                if image ~= nil then
                    frames[#frames + 1] = {
                        image = image,
                        durationMs = math.max(20, tonumber(frame.durationMs) or 100),
                    }
                end
            end

            if #frames > 0 then
                local sprite = addChatSprite(frames[1].image, {
                    size = 20,
                    inline = true,
                    columnGap = 2,
                })
                if sprite == false then
                    addChatText(utf8Slice(text, first, last), nil, true)
                elseif #frames > 1 then
                    chatEmoteAnimations[#chatEmoteAnimations + 1] = {
                        sprite = sprite,
                        frames = frames,
                        frameIndex = 1,
                        elapsedMs = 0,
                    }
                end
            end
            cursor = last + 1
        end
    end
    addChatText(utf8Slice(text, cursor, count), nil, true)
end

local SCROLL_BOTTOM_THRESHOLD = 24

local function isNearChatBottom()
    if chatWindow == nil or chatWindow._scroll == nil then
        return true
    end
    local scroll = chatWindow._scroll
    local maxScroll = math.max(0, (scroll.scrollHeight or 0) - (scroll.height or 0))
    return maxScroll <= 0 or (scroll.scrollY or 0) >= maxScroll - SCROLL_BOTTOM_THRESHOLD
end

local function renderChatMessages()
    if chatWindow == nil then
        return
    end
    local stickToBottom = isNearChatBottom()
    local previousScrollY = (chatWindow._scroll and chatWindow._scroll.scrollY) or 0
    clearChatRows()

    local messages = chatMessages[openChatKey] or {}
    local platform, channel = splitKey(openChatKey)
    if #messages == 0 then
        chatRowComponents[1] = chatWindow:AddText({
            text = "(no messages yet)",
            colour = COLOUR.textMuted,
            x = 4,
            width = -8,
            widthAnchor = 1,
        })
        return
    end

    for _, m in ipairs(messages) do
        local rowStarted = false
        if platform == "twitch" then
            for _, badge in ipairs(m.badges or {}) do
                local image = badgeResource(channel, badge)
                if image ~= nil then
                    local sprite = addChatSprite(image, {
                        size = 16,
                        inline = rowStarted,
                        columnGap = 2,
                    })
                    rowStarted = sprite ~= false
                end
            end
        end

        addChatText((m.author or "") .. ": ", hexColourToRgba(m.colour), rowStarted)
        if platform == "twitch" then
            addChatEmotes(m, channel)
        else
            addChatText(m.text or "", nil, true)
        end
    end

    pcall(function()
        chatWindow:SetScrollPosition(stickToBottom and math.huge or previousScrollY)
    end)
end

closeChatWindow = function()
    if chatWindow ~= nil then
        pcall(function()
            chatWindow:Destroy()
        end)
        chatWindow = nil
    end
    chatRowComponents = {}
    chatEmoteAnimations = {}
    if openChatKey ~= nil then
        local platform, channel = splitKey(openChatKey)
        settings.setChatOpen(platform, channel, false)
        resetChatHistory(openChatKey)
        openChatKey = nil
    end
end

local function openChatWindow(item)
    closeChatWindow()
    settings.setChatOpen(item.platform, item.channel, true)
    openChatKey = item.key

    local gameArea = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    chatWindow = prettyui.Window.new(gameArea, {
        categoryID = "auto",
        title = PLATFORM_LABEL[item.platform] .. ": " .. item.channel,
        x = -160,
        y = -180,
        xAnchor = 0.5,
        yAnchor = 0.5,
        width = 320,
        height = 360,
        minWidth = 260,
        minHeight = 220,
        resizable = true,
        destroyOnClose = true,
        layout = { startY = 0, paddingBottom = 4 },
        onClose = function()
            chatWindow = nil
            chatRowComponents = {}
            chatEmoteAnimations = {}
            if openChatKey == item.key then
                settings.setChatOpen(item.platform, item.channel, false)
                resetChatHistory(item.key)
                openChatKey = nil
            end
            buildStreamers()
        end,
    })

    pcall(function()
        chatWindow.root:Subscribe(ui.Hook.ONRESIZE, function()
            renderChatMessages()
            return false
        end)
    end)

    renderChatMessages()
    pollChat()
end

local function tickChatEmotes()
    if chatWindow == nil then
        return
    end

    for _, animation in ipairs(chatEmoteAnimations) do
        animation.elapsedMs = animation.elapsedMs + (1000 / TICKS_PER_SECOND)
        local frame = animation.frames[animation.frameIndex]
        if frame and animation.elapsedMs >= frame.durationMs then
            animation.elapsedMs = animation.elapsedMs - frame.durationMs
            animation.frameIndex = animation.frameIndex % #animation.frames + 1
            pcall(function()
                animation.sprite.sprite = animation.frames[animation.frameIndex].image
            end)
        end
    end
end

toggleChat = function(item)
    if openChatKey == item.key then
        closeChatWindow()
    else
        openChatWindow(item)
    end
    buildStreamers()
end

fireLiveToast = function(platform, channel)
    if not settings.toastEnabled() then
        return
    end

    local soundEnabled = settings.toastSoundEnabled()
    local soundSetting = settings.toastSoundID()
    local soundID = soundSetting ~= "default" and tonumber(soundSetting) or nil
    local avatar
    if platform == "twitch" then
        avatar = resourcePath("twitch/channels/" .. channel:lower() .. "/avatar.png")
    end

    local popupOptions = {
        title = "RuneStream",
        text = PLATFORM_LABEL[platform] .. ": " .. channel .. " is now live!",
        sound = soundEnabled,
        soundID = soundEnabled and soundID or nil,
    }

    local ok, popup = pcall(function()
        return prettyui.AchievementPopup.show(popupOptions)
    end)
    if not ok or popup == nil or avatar == nil then
        return
    end

    pcall(function()
        local avatarSprite = prettyui.NewComponent(ui.Sprite, popup.root)
        avatarSprite:SetPos(12, 34)
        avatarSprite:SetSize(32, 32)
        avatarSprite.sprite = avatar
        avatarSprite.clickthrough = true

        popup.text:SetPos(52, 24)
        popup.text:SetSize(-62, -28, 1.0, 1.0)
        table.insert(popup.fadeVisuals, { component = avatarSprite, alpha = 1 })
    end)
end

pollLiveStatus = function()
    if liveCheckSlot.busy() then
        return
    end

    local toCheck = {}
    for _, item in ipairs(allChannels()) do
        if item.entry.notify then
            toCheck[#toCheck + 1] = { platform = item.platform, channel = item.channel }
        end
    end
    if #toCheck == 0 then
        return
    end

    liveCheckSlot.hold(api.check(toCheck, function(result, list)
        liveCheckSlot.release()
        if not result.ok then
            pcall(function()
                PersistentDB:SetString("debug.poll.heartbeat", "tick=" .. tostring(tickCounter)
                    .. " FAILED: " .. tostring(result.message))
            end)
            return
        end

        local changed = false
        for _, entry in ipairs(list) do
            local k = key(entry.platform, entry.channel)
            local isLive = entry.is_live == true
            local previous = liveStatus[k]
            local wentLive = (previous == nil or previous.isLive ~= true) and isLive
            if previous == nil or previous.isLive ~= isLive or previous.viewerCount ~= entry.viewer_count then
                changed = true
            end
            liveStatus[k] = {
                isLive = isLive,
                title = entry.title,
                viewerCount = entry.viewer_count,
            }
            if wentLive then
                fireLiveToast(entry.platform, entry.channel)
            end
        end

        pcall(function()
            local tk = liveStatus["twitch|thyzok_"]
            PersistentDB:SetString("debug.poll.heartbeat", "tick=" .. tostring(tickCounter)
                .. " changed=" .. tostring(changed)
                .. " thyzok_=" .. (tk == nil and "nil" or ("isLive=" .. tostring(tk.isLive) .. " viewers=" .. tostring(tk.viewerCount))))
        end)

        if changed then
            buildStreamers()
        end
    end))
end

pollChat = function()
    if openChatKey == nil then
        return
    end
    if chatBusy[openChatKey] then
        return
    end

    local platform, channel = splitKey(openChatKey)
    local thisKey = openChatKey
    chatBusy[thisKey] = true
    api.chat(platform, channel, chatCursor[thisKey] or 0, function(result, data)
        chatBusy[thisKey] = false
        if not result.ok then
            return
        end
        chatCursor[thisKey] = data.next_cursor or chatCursor[thisKey] or 0
        if data.messages ~= nil and #data.messages > 0 then
            local list = chatMessages[thisKey] or {}
            for _, message in ipairs(data.messages) do
                list[#list + 1] = message
                if #list > CHAT_HISTORY_LIMIT then
                    table.remove(list, 1)
                end
            end
            chatMessages[thisKey] = list
            if openChatKey == thisKey then
                renderChatMessages()
            end
        end
    end)
end

local function splitterLines(parent, y, yAnchor)
    local dark = ui.Rectangle.new(parent)
    dark:SetPos(0, y, 0, yAnchor)
    dark:SetSize(0, 1, 1, 0)
    dark.fill = true
    dark.rgba = COLOUR.borderOuter
    dark.clickthrough = true

    local light = ui.Rectangle.new(parent)
    light:SetPos(0, y + 1, 0, yAnchor)
    light:SetSize(0, 1, 1, 0)
    light.fill = true
    light.rgba = COLOUR.controlBorder
    light.clickthrough = true

    return dark, light
end

local function setIconSprite(icon, sprite, tint)
    if type(sprite) == "string" then
        local res = resource(sprite)
        if res then
            icon.sprite = res
        end
    elseif sprite ~= nil then
        icon.sprite = sprite
    end
    if tint ~= nil then
        icon.rgba = tint
    end
end

local function iconButton(parent, sprite, width, height, iconSize, onClick, tint)
    local hit = ui.Layer.new(parent)
    hit:SetSize(width, height, 0, 0)
    hit.clickthrough = false

    local icon = ui.Sprite.new(hit)
    icon:SetPos(math.floor((width - iconSize) / 2), math.floor((height - iconSize) / 2), 0, 0)
    icon:SetSize(iconSize, iconSize, 0, 0)
    setIconSprite(icon, sprite, tint)
    icon.clickthrough = true

    hit:Subscribe(ui.Hook.ONCLICK, function()
        if onClick then
            onClick()
        end
        return false
    end)

    return {
        hit = hit,
        setIcon = function(name, newTint)
            setIconSprite(icon, name, newTint)
        end,
    }
end

local function track(component)
    streamersComponents[#streamersComponents + 1] = component
    return component
end

local panelSizeLog = {}
local function logPanelSize(label)
    pcall(function()
        local parts = { label }
        if parentComponent ~= nil then
            parts[#parts + 1] = "parent.h=" .. tostring(parentComponent.height)
        end
        if view ~= nil and view.root ~= nil then
            parts[#parts + 1] = "tabs.root.h=" .. tostring(view.root.height)
        end
        if streamersPageRef ~= nil then
            parts[#parts + 1] = "page.root.h=" .. tostring(streamersPageRef.root and streamersPageRef.root.height)
            parts[#parts + 1] = "page.contentHeight=" .. tostring(streamersPageRef.contentHeight)
            local scroll = streamersPageRef._scroll
            if scroll ~= nil then
                parts[#parts + 1] = "scroll.height=" .. tostring(scroll.height)
                parts[#parts + 1] = "scroll.contentHeight=" .. tostring(scroll.contentHeight)
                parts[#parts + 1] = "scroll.requested=" .. tostring(scroll.requestedContentHeight)
                parts[#parts + 1] = "scroll.scrollHeight=" .. tostring(scroll.scrollHeight)
            end
            parts[#parts + 1] = "entries=" .. tostring(#(streamersPageRef._managedFlowEntries or {}))
        end
        parts[#parts + 1] = "streamersComponents=" .. tostring(#streamersComponents)
        panelSizeLog[#panelSizeLog + 1] = table.concat(parts, " ")
        while #panelSizeLog > 14 do
            table.remove(panelSizeLog, 1)
        end
        PersistentDB:SetString("debug.panelSize", table.concat(panelSizeLog, "\n"))
    end)
end

local function clearStreamers()
    for _, component in ipairs(streamersComponents) do
        pcall(function()
            component:Destroy()
        end)
    end
    streamersComponents = {}
end

local function buildFilterTabs(page)
    local tabsDef = { "All", "Twitch", "YouTube" }
    local third = math.floor(currentPageWidth(page) / 3)
    local tabWidths = { third, third, currentPageWidth(page) - third * 2 }
    local x = 0

    for index, label in ipairs(tabsDef) do
        local width = tabWidths[index]
        local isActive = filter == label
        local bg = isActive and COLOUR.activeTabBg or nil

        if bg ~= nil then
            local bgRect = ui.Rectangle.new(page.content)
            bgRect:SetPos(x, HEADER_HEIGHT + SPLITTER_HEIGHT, 0, 0)
            bgRect:SetSize(width, FILTER_TABS_HEIGHT, 0, 0)
            bgRect.fill = true
            bgRect.rgba = bg
            bgRect.clickthrough = true
            track(bgRect)
        end

        if isActive then
            local underline = ui.Rectangle.new(page.content)
            underline:SetPos(x, HEADER_HEIGHT + SPLITTER_HEIGHT + FILTER_TABS_HEIGHT - 2, 0, 0)
            underline:SetSize(width, 2, 0, 0)
            underline.fill = true
            underline.rgba = COLOUR.gold
            underline.clickthrough = true
            track(underline)
        end

        if index < #tabsDef then
            local border = ui.Rectangle.new(page.content)
            border:SetPos(x + width - 1, HEADER_HEIGHT + SPLITTER_HEIGHT, 0, 0)
            border:SetSize(1, FILTER_TABS_HEIGHT, 0, 0)
            border.fill = true
            border.rgba = COLOUR.borderInner
            border.clickthrough = true
            track(border)
        end

        local count = 0
        if label == "All" then
            count = #allChannels()
        else
            count = #settings.channels(label == "Twitch" and "twitch" or "youtube")
        end

        local iconW = label == "All" and 16 or (label == "Twitch" and 11 or 15)
        local iconH = label == "All" and 16 or (label == "Twitch" and 12 or 11)
        local iconX = x + 8
        local iconY = HEADER_HEIGHT + SPLITTER_HEIGHT + math.floor((FILTER_TABS_HEIGHT - iconH) / 2)

        if label == "All" then
            local icon = ui.Sprite.new(page.content)
            icon:SetPos(iconX, iconY, 0, 0)
            icon:SetSize(iconW, iconW, 0, 0)
            icon.sprite = id.Sprite.HAMBURGER_MENU_ICON
            icon.rgba = isActive and COLOUR.gold or COLOUR.tabInactive
            icon.clickthrough = true
            track(icon)
        else
            local iconResource = isActive and (label .. "_tab_active"):lower() or (label .. "_tab_inactive"):lower()
            local icon = ui.Sprite.new(page.content)
            icon:SetPos(iconX, iconY, 0, 0)
            icon:SetSize(iconW, iconH, 0, 0)
            local res3 = resource(iconResource); if res3 then icon.sprite = res3 end
            icon.clickthrough = true
            track(icon)
        end

        track(page:AddText({
            text = label,
            font = SMALL_FONT,
            height = 14,
            maxLines = 1,
            colour = isActive and COLOUR.gold or COLOUR.tabInactive,
            x = x + 8 + iconW + 5,
            y = HEADER_HEIGHT + SPLITTER_HEIGHT + 6,
            yAnchor = 0,
            width = width - 16 - iconW - 5,
            widthAnchor = 0,
        }))

        track(page:AddText({
            text = tostring(count),
            font = SMALL_FONT,
            height = 12,
            maxLines = 1,
            colour = COLOUR.textMuted,
            alignHorizontal = ui.AlignMode.RIGHT,
            x = x + width - 24,
            y = HEADER_HEIGHT + SPLITTER_HEIGHT + 7,
            yAnchor = 0,
            width = 16,
            widthAnchor = 0,
        }))

        local hit = ui.Layer.new(page.content)
        hit:SetPos(x, HEADER_HEIGHT + SPLITTER_HEIGHT, 0, 0)
        hit:SetSize(width, FILTER_TABS_HEIGHT, 0, 0)
        hit.clickthrough = false
        hit:Subscribe(ui.Hook.ONCLICK, function()
            filter = label
            buildStreamers()
            return false
        end)
        track(hit)

        x = x + width
    end

    local border = ui.Rectangle.new(page.content)
    border:SetPos(0, HEADER_HEIGHT + SPLITTER_HEIGHT + FILTER_TABS_HEIGHT - 1, 0, 0)
    border:SetSize(0, 1, 1, 0)
    border.fill = true
    border.rgba = COLOUR.borderInner
    border.clickthrough = true
    track(border)
end

local function buildRow(page, item, y)
    local isSelected = selected == item.key
    local isLive = item.status ~= nil and item.status.isLive == true
    local isChatOpen = openChatKey == item.key

    if isSelected then
        local bg = ui.Rectangle.new(page.content)
        bg:SetPos(0, y, 0, 0)
        bg:SetSize(0, ROW_HEIGHT, 1, 0)
        bg.fill = true
        bg.rgba = COLOUR.rowSelected
        bg.clickthrough = true
        track(bg)
    end

    local hit = ui.Layer.new(page.content)
    hit:SetPos(0, y, 0, 0)
    hit:SetSize(0, ROW_HEIGHT, 1, 0)
    hit.clickthrough = false
    hit:Subscribe(ui.Hook.ONCLICK, function()
        selected = (selected == item.key) and nil or item.key
        buildStreamers()
        return false
    end)
    track(hit)

    local nameColour = COLOUR.textSecondary
    if isChatOpen then
        nameColour = COLOUR.teal
    elseif isLive then
        nameColour = COLOUR.nameLive
    end

    track(page:AddText({
        text = item.channel,
        height = ROW_HEIGHT,
        maxLines = 1,
        colour = nameColour,
        alignVertical = ui.AlignMode.CENTRE,
        x = 6,
        y = y,
        yAnchor = 0,
        width = -(STATUS_COL_WIDTH + ACTIONS_COL_WIDTH + 6),
        widthAnchor = 1,
    }))

    local statusX = -(STATUS_COL_WIDTH + ACTIONS_COL_WIDTH)
    local iconSlotWidth = 0
    if filter == "All" then
        iconSlotWidth = 14
        local resourceName, iw, ih
        if item.platform == "twitch" then
            resourceName, iw, ih = "twitch_list", 11, 12
        else
            resourceName, iw, ih = "youtube_list", 14, 10
        end
        local icon = ui.Sprite.new(page.content)
        icon:SetPos(statusX, y + math.floor((ROW_HEIGHT - ih) / 2), 1, 0)
        icon:SetSize(iw, ih, 0, 0)
        local res1 = resource(resourceName); if res1 then icon.sprite = res1 end
        icon.clickthrough = true
        track(icon)
    end

    local statusText, statusColour
    if isLive then
        local viewers = formatViewers(item.status.viewerCount)
        statusText = viewers and ("Live · " .. viewers) or "Live"
        statusColour = COLOUR.live
    else
        statusText = "Offline"
        statusColour = COLOUR.offline
    end
    track(page:AddText({
        text = statusText,
        height = ROW_HEIGHT,
        maxLines = 1,
        colour = statusColour,
        alignVertical = ui.AlignMode.CENTRE,
        x = statusX + iconSlotWidth + (iconSlotWidth > 0 and 5 or 0),
        xAnchor = 1,
        y = y,
        yAnchor = 0,
        width = STATUS_COL_WIDTH - iconSlotWidth - (iconSlotWidth > 0 and 5 or 0),
    }))

    local bellTint = item.entry.notify and COLOUR.gold or COLOUR.textMuted
    local bell = iconButton(page.content, id.Sprite.RS3_ICON_CALENDAR_NEW_CONTENT, 16, 15, 12, function()
        toggleAlert(item)
    end, bellTint)
    bell.hit:SetPos(-34, y + 1, 1, 0)
    track(bell.hit)

    local chatTint
    if not isLive then
        chatTint = COLOUR.chatBlueDisabled
    elseif isChatOpen then
        chatTint = COLOUR.gold
    else
        chatTint = COLOUR.chatBlue
    end
    local chatBtn = iconButton(page.content, id.Sprite.RS3_ICON_TAB_SOCIAL, 16, 15, 12, function()
        if isLive then
            toggleChat(item)
        end
    end, chatTint)
    chatBtn.hit:SetPos(-16, y + 1, 1, 0)
    track(chatBtn.hit)
end

local function buildAddRow(page, y)
    local row = track(page:AddPanel({
        y = y,
        yAnchor = 1,
        x = 0,
        width = 0,
        widthAnchor = 1,
        height = 32,
    }))

    local bg = ui.Rectangle.new(row.content)
    bg:SetSize(0, 0, 1, 1)
    bg.fill = true
    bg.rgba = COLOUR.subRowBg
    bg.clickthrough = true

    local field
    field = row:AddTextField({
        placeholder = "Channel name",
        text = draftText,
        maxLength = 64,
        onChange = function(_f, _reason, content)
            draftText = content
        end,
        onSubmit = function()
            addChannel("twitch")
        end,
        y = 6,
        x = 6,
        width = -108,
        widthAnchor = 1,
        height = 20,
    })

    row:AddSimpleButton("+ Twitch", function()
        addChannel("twitch")
    end, {
        y = 6,
        x = -100,
        xAnchor = 1,
        width = 48,
        height = 20,
    })
    row:AddSimpleButton("+ YouTube", function()
        addChannel("youtube")
    end, {
        y = 6,
        x = -50,
        xAnchor = 1,
        width = 48,
        height = 20,
    })
end

local function buildFooter(page)
    local y = -(FOOTER_HEIGHT - 4)

    track(page:AddSimpleButton(id.Sprite.AIF_CLANCHAT_ICONS_2, function()
        adding = not adding
        buildStreamers()
    end, {
        y = y,
        yAnchor = 1,
        height = 28,
        x = 6,
        width = 28,
        iconSize = 20,
        active = adding,
    }))

    track(page:AddSimpleButton(id.Sprite.AIF_CLANCHAT_ICONS_3, function()
        removeChannel()
    end, {
        y = y,
        yAnchor = 1,
        height = 28,
        x = 40,
        width = 28,
        iconSize = 20,
    }))

end

local function safeSection(page, label, y, fn)
    local ok, err = pcall(fn)
    if not ok then
        pcall(function()
            PersistentDB:SetString("debug.lastError." .. label, tostring(err))
        end)
        track(page:AddText({
            text = "[" .. label .. "] see debug.lastError." .. label,
            colour = 0xFF6666FF,
            height = 28,
            maxLines = 3,
            x = 4,
            y = y,
            yAnchor = 0,
            width = -8,
            widthAnchor = 1,
        }))
    end
end

buildStreamers = function()
    if streamersPageRef == nil then
        return
    end
    clearStreamers()
    local page = streamersPageRef

    safeSection(page, "header", 0, function()
        track(page:AddText({
            text = "Streamers List",
            font = SMALL_FONT,
            height = 12,
            maxLines = 1,
            colour = COLOUR.textSecondary,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            y = 3,
            yAnchor = 0,
            width = 0,
            widthAnchor = 1,
        }))

        local liveCount, totalCount = 0, 0
        for _, item in ipairs(allChannels()) do
            totalCount = totalCount + 1
            local status = liveStatus[item.key]
            if status ~= nil and status.isLive then
                liveCount = liveCount + 1
            end
        end
        local liveText = "RuneStream - " .. liveCount .. "/" .. totalCount
        local textWidth = #liveText * 7
        pcall(function()
            textWidth = SMALL_FONT:GetStringWidth(liveText, false)
        end)
        local groupWidth = 13 + 5 + textWidth + 8
        local groupX = math.floor((currentPageWidth(page) - groupWidth) / 2)
        pcall(function()
            PersistentDB:SetString("debug.headerCentering", string.format(
                "pageWidth=%s textWidth=%s groupWidth=%s groupX=%s",
                tostring(currentPageWidth(page)), tostring(textWidth), tostring(groupWidth), tostring(groupX)
            ))
        end)

        local logo = ui.Sprite.new(page.content)
        logo:SetPos(groupX, 19, 0, 0)
        logo:SetSize(13, 13, 0, 0)
        local res4 = resource("logo_mark_header"); if res4 then logo.sprite = res4 end
        logo.clickthrough = true
        track(logo)

        track(page:AddText({
            text = liveText,
            font = SMALL_FONT,
            height = 14,
            maxLines = 1,
            colour = COLOUR.gold,
            x = groupX + 13 + 5,
            y = 18,
            xAnchor = 0,
            yAnchor = 0,
            width = textWidth + 8,
            widthAnchor = 0,
        }))

        local dark, light = splitterLines(page.content, HEADER_HEIGHT, 0)
        track(dark)
        track(light)
    end)

    safeSection(page, "filter tabs", HEADER_HEIGHT + SPLITTER_HEIGHT, function()
        buildFilterTabs(page)
    end)

    safeSection(page, "footer", -(FOOTER_HEIGHT), function()
        buildFooter(page)
        local fdark, flight = splitterLines(page.content, -(FOOTER_HEIGHT + SPLITTER_HEIGHT), 1)
        track(fdark)
        track(flight)
    end)

    local listTop = HEADER_HEIGHT + SPLITTER_HEIGHT + FILTER_TABS_HEIGHT
    safeSection(page, "list", listTop, function()
        local addRowHeight = adding and 32 or 0
        local listBottomReserved = FOOTER_HEIGHT + SPLITTER_HEIGHT + addRowHeight

        local items = filteredAndSorted()
        local contentHeight = math.max(1, #items) * ROW_HEIGHT

        local list = track(page:AddPanel({
            y = listTop,
            yAnchor = 0,
            x = 0,
            width = 0,
            widthAnchor = 1,
            height = -(listTop + listBottomReserved),
            heightAnchor = 1,
            contentHeight = contentHeight,
            scrollable = true,
        }))

        if #items == 0 then
            list:AddText({
                text = "No streamers added yet.",
                colour = COLOUR.textMuted,
                height = 16,
                maxLines = 1,
                x = 6,
                y = 4,
                width = -8,
                widthAnchor = 1,
            })
        else
            local rowY = 0
            for _, item in ipairs(items) do
                buildRow(list, item, rowY)
                rowY = rowY + ROW_HEIGHT
            end
        end

        if adding then
            buildAddRow(page, -(FOOTER_HEIGHT + SPLITTER_HEIGHT + addRowHeight))
        end
    end)

    logPanelSize("buildStreamers")
end

build = function(parent)
    if not api.allowed() then
        local notice = prettyui.SimpleView.new(parent, {
            categoryID = "auto",
            width = 0,
            height = 0,
            widthAnchor = 1,
            heightAnchor = 1,
            layout = { startY = 8, paddingLeft = 8, paddingRight = 8, paddingBottom = 8, rowGap = 4 },
        })
        notice:AddText({
            text = "Enable this plugin's HTTP permission (Plugin Hub lock icon) to use RuneStream.",
            height = 64,
            maxLines = 4,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })
        view = notice
        return
    end

    streamersComponents = {}

    local page = prettyui.SimpleView.new(parent, {
        categoryID = "auto",
        width = 0,
        widthAnchor = 1,
        height = 0,
        heightAnchor = 1,
    })

    streamersPageRef = page
    buildStreamers()

    view = page
    logPanelSize("build-done")
end

teardown = function()
    local current = view
    view = nil
    streamersComponents = {}
    streamersPageRef = nil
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

local function onContentLayer(event)
    parentComponent = event.component
    teardown()
    mounting = true
end

function M.init()
    Event.ContentLayerReady.Subscribe(LAYER_ID, onContentLayer)
    pollLiveStatus()
end

function M.tick()
    tickChatEmotes()

    if mounting then
        mounting = false
        render()
    end

    tickCounter = tickCounter + 1

    if tickCounter % LIVE_CHECK_INTERVAL_TICKS == 0 then
        pollLiveStatus()
    end

    if tickCounter % CHAT_POLL_INTERVAL_TICKS == 0 then
        pollChat()
    end
end

function M.shutdown()
    liveCheckSlot.cancel()
    for _, slot in pairs(addedLiveCheckSlots) do
        slot.cancel()
    end
    addedLiveCheckSlots = {}
    closeChatWindow()
    teardown()
    parentComponent = nil
end

function M.close()
    Event.ContentLayerReady.Unsubscribe(LAYER_ID)
    M.shutdown()
end

return M
