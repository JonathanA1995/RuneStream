local panel = require("modules/panel")
local settingsPanel = require("modules/settings_panel")
local loadout = require("modules/loadout")
local notifications = require("modules/notifications")
local bitsEffects = require("modules/bits_effects")

local LOGIC_ID = "runestream:logic"

local MODULES = { panel, settingsPanel, loadout, notifications, bitsEffects }

local function guard(fn)
    if fn ~= nil then
        pcall(fn)
    end
end

local function onLogic()
    for _, module in ipairs(MODULES) do
        guard(module.tick)
    end
end

PluginShutdown = function()
    Event.Logic.Unsubscribe(LOGIC_ID)
    for i = #MODULES, 1, -1 do
        guard(MODULES[i].close)
    end
end

for _, module in ipairs(MODULES) do
    guard(module.init)
end

Event.Logic.Subscribe(LOGIC_ID, onLogic)
