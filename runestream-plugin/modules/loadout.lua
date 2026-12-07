local M = {}

local settings = require("core/settings")
local api = require("core/api")
local json = require("zyklib/json")

local TICKS_PER_SECOND = require("core/time").TICKS_PER_SECOND
local FLUSH_TICKS = 5
local RECHECK_TICKS = TICKS_PER_SECOND * 2
local FORCE_PUSH_INTERVAL_TICKS = TICKS_PER_SECOND * 120
local LIVE_CHECK_INTERVAL_TICKS = TICKS_PER_SECOND * 5

local MAIN_INVENTORY_ID = 93
local WORN_EQUIPMENT_ID = 94
local MAX_SKILL_INDEX = 28
local MAX_SANE_SKILL_LEVEL = 300

local STATE_ID = "runestream:loadout"

local tickCounter = 0
local lastSnapshotJson
local lastPushTick = 0
local lastRebuildTick = 0
local dirty = true
local dirtyAtTick = 0
local nextLiveCheckTick = 0
local liveCheckInFlight = false

local function markDirty()
    if not dirty then
        dirty = true
        dirtyAtTick = tickCounter
    end
end

local function pollLiveStatus()
    local login = settings.twitchConnectedLogin()
    if login == nil or settings.streamerLiveOverride() ~= nil or liveCheckInFlight then
        return
    end
    liveCheckInFlight = true
    api.check({ { platform = "twitch", channel = login } }, function(result, list)
        liveCheckInFlight = false
        if not result.ok then
            return
        end
        local isLive = false
        for _, entry in ipairs(list or {}) do
            if entry.platform == "twitch" and entry.is_live then
                isLive = true
            end
        end
        settings.setStreamerLive(isLive)
    end)
end

local function readItems(invId)
    local items = {}
    pcall(function()
        local inv = Inventory.Find(invId)
        if inv == nil or not inv.isValid then
            return
        end
        local slots = inv:GetSlots()
        for index, slot in ipairs(slots) do
            if slot ~= nil and slot.obj ~= nil and slot.count ~= nil and slot.count > 0 then
                local itemId
                pcall(function()
                    itemId = slot.obj.id
                end)
                if itemId ~= nil then
                    items[#items + 1] = { slot = index - 1, item_id = itemId, count = slot.count }
                end
            end
        end
    end)
    return items
end

local function readMoneyPouch()
    local amount = 0
    pcall(function()
        local inv = Inventory.Find(config.Inv.MONEY_POUCH)
        if inv == nil or not inv.isValid then
            return
        end
        for _, slot in ipairs(inv:GetSlots()) do
            if slot ~= nil and slot.count ~= nil then
                amount = amount + slot.count
            end
        end
    end)
    return amount
end

local function readSkills()
    local skills = {}
    for skillIndex = 0, MAX_SKILL_INDEX do
        local ok, level = pcall(function()
            return Player.GetLevelUncapped(skillIndex)
        end)
        if ok and level ~= nil and level > 0 and level <= MAX_SANE_SKILL_LEVEL then
            local xp = 0
            pcall(function()
                xp = Player.GetXPUncapped(skillIndex) or 0
            end)
            skills[#skills + 1] = { skill_id = skillIndex, level = level, xp = xp }
        end
    end
    return skills
end

local function readQuestPoints()
    for _, domain in ipairs({ var.VarPlayer, var.VarClient, var.VarBit }) do
        local ok, variable = pcall(function()
            return domain["QP"]
        end)
        if ok and variable ~= nil then
            local okValue, value = pcall(function()
                return variable.value
            end)
            if okValue and type(value) == "number" then
                return value
            end
        end
    end
    return 0
end

local function readCombatLevel()
    local ok, level = pcall(function()
        return Player.GetCombatLevel()
    end)
    if ok and type(level) == "number" then
        return level
    end
    return 0
end

local function readQuests()
    local quests = {}
    local scanned, nilEntries = 0, 0
    pcall(function()
        for key, q in pairs(config.Quest) do
            scanned = scanned + 1
            if q == nil then
                nilEntries = nilEntries + 1
            else
                local started, finished = false, false
                pcall(function() started = q.hasStartedQuest == true end)
                pcall(function() finished = q.hasFinishedQuest == true end)
                if started or finished then
                    quests[#quests + 1] = { quest_id = tostring(key), started = started, finished = finished }
                end
            end
        end
    end)
    return quests, scanned - nilEntries
end

local function buildSnapshot()
    local displayName = ""
    pcall(function()
        displayName = Player.GetEntity().displayName or ""
    end)

    local weight = 0
    pcall(function()
        weight = Player.GetWeight() or 0
    end)

    local quests, questsTotal = readQuests()

    return {
        display_name = displayName,
        weight_kg = weight,
        money_pouch = readMoneyPouch(),
        inventory = readItems(MAIN_INVENTORY_ID),
        equipment = readItems(WORN_EQUIPMENT_ID),
        skills = readSkills(),
        combat_level = readCombatLevel(),
        quest_points = readQuestPoints(),
        quests = quests,
        quests_total = questsTotal,
        updated_at = 0,
    }
end

function M.init()
    pcall(function() Event.InventoryUpdated.Subscribe(STATE_ID, markDirty) end)
    pcall(function() Event.InventoryAdded.Subscribe(STATE_ID, markDirty) end)
    pcall(function() Event.InventoryRemoved.Subscribe(STATE_ID, markDirty) end)
    pcall(function() Event.SkillTransmit.Subscribe(STATE_ID, markDirty) end)
    pcall(function()
        Event.GameStateChanged.Subscribe(STATE_ID, function()
            lastSnapshotJson = nil
            markDirty()
        end)
    end)
end

function M.tick()
    tickCounter = tickCounter + 1

    local token = settings.twitchPluginToken()
    if token == nil then
        return
    end

    if tickCounter >= nextLiveCheckTick then
        nextLiveCheckTick = tickCounter + LIVE_CHECK_INTERVAL_TICKS
        pollLiveStatus()
    end

    if not settings.streamerLive() then
        return
    end

    local dueForRecheck = (tickCounter - lastRebuildTick) >= RECHECK_TICKS
    local dueForFlush = dirty and (tickCounter - dirtyAtTick) >= FLUSH_TICKS
    if not dueForRecheck and not dueForFlush then
        return
    end
    dirty = false
    lastRebuildTick = tickCounter

    local ok, snapshot = pcall(buildSnapshot)
    if not ok then
        return
    end

    local okEncode, encoded = pcall(function()
        return json.encode(snapshot)
    end)
    local unchanged = okEncode and encoded == lastSnapshotJson
    local dueForHeartbeat = (tickCounter - lastPushTick) >= FORCE_PUSH_INTERVAL_TICKS
    if unchanged and not dueForHeartbeat then
        return
    end
    if okEncode then
        lastSnapshotJson = encoded
    end
    lastPushTick = tickCounter

    api.pushLoadout(token, snapshot, function() end)
end

function M.shutdown()
    pcall(function() Event.InventoryUpdated.Unsubscribe(STATE_ID) end)
    pcall(function() Event.InventoryAdded.Unsubscribe(STATE_ID) end)
    pcall(function() Event.InventoryRemoved.Unsubscribe(STATE_ID) end)
    pcall(function() Event.SkillTransmit.Unsubscribe(STATE_ID) end)
    pcall(function() Event.GameStateChanged.Unsubscribe(STATE_ID) end)
end

function M.close()
    M.shutdown()
end

return M
