local M = {}

local DEATH_SOUND_ID = 11686

local BLACKOUT_DURATION_TICKS = 250
local BLACKOUT_FADE_TICKS = 25

local TINT_DURATION_TICKS = 200
local TINT_FADE_TICKS = 20
local TINT_MAX_ALPHA = 130
local TINT_COLOURS = {
    0xFF000000,
    0x00FF0000,
    0x0000FF00,
    0xFFFF0000,
    0xFF00FF00,
    0x00FFFF00,
    0xFF880000,
    0xFFFFFF00,
}

local VIGNETTE_DURATION_TICKS = 150
local VIGNETTE_THICKNESS = 40
local VIGNETTE_PULSE_PERIOD_TICKS = 20
local VIGNETTE_MIN_ALPHA = 40
local VIGNETTE_MAX_ALPHA = 180

local HIDE_EFFECTS = {
    hide_minimap = {
        durationTicks = 400,
        components = {
            function() return id.Component.TOPLEVEL_V2_MINIMAP__MINIMAP end,
            function() return id.Component.TOPLEVEL_V2_MINIMAP_CLASSIC__MINIMAP_HUD end,
            function() return id.Component.TOPLEVEL_V2_MINIMAP_LEGACY__MINIMAP_HUD_LEGACY end,
        },
    },
    hide_inventory = {
        durationTicks = 400,
        components = {
            function() return id.Component.TOPLEVEL_V2_INVENTORY__MAIN_LAYER end,
            function() return id.Component.TOPLEVEL_V2_PARENT_SUBOVERLAY_INVENTORY__MAIN_LAYER end,
        },
    },
    hide_action_bar = {
        durationTicks = 400,
        components = {
            function() return id.Component.TOPLEVEL_V2_PARENT_SUBOVERLAY_ACTION_BAR__COMBAT_BAR_ROOT end,
            function() return id.Component.TOPLEVEL_V2_COMBAT_BAR__COMBAT_BAR_ROOT end,
        },
    },
}

local FAKE_HP_DURATION_TICKS = 150
local FAKE_HP_VALUE = "1"
local HP_TEXT_COMPONENTS = {
    function() return id.Component.TOPLEVEL_V2_COMBAT_BAR__PLAYER_HEALTH end,
    function() return id.Component.TOPSTAT_HITPOINTS__HEALTH end,
    function() return id.Component.TOPLEVEL_V2_MINIMAP_CLASSIC__TOPSTAT_HITPOINTS end,
    function() return id.Component.TOPLEVEL_V2_MINIMAP_LEGACY__TOPSTAT_HITPOINTS end,
}

local blackoutRect
local blackoutTicksLeft = 0

local tintRect
local tintTicksLeft = 0
local tintBaseRgb = 0

local vignetteRects
local vignetteTicksLeft = 0

local hideState = {}

local fakeHpTicksLeft = 0
local fakeHpOriginal = {}

local function gameArea()
    return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
end

local function componentText(component)
    if type(component.text) == "string" then
        return component.text
    end
    if type(component.content) == "string" then
        return component.content
    end
    return nil
end

local function playDeathSound()
    pcall(function()
        audio.Play(DEATH_SOUND_ID)
    end)
end

local function startBlackout()
    blackoutTicksLeft = BLACKOUT_DURATION_TICKS
    if blackoutRect ~= nil then
        return
    end
    pcall(function()
        local rect = ui.Rectangle.new(gameArea())
        rect:SetSize(0, 0, 1, 1)
        rect.fill = true
        rect.clickthrough = false
        rect.rgba = 0x00000000
        blackoutRect = rect
    end)
end

local function stopBlackout()
    blackoutTicksLeft = 0
    if blackoutRect ~= nil then
        pcall(function()
            blackoutRect:Destroy()
        end)
        blackoutRect = nil
    end
end

