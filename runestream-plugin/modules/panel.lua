local M = {}

local settings = require("core/settings")
local api = require("core/api")
local request = require("core/request")
local twitchAssetIndex = require("modules/twitch_asset_index")

local LAYER_ID = "runestream:panel:layer"
local PERMISSION_EVENT_ID = "runestream:panel:http_permission"
local GAME_STATE_EVENT_ID = "runestream:panel:game_state"

local PLATFORMS = { "twitch", "youtube" }
local PLATFORM_LABEL = { twitch = "Twitch", youtube = "YouTube" }

local TICKS_PER_SECOND = 50
local LIVE_CHECK_INTERVAL_TICKS = TICKS_PER_SECOND * 5
local CHAT_POLL_INTERVAL_TICKS = math.floor(TICKS_PER_SECOND / 4)
local CHAT_HISTORY_LIMIT = 500
local CHAT_RESIZE_WIDTH_STEP = 8
local CHAT_RESIZE_INTERVAL_TICKS = 8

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
local editorMode
local editorPlatform = "twitch"
local draftText = ""
local editorError
local openChatKey

local streamerPaneOpen = false
local streamerConnecting = false
local streamerPairingCode
local streamerPairingUri
local streamerPairingError
local streamerPairingPollIntervalTicks = TICKS_PER_SECOND * 3
local streamerNextPairingPollTick = 0

local liveStatus = {}
local addedLiveCheckSlots = {}
local chatMessages = {}
local chatCursor = {}
local chatBusy = {}
local chatRowComponents = {}
local chatMessageAnchors = {}
local chatResizeAnchor
local chatLastWrapWidth
local chatLastResizeRenderTick = 0
local chatWrapCache = setmetatable({}, { __mode = "k" })
local chatEmoteAnimations = {}
local chatWindow
local chatWindowIsDebug = false
local chatCurrentMessage
local chatCurrentSpoilerIndex = 0
local chatRevealedSpoilers = setmetatable({}, { __mode = "k" })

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
        editorError = "Enter a channel name."
        buildStreamers()
        return
    end
    local isNewChannel = settings.findChannel(platform, text) == nil
    settings.addChannel(platform, text)
    draftText = ""
    editorMode = nil
    editorError = nil
    if isNewChannel then
        checkAddedChannel(platform, text)
    else
        pollLiveStatus()
    end
    buildStreamers()
end

removeChannel = function()
    local text = draftText:gsub("^%s*(.-)%s*$", "%1")
    if text == "" then
        editorError = "Enter a channel name."
        buildStreamers()
        return
    end
    local entry = settings.findChannel(editorPlatform, text)
    if entry == nil then
        editorError = "Streamer not found."
        buildStreamers()
        return
    end

    local channelKey = key(editorPlatform, entry.channel)
    settings.removeChannel(editorPlatform, entry.channel)
    liveStatus[channelKey] = nil
    if openChatKey == channelKey then
        closeChatWindow()
    end
    if selected == channelKey then selected = nil end
    draftText = ""
    editorMode = nil
    editorError = nil
    buildStreamers()
end

local function beginChannelEditor(mode)
    editorMode = mode
    editorError = nil
    if mode == "remove" then
        if selected ~= nil then
            editorPlatform, draftText = splitKey(selected)
        else
            editorPlatform = filter == "YouTube" and "youtube" or "twitch"
            draftText = ""
        end
    else
        editorPlatform = filter == "YouTube" and "youtube" or "twitch"
        draftText = ""
    end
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
    chatMessageAnchors = {}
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

local chatTextWidth

