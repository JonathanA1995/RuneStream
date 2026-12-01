local M = {}

local settings = require("core/settings")
local api = require("core/api")

local TICKS_PER_SECOND = 50
local PUSH_INTERVAL_TICKS = TICKS_PER_SECOND * 10
local FORCE_PUSH_INTERVAL_TICKS = TICKS_PER_SECOND * 120

local MAIN_INVENTORY_ID = 93
local WORN_EQUIPMENT_ID = 94
local MAX_SKILL_INDEX = 28
local MAX_SANE_SKILL_LEVEL = 300

local tickCounter = 0
local lastSnapshotJson
local lastPushTick = 0

local function readItems(invId, debugKey)
    local items = {}
    local ok, err = pcall(function()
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
    if not ok then
        pcall(function()
            PersistentDB:SetString(debugKey, tostring(err))
        end)
    end
    return items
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

local function readQuests()
    local quests = {}
    local scanned, nilEntries, startedErrors, finishedErrors, anyProgress = 0, 0, 0, 0, 0
    local ok, err = pcall(function()
        for key, q in pairs(config.Quest) do
            scanned = scanned + 1
            if q == nil then
                nilEntries = nilEntries + 1
            else
                local started, finished = false, false
                local okS = pcall(function() started = q.hasStartedQuest == true end)
                local okF = pcall(function() finished = q.hasFinishedQuest == true end)
                if not okS then startedErrors = startedErrors + 1 end
                if not okF then finishedErrors = finishedErrors + 1 end
                if started or finished then
                    anyProgress = anyProgress + 1
                    quests[#quests + 1] = { quest_id = tostring(key), started = started, finished = finished }
                end
            end
        end
    end)
    pcall(function()
        PersistentDB:SetString("debug.loadout.questScan",
            "ok=" .. tostring(ok) .. " err=" .. tostring(err)
                .. " scanned=" .. scanned .. " nil=" .. nilEntries
                .. " startedErrors=" .. startedErrors .. " finishedErrors=" .. finishedErrors
                .. " anyProgress=" .. anyProgress)
    end)
    return quests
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

    return {
        display_name = displayName,
        weight_kg = weight,
        inventory = readItems(MAIN_INVENTORY_ID, "debug.lastError.loadoutInventory"),
        equipment = readItems(WORN_EQUIPMENT_ID, "debug.lastError.loadoutEquipment"),
        skills = readSkills(),
        quests = readQuests(),
        updated_at = 0,
    }
end

function M.init() end

function M.tick()
    tickCounter = tickCounter + 1
    if tickCounter % PUSH_INTERVAL_TICKS ~= 0 then
        return
    end

    local token = settings.twitchPluginToken()
    if token == nil then
        return
    end

    local ok, snapshot = pcall(buildSnapshot)
    if not ok then
        pcall(function()
            PersistentDB:SetString("debug.lastError.loadoutBuild", tostring(snapshot))
        end)
        return
    end

    local okEncode, json = pcall(function()
        return require("zyklib/json").encode(snapshot)
    end)
    local unchanged = okEncode and json == lastSnapshotJson
    local dueForHeartbeat = (tickCounter - lastPushTick) >= FORCE_PUSH_INTERVAL_TICKS
    if unchanged and not dueForHeartbeat then
        return
    end
    if okEncode then
        lastSnapshotJson = json
    end
    lastPushTick = tickCounter

    pcall(function()
        PersistentDB:SetString("debug.loadout.lastSnapshot", okEncode and json or "(encode failed)")
    end)

    api.pushLoadout(token, snapshot, function(result)
        if not result.ok then
            pcall(function()
                PersistentDB:SetString("debug.lastError.loadoutPush", tostring(result.message))
            end)
        end
    end)
end

function M.shutdown() end
function M.close() end

return M
