local M = {}

local DEFAULT_DURATION_TICKS = 150
local VERTICAL_OFFSET = 1024
local STACK_SPACING = 150

local active = {}

function M.show(text, durationTicks)
    local ok, textObj = pcall(function()
        local gameArea = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
        local t = ui.Text.new(gameArea)
        t:SetSize(220, 32, 0, 0)
        t.content = text
        t.font = id.Font.MUSEO_SANS_11PT_REGULAR
        t.rgba = 0xFFFFFFFF
        t.isShadowed = true
        t.alignHorizontal = ui.AlignMode.CENTRE
        t.alignVertical = ui.AlignMode.CENTRE
        t.maxLines = 2
        t.clickthrough = true
        return t
    end)
    if not ok or textObj == nil then
        pcall(function()
            PersistentDB:SetString("debug.lastError.overheadShow", tostring(textObj))
        end)
        return
    end
    active[#active + 1] = { text = textObj, ticksLeft = durationTicks or DEFAULT_DURATION_TICKS }
end

function M.tick()
    if #active == 0 then
        return
    end

    local ok, err = pcall(function()
        local position = Player.GetEntity().position
        for i = #active, 1, -1 do
            local entry = active[i]
            local stackIndex = i - 1
            local offsetPos = position + Vector3.new(0, VERTICAL_OFFSET + stackIndex * STACK_SPACING, 0)
            local screen = ScreenConvert.Vector3ToScreen(offsetPos)
            if screen ~= nil then
                entry.text:SetPos(screen.x - 110, screen.y - 16, 0, 0)
            end

            entry.ticksLeft = entry.ticksLeft - 1
            if entry.ticksLeft <= 0 then
                pcall(function()
                    entry.text:Destroy()
                end)
                table.remove(active, i)
            end
        end
    end)
    if not ok then
        pcall(function()
            PersistentDB:SetString("debug.lastError.overheadTick", tostring(err))
        end)
    end
end

function M.init() end

function M.shutdown()
    for _, entry in ipairs(active) do
        pcall(function()
            entry.text:Destroy()
        end)
    end
    active = {}
end

function M.close()
    M.shutdown()
end

return M
