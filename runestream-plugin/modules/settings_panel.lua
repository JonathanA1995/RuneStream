local M = {}

local settings = require("core/settings")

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