local function startTint()
    tintTicksLeft = TINT_DURATION_TICKS
    tintBaseRgb = TINT_COLOURS[math.random(#TINT_COLOURS)]
    if tintRect ~= nil then
        return
    end
    pcall(function()
        local rect = ui.Rectangle.new(gameArea())
        rect:SetSize(0, 0, 1, 1)
        rect.fill = true
        rect.clickthrough = true
        rect.rgba = tintBaseRgb
        tintRect = rect
    end)
end

local function stopTint()
    tintTicksLeft = 0
    if tintRect ~= nil then
        pcall(function()
            tintRect:Destroy()
        end)
        tintRect = nil
    end
end

local function startVignette()
    vignetteTicksLeft = VIGNETTE_DURATION_TICKS
    if vignetteRects ~= nil then
        return
    end
    pcall(function()
        local parent = gameArea()

        local top = ui.Rectangle.new(parent)
        top:SetPos(0, 0, 0, 0)
        top:SetSize(0, VIGNETTE_THICKNESS, 1, 0)
        top.fill = true
        top.clickthrough = true

        local bottom = ui.Rectangle.new(parent)
        bottom:SetPos(0, -VIGNETTE_THICKNESS, 0, 1)
        bottom:SetSize(0, VIGNETTE_THICKNESS, 1, 0)
        bottom.fill = true
        bottom.clickthrough = true

        local left = ui.Rectangle.new(parent)
        left:SetPos(0, 0, 0, 0)
        left:SetSize(VIGNETTE_THICKNESS, 0, 0, 1)
        left.fill = true
        left.clickthrough = true

        local right = ui.Rectangle.new(parent)
        right:SetPos(-VIGNETTE_THICKNESS, 0, 1, 0)
        right:SetSize(VIGNETTE_THICKNESS, 0, 0, 1)
        right.fill = true
        right.clickthrough = true

        vignetteRects = { top, bottom, left, right }
    end)
end

local function stopVignette()
    vignetteTicksLeft = 0
    if vignetteRects ~= nil then
        for _, rect in ipairs(vignetteRects) do
            pcall(function()
                rect:Destroy()
            end)
        end
        vignetteRects = nil
    end
end

local function startHide(effectName)
    local cfg = HIDE_EFFECTS[effectName]
    if cfg == nil then
        return
    end
    local state = hideState[effectName]
    if state == nil then
        state = {}
        hideState[effectName] = state
    end
    state.ticksLeft = cfg.durationTicks
    if state.components ~= nil then
        return
    end
    state.components = {}
    for _, resolve in ipairs(cfg.components) do
        pcall(function()
            local combined = resolve()
            if combined ~= nil then
                local component = ui.Interfaces:GetComponent(combined)
                if component ~= nil and component.hidden ~= true then
                    component.hidden = true
                    state.components[#state.components + 1] = component
                end
            end
        end)
    end
end

local function stopHide(effectName)
    local state = hideState[effectName]
    if state == nil then
        return
    end
    state.ticksLeft = 0
    if state.components ~= nil then
        for _, component in ipairs(state.components) do
            pcall(function()
                component.hidden = false
            end)
        end
        state.components = nil
    end
end

local function applyFakeHpText(text)
    return (text:gsub("^[%d,]+", FAKE_HP_VALUE))
end

-- Called every tick while active, not just once - the client refreshes this display on its own
-- (same reason the world-number redaction has to keep reapplying), so a one-time write can get
-- silently overwritten before the effect's duration is up.
local function reapplyFakeLowHp()
    for index, resolve in ipairs(HP_TEXT_COMPONENTS) do
        pcall(function()
            local combined = resolve()
            if combined == nil then
                return
            end
            local component = ui.Interfaces:GetComponent(combined)
            if component == nil then
                return
            end
            local text = componentText(component)
            if text == nil then
                return
            end
            if fakeHpOriginal[index] == nil then
                fakeHpOriginal[index] = text
            end
            component.content = applyFakeHpText(text)
        end)
    end
end

local function startFakeLowHp()
    fakeHpTicksLeft = FAKE_HP_DURATION_TICKS
    reapplyFakeLowHp()
end

local function stopFakeLowHp()
    fakeHpTicksLeft = 0
    for index, resolve in ipairs(HP_TEXT_COMPONENTS) do
        if fakeHpOriginal[index] ~= nil then
            pcall(function()
                local combined = resolve()
                if combined ~= nil then
                    local component = ui.Interfaces:GetComponent(combined)
                    if component ~= nil then
                        component.content = fakeHpOriginal[index]
                    end
                end
            end)
            fakeHpOriginal[index] = nil
        end
    end
end

function M.handle(effect)
    if effect == "death" then
        playDeathSound()
    elseif effect == "blackout" then
        startBlackout()
    elseif effect == "tint" then
        startTint()
    elseif effect == "vignette" then
        startVignette()
    elseif effect == "fake_low_hp" then
        startFakeLowHp()
    elseif HIDE_EFFECTS[effect] ~= nil then
        startHide(effect)
    end
end

function M.init() end

function M.tick()
    if blackoutTicksLeft > 0 then
        blackoutTicksLeft = blackoutTicksLeft - 1

        if blackoutRect ~= nil then
            local elapsed = BLACKOUT_DURATION_TICKS - blackoutTicksLeft
            local alpha
            if elapsed < BLACKOUT_FADE_TICKS then
                alpha = math.floor(255 * elapsed / BLACKOUT_FADE_TICKS)
            elseif blackoutTicksLeft < BLACKOUT_FADE_TICKS then
                alpha = math.floor(255 * blackoutTicksLeft / BLACKOUT_FADE_TICKS)
            else
                alpha = 255
            end
            pcall(function()
                blackoutRect.rgba = alpha
            end)
        end

        if blackoutTicksLeft == 0 then
            stopBlackout()
        end
    end

    if tintTicksLeft > 0 then
        tintTicksLeft = tintTicksLeft - 1

        if tintRect ~= nil then
            local elapsed = TINT_DURATION_TICKS - tintTicksLeft
            local alpha
            if elapsed < TINT_FADE_TICKS then
                alpha = math.floor(TINT_MAX_ALPHA * elapsed / TINT_FADE_TICKS)
            elseif tintTicksLeft < TINT_FADE_TICKS then
                alpha = math.floor(TINT_MAX_ALPHA * tintTicksLeft / TINT_FADE_TICKS)
            else
                alpha = TINT_MAX_ALPHA
            end
            pcall(function()
                tintRect.rgba = tintBaseRgb + alpha
            end)
        end

        if tintTicksLeft == 0 then
            stopTint()
        end
    end

    if vignetteTicksLeft > 0 then
        vignetteTicksLeft = vignetteTicksLeft - 1

        if vignetteRects ~= nil then
            local elapsed = VIGNETTE_DURATION_TICKS - vignetteTicksLeft
            local phase = elapsed % VIGNETTE_PULSE_PERIOD_TICKS
            local half = VIGNETTE_PULSE_PERIOD_TICKS / 2
            local triangle = (phase < half) and (phase / half) or (2 - phase / half)
            local alpha = VIGNETTE_MIN_ALPHA + math.floor((VIGNETTE_MAX_ALPHA - VIGNETTE_MIN_ALPHA) * triangle)
            pcall(function()
                for _, rect in ipairs(vignetteRects) do
                    rect.rgba = 0xFF000000 + alpha
                end
            end)
        end

        if vignetteTicksLeft == 0 then
            stopVignette()
        end
    end

    for effectName, state in pairs(hideState) do
        if state.ticksLeft > 0 then
            state.ticksLeft = state.ticksLeft - 1
            if state.ticksLeft == 0 then
                stopHide(effectName)
            end
        end
    end

    if fakeHpTicksLeft > 0 then
        fakeHpTicksLeft = fakeHpTicksLeft - 1
        if fakeHpTicksLeft == 0 then
            stopFakeLowHp()
        else
            reapplyFakeLowHp()
        end
    end
end

function M.shutdown()
    stopBlackout()
    stopTint()
    stopVignette()
    for effectName in pairs(HIDE_EFFECTS) do
        stopHide(effectName)
    end
    stopFakeLowHp()
end

function M.close()
    M.shutdown()
end

return M
