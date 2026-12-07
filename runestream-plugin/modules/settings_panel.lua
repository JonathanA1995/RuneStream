local M = {}

local settings = require("core/settings")
local panel = require("modules/panel")

local STATE_ID = "runestream:settings"

local view
local parentComponent
local mounting = false

local render
local build
local teardown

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