local function addSpoilerMask(component, message, spoilerIndex)
    local mask = ui.Rectangle.new(chatWindow.content)
    mask.fill = true
    mask.rgba = 0x000000FF
    mask.clickthrough = false
    mask:SetPos(component.x, component.y)
    mask:SetSize(component.width, component.height)
    mask:Subscribe(ui.Hook.ONCLICK, function()
        local revealed = chatRevealedSpoilers[message] or {}
        revealed[spoilerIndex] = true
        chatRevealedSpoilers[message] = revealed
        component.hidden = false
        mask.hidden = true
        return false
    end)

    chatRowComponents[#chatRowComponents + 1] = mask
end

local function addChatText(text, colour, inline, style, x, newRow)
    if text == "" then
        return nil
    end
    local options = {
        text = text,
        inline = newRow ~= true and inline == true,
        colour = colour,
        x = x,
        columnGap = (inline == true or newRow == true) and 0 or nil,
    }
    if newRow then
        options.width = chatTextWidth(text, style) + 4
        options.height = 24
        options.maxLines = 1
    end
    if style == "bold" then options.font = id.Font.MUSEO_SANS_15PT_BOLD end
    if style == "code" then options.colour = 0xD6C7AFFF end
    local spoilerIndex
    local spoilerRevealed
    if style == "spoiler" then
        chatCurrentSpoilerIndex = chatCurrentSpoilerIndex + 1
        spoilerIndex = chatCurrentSpoilerIndex
        local revealed = chatRevealedSpoilers[chatCurrentMessage]
        spoilerRevealed = revealed ~= nil and revealed[spoilerIndex] == true
        if not spoilerRevealed then options.colour = COLOUR.textMuted end
    end
    local component = chatWindow:AddText(options)
    chatRowComponents[#chatRowComponents + 1] = component

    if style == "spoiler" and not spoilerRevealed then
        component.hidden = true
        addSpoilerMask(component, chatCurrentMessage, spoilerIndex)
    end

    if style == "underline" or style == "strike" then
        local line = ui.Rectangle.new(chatWindow.content)
        line.fill = true
        line.rgba = colour or COLOUR.textBase
        line.clickthrough = true
        line:SetPos(component.x, component.y + (style == "strike" and 12 or 21))
        line:SetSize(math.max(1, component.width), 1)
        chatRowComponents[#chatRowComponents + 1] = line
    end

    return component
end

local CHAT_MARKDOWN = {
    { marker = "**", style = "bold" },
    { marker = "__", style = "underline" },
    { marker = "~~", style = "strike" },
    { marker = "||", style = "spoiler" },
    { marker = "`", style = "code" },
    { marker = "*", style = "italic" },
}

local function addFormattedChatText(text, inline, startX, newRow)
    local cursor = 1
    local first = true
    local function addRun(run, style)
        if run == "" then return end
        local firstRun = first
        local runInline = newRow and not firstRun or inline
        addChatText(run, nil, runInline, style, firstRun and startX or nil, newRow and firstRun)
        first = false
    end

    while cursor <= #text do
        local nextStart, nextEnd, nextStyle, nextMarker
        for _, format in ipairs(CHAT_MARKDOWN) do
            local startAt = text:find(format.marker, cursor, true)
            if startAt ~= nil then
                local endAt = text:find(format.marker, startAt + #format.marker, true)
                if endAt ~= nil and endAt > startAt + #format.marker then
                    if nextStart == nil or startAt < nextStart then
                        nextStart = startAt
                        nextEnd = endAt
                        nextStyle = format.style
                        nextMarker = format.marker
                    end
                end
            end
        end

        if nextStart == nil then
            addRun(text:sub(cursor))
            break
        end

        if nextStart > cursor then
            addRun(text:sub(cursor, nextStart - 1))
        end
        local markerLength = #nextMarker
        local formatted = text:sub(nextStart + markerLength, nextEnd - 1)
        addRun(formatted, nextStyle)
        cursor = nextEnd + markerLength
    end
end

local function addChatSprite(image, options)
    local size = options.size or 20
    local imageWidth = options.imageWidth or size
    local imageHeight = options.imageHeight or size
    local scale = size / math.max(imageWidth, imageHeight)
    local width = math.max(1, math.floor(imageWidth * scale + 0.5))
    local height = math.max(1, math.floor(imageHeight * scale + 0.5))
    local spacer = chatWindow:AddText({
        text = "",
        inline = options.inline == true,
        x = options.x,
        width = width,
        height = height,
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

    sprite:SetPos(spacer.x, spacer.y + math.floor((24 - height) / 2))
    sprite:SetSize(width, height)
    sprite.sprite = image
    sprite.clickthrough = true
    chatRowComponents[#chatRowComponents + 1] = spacer
    chatRowComponents[#chatRowComponents + 1] = sprite
    return sprite
end

local function addChatEmotes(message, channel, newRow, startX)
    local text = message.text or ""
    local count = utf8CharacterCount(text)
    local cursor = 1
    local firstContent = true
    local function addTextRun(run)
        addFormattedChatText(
            run,
            not (newRow and firstContent),
            firstContent and startX or nil,
            newRow and firstContent
        )
        if run ~= "" then firstContent = false end
    end

    for _, emote in ipairs(message.emotes or {}) do
        local first = (tonumber(emote.start) or -1) + 1
        local last = (tonumber(emote["end"]) or -1) + 1
        if first >= cursor and last >= first and last <= count then
            addTextRun(utf8Slice(text, cursor, first - 1))
            local emoteAssets = twitchAssetIndex.channels[channel] and twitchAssetIndex.channels[channel][emote.id]
                or twitchAssetIndex.global[emote.id]
            local frames = {}
            for _, frame in ipairs((emoteAssets and emoteAssets.frames) or {}) do
                local image = resourcePath(frame.path)
                if image ~= nil then
                    frames[#frames + 1] = {
                        image = image,
                        width = tonumber(frame.width) or 30,
                        height = tonumber(frame.height) or 30,
                        durationMs = math.max(20, tonumber(frame.durationMs) or 100),
                    }
                end
            end

            if #frames > 0 then
                local sprite = addChatSprite(frames[1].image, {
                    size = 20,
                    imageWidth = frames[1].width,
                    imageHeight = frames[1].height,
                    inline = not (newRow and firstContent),
                    x = firstContent and startX or nil,
                    columnGap = 2,
                })
                if sprite == false then
                    addTextRun(utf8Slice(text, first, last))
                elseif #frames > 1 then
                    chatEmoteAnimations[#chatEmoteAnimations + 1] = {
                        sprite = sprite,
                        frames = frames,
                        frameIndex = 1,
                        elapsedMs = 0,
                    }
                end
                if sprite ~= false then firstContent = false end
            end
            cursor = last + 1
        end
    end
    addTextRun(utf8Slice(text, cursor, count))
end

local SCROLL_BOTTOM_THRESHOLD = 24

chatTextWidth = function(text, style)
    local fontID = style == "bold" and id.Font.MUSEO_SANS_15PT_BOLD or id.Font.MUSEO_SANS_15PT_REGULAR
    local font = fontID == id.Font.MUSEO_SANS_15PT_BOLD and config.Font.MUSEO_SANS_15PT_BOLD
        or config.Font.MUSEO_SANS_15PT_REGULAR
    if config.Font.FromID ~= nil then
        local ok, loadedFont = pcall(function() return config.Font.FromID(fontID) end)
        if ok and loadedFont ~= nil then font = loadedFont end
    end
    local ok, width = pcall(function() return font:GetStringWidth(text, false) end)
    if ok then return width end
    return utf8CharacterCount(text) * 7
end

local function wrapChatMessage(message, text, width, maxLines)
    width = math.max(1, math.floor(width))
    local cached = chatWrapCache[message]
    if cached and cached.text == text and cached.width == width then
        return cached.lines
    end

    local lines = {}
    local current = ""
    local currentStart
    local currentEnd
    local previousWordEndByte = 0
    local searchByte = 1
    local function pushLine()
        if current ~= "" and #lines < maxLines then
            lines[#lines + 1] = { text = current, start = currentStart, ["end"] = currentEnd }
            current = ""
            currentStart = nil
            currentEnd = nil
        end
    end

    for word in text:gmatch("%S+") do
        if #lines >= maxLines then break end
        local wordByteStart, wordByteEnd = text:find(word, searchByte, true)
        if wordByteStart == nil then break end
        local wordStart = utf8CharacterCount(text:sub(1, wordByteStart - 1)) + 1
        local wordLength = utf8CharacterCount(word)
        local separator = current == "" and "" or text:sub(previousWordEndByte + 1, wordByteStart - 1)
        local candidate = current .. separator .. word
        if chatTextWidth(candidate) + 4 <= width then
            if current == "" then currentStart = wordStart end
            current = candidate
            currentEnd = wordStart + wordLength - 1
        else
            pushLine()
            if #lines >= maxLines then break end
            if chatTextWidth(word) + 4 <= width then
                current = word
                currentStart = wordStart
                currentEnd = wordStart + wordLength - 1
            else
                for character = 1, wordLength do
                    local part = utf8Slice(word, character, character)
                    local nextText = current .. part
                    if current == "" or chatTextWidth(nextText) + 4 <= width then
                        if current == "" then currentStart = wordStart + character - 1 end
                        current = nextText
                        currentEnd = wordStart + character - 1
                    else
                        pushLine()
                        if #lines >= maxLines then break end
                        current = part
                        currentStart = wordStart + character - 1
                        currentEnd = wordStart + character - 1
                    end
                end
            end
        end
        previousWordEndByte = wordByteEnd
        searchByte = wordByteEnd + 1
    end
    pushLine()

    chatWrapCache[message] = { text = text, width = width, lines = lines }
    return lines
end

local function addChatContinuation(text, x)
    if text ~= "" then addFormattedChatText(text, false, x, true) end
end

local function addChatRawContinuation(text, x)
    if text == "" then return end
    local component = chatWindow:AddText({
        text = text,
        x = x,
        width = chatTextWidth(text) + 4,
        maxLines = 1,
    })
    chatRowComponents[#chatRowComponents + 1] = component
end

local function isNearChatBottom()
    if chatWindow == nil or chatWindow._scroll == nil then
        return true
    end
    local scroll = chatWindow._scroll
    local maxScroll = math.max(0, (scroll.scrollHeight or 0) - (scroll.height or 0))
    return maxScroll <= 0 or (scroll.scrollY or 0) >= maxScroll - SCROLL_BOTTOM_THRESHOLD
end

local function getChatScrollAnchor()
    if chatWindow == nil or chatWindow._scroll == nil then
        return nil
    end

    local scrollY = chatWindow._scroll.scrollY or 0
    for index, component in ipairs(chatMessageAnchors) do
        if component ~= nil and (component.y or 0) + (component.height or 0) > scrollY then
            return {
                index = index,
                offset = component.y - scrollY,
            }
        end
    end
end

local function renderChatMessages(preserveAnchor)
    if chatWindow == nil then
        return
    end
    local stickToBottom = isNearChatBottom()
    local previousScrollY = (chatWindow._scroll and chatWindow._scroll.scrollY) or 0
    local anchor = preserveAnchor and (chatResizeAnchor or getChatScrollAnchor()) or nil
    chatResizeAnchor = nil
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

    for messageIndex, m in ipairs(messages) do
        chatCurrentMessage = m
        chatCurrentSpoilerIndex = 0
        local firstRowComponent = #chatRowComponents + 1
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
        local bodyText = m.text or ""
        local layout = chatWindow._flowLayout
        local bodyX = layout.row and layout.row.nextX or layout.paddingLeft
        local contentWidth = math.floor(chatWindow.contentWidth / CHAT_RESIZE_WIDTH_STEP) * CHAT_RESIZE_WIDTH_STEP
        local available = math.max(1, contentWidth - bodyX - layout.paddingRight)
        if chatTextWidth(bodyText) + 4 <= available then
            if m.rawText then
                addChatText(bodyText, nil, true)
            elseif platform == "twitch" then
                addChatEmotes(m, channel)
            else
                addFormattedChatText(bodyText, true)
            end
        else
            local lines = wrapChatMessage(m, bodyText, available, 4)
            local function addWrappedLine(line, isFirst)
                if m.rawText then
                    if isFirst then
                        addChatText(line.text, nil, true)
                    else
                        addChatRawContinuation(line.text, bodyX)
                    end
                    return
                end
                if platform == "twitch" then
                    local lineMessage = { text = line.text, emotes = {} }
                    for _, emote in ipairs(m.emotes or {}) do
                        local first = tonumber(emote.start) or -1
                        local last = tonumber(emote["end"]) or -1
                        if first >= line.start - 1 and last <= line["end"] - 1 then
                            lineMessage.emotes[#lineMessage.emotes + 1] = {
                                id = emote.id,
                                start = first - line.start + 1,
                                ["end"] = last - line.start + 1,
                            }
                        end
                    end
                    addChatEmotes(lineMessage, channel, not isFirst, isFirst and nil or bodyX)
                elseif isFirst then
                    addFormattedChatText(line.text, true)
                else
                    addChatContinuation(line.text, bodyX)
                end
            end

            if lines[1] then addWrappedLine(lines[1], true) end
            for lineIndex = 2, #lines do
                addWrappedLine(lines[lineIndex], false)
            end
        end
        chatMessageAnchors[messageIndex] = chatRowComponents[firstRowComponent]
    end
    chatCurrentMessage = nil

    pcall(function()
        if anchor and chatMessageAnchors[anchor.index] then
            chatWindow:SetScrollPosition(chatMessageAnchors[anchor.index].y - anchor.offset)
        else
            chatWindow:SetScrollPosition(stickToBottom and math.huge or previousScrollY)
        end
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
    chatMessageAnchors = {}
    chatResizeAnchor = nil
    chatLastWrapWidth = nil
    chatEmoteAnimations = {}
    if openChatKey ~= nil and not chatWindowIsDebug then
        local platform, channel = splitKey(openChatKey)
        settings.setChatOpen(platform, channel, false)
    end
    if openChatKey ~= nil then resetChatHistory(openChatKey) end
    openChatKey = nil
    chatWindowIsDebug = false
end

local function addChatFrameSprite(parent, spriteID, x, y, width, height, xAnchor, yAnchor, tiled, flipped)
    local sprite = prettyui.NewComponent(ui.Sprite, parent)
    sprite.spriteID = spriteID
    sprite.clickthrough = true
    sprite.isTiling = tiled == true
    sprite.isFlippedHorizontally = flipped == true
    sprite:SetPos(x, y, xAnchor or 0, yAnchor or 0)
    sprite:SetSize(width, height, width <= 0 and 1 or 0, height <= 0 and 1 or 0)
    return sprite
end

local function styleChatFrame(window)
    local decorations = {
        "background",
        "leftBorder",
        "rightBorder",
        "bottomBorder",
        "bottomLeft",
        "bottomRight",
        "titleLeft",
        "titleCentreLeft",
        "titleCentre",
        "titleCentreRight",
        "titleRight",
        "topBorder",
        "topLeft",
        "topRight",
    }
    for _, name in ipairs(decorations) do
        local component = window[name]
        if component ~= nil then component.hidden = true end
    end

    local header = prettyui.NewComponent(ui.Rectangle, window.root)
    header.fill = true
    header.rgba = 0xC0C0C040
    header.outlineThickness = 1
    header.clickthrough = true
    header:SetPos(0, 0)
    header:SetSize(0, 32, 1, 0)
    header:MoveToBack()
    window._runestreamHeader = header

    local outline = prettyui.NewComponent(ui.Layer, window.root)
    outline.clickthrough = true
    outline:SetPos(0, 0)
    outline:SetSize(0, 0, 1, 1)

    local sprites = prettyui.Sprites.FEEDBACK_POSITION_FRAME
    addChatFrameSprite(outline, sprites.topLeft, 0, 0, 10, 10)
    addChatFrameSprite(outline, sprites.topLeft, -10, 0, 10, 10, 1, 0, false, true)
    addChatFrameSprite(outline, sprites.bottomLeft, 0, -10, 10, 10, 0, 1)
    addChatFrameSprite(outline, sprites.bottomLeft, -10, -10, 10, 10, 1, 1, false, true)
    addChatFrameSprite(outline, sprites.top, 10, 0, -20, 10, 0, 0, true)
    addChatFrameSprite(outline, sprites.bottom, 10, -10, -20, 10, 0, 1, true)
    addChatFrameSprite(outline, sprites.left, 0, 10, 10, -20, 0, 0, true)
    addChatFrameSprite(outline, sprites.left, -10, 10, 10, -20, 1, 0, true, true)

    window._runestreamFrameOutline = outline
end

local function openChatWindow(item, debugMode)
    closeChatWindow()
    chatWindowIsDebug = debugMode == true
    if chatWindowIsDebug then chatMessages[item.key] = item.messages or {} end
    if not chatWindowIsDebug then
        settings.setChatOpen(item.platform, item.channel, true)
    end
    openChatKey = item.key

    local gameArea = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    chatWindow = prettyui.Window.new(gameArea, {
        categoryID = "auto",
        title = item.title or (PLATFORM_LABEL[item.platform] .. ": " .. item.channel),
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
        layout = {
            startY = 0,
            padding = 0,
            paddingBottom = 0,
        },
        onClose = function()
            chatWindow = nil
            chatRowComponents = {}
            chatMessageAnchors = {}
            chatResizeAnchor = nil
            chatLastWrapWidth = nil
            chatEmoteAnimations = {}
            if openChatKey == item.key and not chatWindowIsDebug then
                settings.setChatOpen(item.platform, item.channel, false)
            end
            if openChatKey == item.key then resetChatHistory(item.key) end
            if openChatKey == item.key then openChatKey = nil end
            chatWindowIsDebug = false
            buildStreamers()
        end,
    })
    styleChatFrame(chatWindow)

    if chatWindow._scroll and chatWindow._scroll.root then
        chatWindow._scroll.root:SetPos(2, 32)
        chatWindow._scroll.root:SetSize(-4, -34, 1, 1)
        chatWindow._scroll:Refresh()
    end
    chatLastWrapWidth = math.floor(chatWindow.contentWidth / CHAT_RESIZE_WIDTH_STEP)
    chatLastResizeRenderTick = tickCounter - CHAT_RESIZE_INTERVAL_TICKS

    renderChatMessages()
    if not chatWindowIsDebug then pollChat() end
end

local function openChatPreview()
    local key = "twitch|__chat_preview__"
    local messages = {
        {
            author = "PreviewUser",
            colour = "#55AAFF",
            badges = { { set_id = "subscriber", id = "1" } },
            text = "Markdown: **bold** *italic* __underline__ ~~strike~~ `code` ||spoiler||",
        },
        {
            author = "SyntaxTest",
            colour = "#FFCC55",
            rawText = true,
            text = "Syntax: **bold** | *italic* | __underline__ | ~~strike~~ | `code` | ||spoiler||",
        },
        {
            author = "EmoteTest",
            colour = "#CC66FF",
            text = "Long line to wrap: Kappa then words before PogChamp and finish with LUL ClapHands now.",
            emotes = {
                { id = "25", start = 19, ["end"] = 23 },
                { id = "305954156", start = 43, ["end"] = 50 },
                { id = "425618", start = 68, ["end"] = 70 },
                { id = "emotesv2_cb4c93c8bef44ae6888cf239f98754b7", start = 72, ["end"] = 80 },
            },
        },
        {
            author = "EmojiTest",
            colour = "#55CC88",
            text = "Emote icons: :) :D <3 :O",
            emotes = {
                { id = "1", start = 13, ["end"] = 14 },
                { id = "3", start = 16, ["end"] = 17 },
                { id = "9", start = 19, ["end"] = 20 },
                { id = "8", start = 22, ["end"] = 23 },
            },
        },
        {
            author = "CombinedTest",
            colour = "#66DDCC",
            text = "This **bold** line wraps: *italic*, __under__, ~~strike~~, `code`, ||spoiler||, :) <3 ClapHands.",
            emotes = {
                { id = "1", start = 80, ["end"] = 81 },
                { id = "9", start = 83, ["end"] = 84 },
                { id = "emotesv2_cb4c93c8bef44ae6888cf239f98754b7", start = 86, ["end"] = 94 },
            },
        },
        {
            author = "WrapTest",
            colour = "#FFAA55",
            text = "Resize this window to check wrapping. This long sample should continue onto the next lines as the chat gets narrower, while the following messages move down with it.",
        },
    }

    openChatWindow({
        key = key,
        platform = "twitch",
        channel = "__chat_preview__",
        title = "RuneStream: Chat Preview",
        messages = messages,
    }, true)
end

M.openChatPreview = openChatPreview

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
            pcall(
                function()
                    animation.sprite.sprite = animation.frames[animation.frameIndex].image
                end
            )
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
        avatarSprite:SetPos(12, 42)
        avatarSprite:SetSize(32, 32)
        avatarSprite.sprite = avatar
        avatarSprite.clickthrough = true

        popup.text:SetPos(52, 24)
        popup.text:SetSize(-62, -28, 1.0, 1.0)
        table.insert(popup.fadeVisuals, { component = avatarSprite, alpha = 1 })
    end)
end

pollLiveStatus = function()
    if not api.allowed() or liveCheckSlot.busy() then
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
            return
        end

        local changed = false
        for _, entry in ipairs(list) do
            local k = key(entry.platform, entry.channel)
            local isLive = entry.is_live == true
            local previous = liveStatus[k]
            local wentLive = (previous == nil or previous.isLive ~= true) and isLive
            local wentOffline = previous ~= nil and previous.isLive == true and not isLive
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
            if wentOffline and openChatKey == k then
                closeChatWindow()
            end
        end

        if changed then
            buildStreamers()
        end
    end))
end

pollChat = function()
    if chatWindowIsDebug or not api.allowed() or openChatKey == nil then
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
            local res3 = resource(iconResource)
            if res3 then icon.sprite = res3 end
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
        local res1 = resource(resourceName)
        if res1 then icon.sprite = res1 end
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
    local bell = iconButton(
        page.content,
        id.Sprite.RS3_ICON_CALENDAR_NEW_CONTENT,
        16,
        15,
        12,
        function()
            toggleAlert(item)
        end,
        bellTint
    )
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

local function confirmChannelEdit()
    if editorMode == "add" then
        addChannel(editorPlatform)
    elseif editorMode == "remove" then
        removeChannel()
    end
end

local function leaveChannelEditor()
    editorMode = nil
    editorError = nil
    draftText = ""
    buildStreamers()
end

local function openStreamerPane()
    streamerPaneOpen = true
    streamerPairingError = nil
    buildStreamers()
end

local function closeStreamerPane()
    streamerPaneOpen = false
    buildStreamers()
end

local function startStreamerConnect()
    streamerConnecting = true
    streamerPairingError = nil
    streamerPairingCode = nil
    streamerPairingUri = nil
    api.pairStart(function(result, data)
        if not result.ok or data == nil then
            streamerConnecting = false
            streamerPairingError = "Could not reach the relay."
            buildStreamers()
            return
        end
        streamerPairingCode = data.code
        streamerPairingUri = data.verification_uri
        streamerPairingPollIntervalTicks = math.max(50, (data.poll_interval or 3) * TICKS_PER_SECOND)
        streamerNextPairingPollTick = tickCounter + streamerPairingPollIntervalTicks
        buildStreamers()
    end)
    buildStreamers()
end

local function pollStreamerPairing()
    if streamerPairingCode == nil then
        return
    end
    local code = streamerPairingCode
    api.pairStatus(code, function(result, data)
        if streamerPairingCode ~= code then
            return
        end
        if not result.ok or data == nil then
            return
        end
        if data.status == "completed" then
            settings.setTwitchConnection(data.broadcasterLogin, data.pluginToken)
            streamerConnecting = false
            streamerPairingCode = nil
            streamerPairingUri = nil
            buildStreamers()
        elseif data.status == "expired" or data.status == "error" then
            streamerConnecting = false
            streamerPairingCode = nil
            streamerPairingUri = nil
            streamerPairingError = data.error or "The connection attempt expired. Try again."
            buildStreamers()
        end
    end)
end

local function disconnectStreamer()
    local token = settings.twitchPluginToken()
    settings.clearTwitchConnection()
    buildStreamers()
    if token ~= nil then
        api.pairDisconnect(token, function() end)
    end
end

local function isGroupIronman()
    local ok, enabled = pcall(function()
        return var.VarPlayer.FromID(id.VarPlayer.GROUP_IRONMAN_ENABLED)
    end)
    return ok and enabled == 1
end

local FRIENDS_TITLE_COMPONENTS = {
    function() return id.Component.TOPLEVEL_V2_PARENT_SUBOVERLAY_FRIENDS__FRIENDS_TITLE end,
    function() return id.Component.FRIENDS2__FRIENDS_TITLE end,
}

local function componentText(component)
    if type(component.text) == "string" then
        return component.text
    end
    if type(component.content) == "string" then
        return component.content
    end
    return nil
end

local cachedFriendsTitleText = {}
local CACHED_WORLD_TITLE_KEY_PREFIX = "runestream.cache.worldTitle."

local function getCachedWorldTitle(index)
    if cachedFriendsTitleText[index] ~= nil then
        return cachedFriendsTitleText[index]
    end
    local ok, value = pcall(function()
        return PersistentDB:GetString(CACHED_WORLD_TITLE_KEY_PREFIX .. index)
    end)
    if ok and type(value) == "string" and value ~= "" then
        cachedFriendsTitleText[index] = value
        return value
    end
    return nil
end

local function setCachedWorldTitle(index, text)
    cachedFriendsTitleText[index] = text
    pcall(function()
        PersistentDB:SetString(CACHED_WORLD_TITLE_KEY_PREFIX .. index, text)
    end)
end

local function redactWorldNumber()
    for index, resolve in ipairs(FRIENDS_TITLE_COMPONENTS) do
        local ok, combined = pcall(resolve)
        if ok and combined ~= nil then
            local ok2, component = pcall(function()
                return ui.Interfaces:GetComponent(combined)
            end)
            if ok2 and component ~= nil then
                local text = componentText(component)
                if text ~= nil then
                    local hasWorldNumber = text:find("RuneScape%s*%d+") ~= nil
                    if hasWorldNumber then
                        setCachedWorldTitle(index, text)
                    end

                    if settings.hideWorld() then
                        if hasWorldNumber then
                            pcall(function()
                                component.content = (text:gsub("(RuneScape%s*)%d+", "%1****"))
                            end)
                        end
                    elseif not hasWorldNumber then
                        local cached = getCachedWorldTitle(index)
                        if cached ~= nil then
                            pcall(function()
                                component.content = cached
                            end)
                        end
                    end
                end
            end
        end
    end
end

local function applyStreamerModeRedactions()
    redactWorldNumber()
end

local function buildStreamerPane(page, y, bottomReserved)
    local form = track(page:AddPanel({
        y = y,
        x = 0,
        width = 0,
        widthAnchor = 1,
        height = -(y + bottomReserved),
        heightAnchor = 1,
        scrollable = true,
        layout = { startY = 10, paddingLeft = 8, paddingRight = 8, paddingBottom = 76, rowGap = 6 },
    }))

    local background = ui.Rectangle.new(form.content)
    background:SetSize(0, 0, 1, 1)
    background.fill = true
    background.rgba = COLOUR.subRowBg
    background.clickthrough = true

    form:AddText({
        text = "Twitch Connection",
        height = 20,
        maxLines = 1,
        colour = COLOUR.gold,
        alignHorizontal = ui.AlignMode.CENTRE,
        x = 0,
        width = 0,
        widthAnchor = 1,
    })

    local login = settings.twitchConnectedLogin()

    if login == nil then
        if streamerPairingCode ~= nil then
            form:AddText({
                text = "Open this link in your browser",
                height = 16,
                maxLines = 1,
                marginTop = 10,
                alignHorizontal = ui.AlignMode.CENTRE,
                x = 0,
                width = 0,
                widthAnchor = 1,
            })
            form:AddText({
                text = "and approve access to connect:",
                height = 16,
                maxLines = 1,
                alignHorizontal = ui.AlignMode.CENTRE,
                x = 0,
                width = 0,
                widthAnchor = 1,
            })

            local linkUri = tostring(streamerPairingUri)
            local linkFieldWidth = math.max(1, currentPageWidth(page) - 32)
            local linkField
            linkField = form:AddTextField({
                text = linkUri,
                x = -(linkFieldWidth / 2),
                xAnchor = 0.5,
                width = linkFieldWidth,
                height = 26,
                marginTop = 16,
                onChange = function(_field, _reason, value)
                    if value ~= linkUri then
                        linkField:SetText(linkUri, false)
                    end
                end,
            })
        elseif streamerConnecting then
            form:AddText({
                text = "Connecting...",
                height = 18,
                maxLines = 1,
                marginTop = 10,
                x = 0,
                width = 0,
                widthAnchor = 1,
            })
        else
            if streamerPairingError ~= nil then
                form:AddText({
                    text = streamerPairingError,
                    colour = 0xD9503AFF,
                    height = 18,
                    maxLines = 2,
                    marginTop = 10,
                    x = 0,
                    width = 0,
                    widthAnchor = 1,
                })
            end

            local connectWidth = math.max(1, currentPageWidth(page) - 80)
            local connectButton = form:AddFancyButton("Connect to Twitch", startStreamerConnect, {
                marginTop = streamerPairingError ~= nil and 6 or 10,
                x = -(connectWidth / 2),
                xAnchor = 0.5,
                width = connectWidth,
                height = 28,
                variant = "positive",
            })
            connectButton.root:SetWidth(connectWidth)

            local connectIcon = ui.Sprite.new(connectButton.root)
            connectIcon:SetPos(14, 7, 0, 0)
            connectIcon:SetSize(14, 14, 0, 0)
            local twitchRes = resource("twitch_tab_active")
            if twitchRes then connectIcon.sprite = twitchRes end
            connectIcon.clickthrough = true
        end
    else
        form:AddText({
            text = "Connected as " .. login,
            colour = 0x5FD35AFF,
            height = 18,
            maxLines = 1,
            marginTop = 10,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })

        local live = settings.streamerLive()
        local override = settings.streamerLiveOverride()
        form:AddText({
            text = live and "Live" or "Offline",
            colour = live and COLOUR.live or COLOUR.textMuted,
            height = 18,
            maxLines = 1,
            marginTop = 6,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })

        form:AddText({
            text = "Streamer Mode",
            height = 18,
            maxLines = 1,
            colour = COLOUR.gold,
            marginTop = 14,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            width = 0,
            widthAnchor = 1,
        })

        form:AddCheckboxButton({
            { text = "Hide world number", value = "hideWorld", selected = settings.hideWorld() },
        }, {
            marginTop = 6,
            x = 8,
            width = -16,
            widthAnchor = 1,
            onChange = function(_control, _values, _value, selected)
                settings.setHideWorld(selected)
            end,
        })

        if isGroupIronman() then
            form:AddCheckboxButton({
                { text = "Hide group info (not available - game doesn't expose it)", value = "hideGroupInfo", selected = settings.hideGroupInfo(), disabled = true },
            }, {
                marginTop = 4,
                x = 8,
                width = -16,
                widthAnchor = 1,
                onChange = function() end,
            })
        end

        local pairWidth = math.max(1, currentPageWidth(page) - 16)
        local pairGap = 8
        local halfWidth = math.floor((pairWidth - pairGap) / 2)

        form:AddSimpleButton(override ~= nil and "Stop Simulating" or "Simulate Live", function()
            if override ~= nil then
                settings.setStreamerLiveOverride(nil)
                settings.setStreamerLive(false)
            else
                settings.setStreamerLiveOverride(true)
            end
            buildStreamers()
        end, {
            x = -(pairWidth / 2),
            xAnchor = 0.5,
            y = -66,
            yAnchor = 1,
            width = halfWidth,
            height = 24,
        })

        form:AddSimpleButton("Disconnect", disconnectStreamer, {
            x = -(pairWidth / 2) + halfWidth + pairGap,
            xAnchor = 0.5,
            y = -66,
            yAnchor = 1,
            width = halfWidth,
            height = 24,
        })
    end

    local backWidth = math.max(1, currentPageWidth(page) - 80)
    form:AddFancyButton("Back to List", closeStreamerPane, {
        x = -(backWidth / 2),
        xAnchor = 0.5,
        y = -34,
        yAnchor = 1,
        width = backWidth,
        variant = "neutral",
    })
end

local function buildChannelEditor(page, y, bottomReserved)
    local form = track(page:AddPanel({
        y = y,
        x = 0,
        width = 0,
        widthAnchor = 1,
        height = -(y + bottomReserved),
        heightAnchor = 1,
        scrollable = false,
    }))

    local background = ui.Rectangle.new(form.content)
    background:SetSize(0, 0, 1, 1)
    background.fill = true
    background.rgba = COLOUR.subRowBg
    background.clickthrough = true

    form:AddText({
        text = editorMode == "add" and "Add streamer" or "Remove streamer",
        height = 20,
        maxLines = 1,
        colour = COLOUR.gold,
        x = 8,
        y = 10,
        width = -16,
        widthAnchor = 1,
    })

    form:AddText({
        text = "Platform",
        height = 16,
        maxLines = 1,
        colour = COLOUR.textMuted,
        x = 8,
        y = 34,
        width = -16,
        widthAnchor = 1,
    })

    form:AddSimpleButton("Twitch", function()
        editorPlatform = "twitch"
        editorError = nil
        buildStreamers()
    end, {
        x = 8,
        y = 54,
        width = 78,
        height = 24,
        active = editorPlatform == "twitch",
    })

    form:AddSimpleButton("YouTube", function()
        editorPlatform = "youtube"
        editorError = nil
        buildStreamers()
    end, {
        x = 92,
        y = 54,
        width = 90,
        height = 24,
        active = editorPlatform == "youtube",
    })

    form:AddTextField({
        placeholder = "Channel name",
        text = draftText,
        maxLength = 64,
        onChange = function(_field, _reason, content)
            draftText = content
            editorError = nil
        end,
        onSubmit = confirmChannelEdit,
        x = 8,
        y = 88,
        width = -16,
        widthAnchor = 1,
        height = 26,
    })

    if editorError ~= nil then
        form:AddText({
            text = editorError,
            height = 24,
            maxLines = 2,
            colour = 0xFF6666FF,
            x = 8,
            y = 120,
            width = -16,
            widthAnchor = 1,
        })
    end

    local actionWidth = math.max(1, math.floor((currentPageWidth(page) - 24) / 2))
    local confirmButton = form:AddFancyButton("Confirm", confirmChannelEdit, {
        x = 8,
        y = -34,
        yAnchor = 1,
        width = actionWidth,
        variant = editorMode == "remove" and "negative" or "positive",
    })

    local backButton = form:AddFancyButton("Back", leaveChannelEditor, {
        x = -(actionWidth + 8),
        xAnchor = 1,
        y = -34,
        yAnchor = 1,
        width = actionWidth,
        variant = "neutral",
    })
    confirmButton.root:SetWidth(actionWidth)
    backButton.root:SetWidth(actionWidth)
end

local function buildFooter(page)
    local y = -(FOOTER_HEIGHT - 4)

    if editorMode == nil then
        track(page:AddSimpleButton(
            id.Sprite.AIF_CLANCHAT_ICONS_2,
            function()
                beginChannelEditor("add")
            end,
            {
                y = y,
                yAnchor = 1,
                height = 28,
                x = 6,
                width = 28,
                iconSize = 20,
            }
        ))

        track(page:AddSimpleButton(
            id.Sprite.AIF_CLANCHAT_ICONS_3,
            function()
                beginChannelEditor("remove")
            end,
            {
                y = y,
                yAnchor = 1,
                height = 28,
                x = 40,
                width = 28,
                iconSize = 20,
            }
        ))
    end
end

local function safeSection(page, label, y, fn)
    local ok = pcall(fn)
    if not ok then
        track(page:AddText({
            text = "[" .. label .. "] failed to render",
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

    if streamerPaneOpen then
        safeSection(page, "streamer-pane", 0, function()
            buildStreamerPane(page, 0, 0)
        end)
        return
    end

    safeSection(page, "header", 0, function()
        track(page:AddText({
            text = "Streamers List",
            font = SMALL_FONT,
            height = 12,
            maxLines = 1,
            colour = COLOUR.textSecondary,
            alignHorizontal = ui.AlignMode.CENTRE,
            x = 0,
            y = 0,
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

        local logo = ui.Sprite.new(page.content)
        logo:SetPos(groupX, 15, 0, 0)
        logo:SetSize(13, 13, 0, 0)
        local res4 = resource("logo_mark_header")
        if res4 then logo.sprite = res4 end
        logo.clickthrough = true
        track(logo)

        track(page:AddText({
            text = liveText,
            font = SMALL_FONT,
            height = 14,
            maxLines = 1,
            colour = COLOUR.gold,
            x = groupX + 13 + 5,
            y = 14,
            xAnchor = 0,
            yAnchor = 0,
            width = textWidth + 8,
            widthAnchor = 0,
        }))

        local streamerButton = track(page:AddSimpleButton(
            id.Sprite.RS3_ICON_TAB_SOCIAL,
            openStreamerPane,
            {
                y = 0,
                x = -34,
                xAnchor = 1,
                height = 28,
                width = 28,
                iconSize = 20,
            }
        ))

        local streamerIconRes = resource("icon_streamer_on_256")
        if streamerIconRes and streamerButton.root then
            local streamerIcon = ui.Sprite.new(streamerButton.root)
            streamerIcon:SetPos(4, 4, 0, 0)
            streamerIcon:SetSize(20, 20, 0, 0)
            streamerIcon.sprite = streamerIconRes
            streamerIcon.clickthrough = true
        end

        local dark, light = splitterLines(page.content, HEADER_HEIGHT, 0)
        track(dark)
        track(light)
    end)

    safeSection(page, "filter tabs", HEADER_HEIGHT + SPLITTER_HEIGHT, function()
        buildFilterTabs(page)
    end)

    safeSection(page, "footer", -FOOTER_HEIGHT, function()
        buildFooter(page)
        local fdark, flight = splitterLines(page.content, -(FOOTER_HEIGHT + SPLITTER_HEIGHT), 1)
        track(fdark)
        track(flight)
    end)

    local listTop = HEADER_HEIGHT + SPLITTER_HEIGHT + FILTER_TABS_HEIGHT
    safeSection(page, "list", listTop, function()
        local listBottomReserved = FOOTER_HEIGHT + SPLITTER_HEIGHT
        if editorMode ~= nil then
            buildChannelEditor(page, listTop, listBottomReserved)
        else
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
        end
    end)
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

local function onPermissionChanged(event)
    if event.permissionName ~= PluginPermissions.httpAccess then return end
    if parentComponent ~= nil then render() end
    if event.enabled then pollLiveStatus() end
end

local function onGameStateChanged(event)
    if event.newState == GameState.GAME and api.allowed() then pollLiveStatus() end
end

function M.init()
    Event.ContentLayerReady.Subscribe(LAYER_ID, onContentLayer)
    Event.OptionalPermissionChanged.Subscribe(PERMISSION_EVENT_ID, onPermissionChanged)
    Event.GameStateChanged.Subscribe(GAME_STATE_EVENT_ID, onGameStateChanged)
    pollLiveStatus()
end

function M.tick()
    if tickCounter % TICKS_PER_SECOND == 0 then
        applyStreamerModeRedactions()
    end

    if chatWindow ~= nil then
        local widthBucket = math.floor(chatWindow.contentWidth / CHAT_RESIZE_WIDTH_STEP)
        if
            widthBucket ~= chatLastWrapWidth
            and tickCounter - chatLastResizeRenderTick >= CHAT_RESIZE_INTERVAL_TICKS
        then
            chatLastWrapWidth = widthBucket
            chatLastResizeRenderTick = tickCounter
            renderChatMessages(true)
        else
            chatResizeAnchor = getChatScrollAnchor()
        end
    end

    tickChatEmotes()

    if chatWindow and chatWindow._runestreamFrameOutline then
        local locked = chatWindow.locked == true
        local hidden = locked or chatWindow.root.hidden == true or chatWindow.root.visibleGlobal == false
        chatWindow._runestreamFrameOutline.hidden = hidden
        if chatWindow._runestreamHeader then chatWindow._runestreamHeader.hidden = locked end
        if chatWindow.titleText then chatWindow.titleText.hidden = locked end
        if chatWindow.closeButton then chatWindow.closeButton.hidden = locked end
    end

    if mounting then
        mounting = false
        render()
    end

    tickCounter = tickCounter + 1

    if tickCounter % LIVE_CHECK_INTERVAL_TICKS == 0 then
        pollLiveStatus()
    end

    if streamerPairingCode ~= nil and tickCounter >= streamerNextPairingPollTick then
        streamerNextPairingPollTick = tickCounter + streamerPairingPollIntervalTicks
        pollStreamerPairing()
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
    Event.OptionalPermissionChanged.Unsubscribe(PERMISSION_EVENT_ID)
    Event.GameStateChanged.Unsubscribe(GAME_STATE_EVENT_ID)
    M.shutdown()
end

return M
