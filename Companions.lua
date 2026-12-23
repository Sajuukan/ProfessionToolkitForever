local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Companions
-- Read-only links to Mailbox Forever and Bank-it Forever.
-- Nothing here writes to their data or calls their functions
-- that change state. Everything is checked before use, so a
-- change in either addon only removes the extra information.
-- ============================================================

ns.Companions = {}

local function IsLoaded(name)
    return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) == true
end

function ns.Companions.HasMailboxForever()
    return IsLoaded("MailboxForever") and type(MailboxForeverDB) == "table"
end

function ns.Companions.HasBankItForever()
    return IsLoaded("BankItForever") and type(BankItForeverDB) == "table"
end

-- Adds a "First Last" style name to the set if it looks like one.
local function AddName(
    names,
    value
)
    if type(value) == "string" and value ~= "" then
        names[value] = true
    end
end

-- Character names Mailbox Forever knows, as a set.
-- Characters may be keyed by name or stored as a list of names;
-- ProfessionTargets values and BankAlt are names too.
function ns.Companions.GetMailboxCharacters()
    local names = {}
    if not ns.Companions.HasMailboxForever() then
        return names
    end

    local characters = MailboxForeverDB.Characters
    if type(characters) == "table" then
        for key, value in pairs(characters) do
            if type(key) == "string" then
                AddName(names, key)
            else
                AddName(names, value)
            end
        end
    end

    local targets = MailboxForeverDB.ProfessionTargets
    if type(targets) == "table" then
        for _, value in pairs(targets) do
            AddName(names, value)
        end
    end

    AddName(names, MailboxForeverDB.BankAlt)
    return names
end

-- Mailbox Forever's profession target for a profession name, if any.
function ns.Companions.GetMailboxTarget(professionName)
    if not ns.Companions.HasMailboxForever() then
        return nil
    end
    local targets = MailboxForeverDB.ProfessionTargets
    if type(targets) ~= "table" or type(professionName) ~= "string" then
        return nil
    end
    local value = targets[professionName]
    if type(value) == "string" and value ~= "" then
        return value
    end
    return nil
end

-- All characters this account is known to have: our own records
-- plus anything Mailbox Forever knows. Used to decide which sent
-- mail counts as "in transit" to one of your characters.
function ns.Companions.GetKnownCharacters()
    local names = ns.Companions.GetMailboxCharacters()
    for key in pairs(ns.db.characters) do
        names[key] = true
    end
    for key in pairs(ns.Companions.GetSyndicatorCharacters() or {}) do
        names[key] = true
    end
    return names
end

-- ============================================================
-- Syndicator (read-only): bags, bank and mail per character.
-- Probe on build 71309: Syndicator.API.GetInventoryInfoByItemID
-- returns characters = { { character = "First Last", bags, bank,
-- mail, ... } } and GetAllCharacters returns "First Last-Realm".
-- Answers are cached briefly; Syndicator's own update callbacks,
-- when they exist, clear the cache early.
-- ============================================================

local CACHE_SECONDS = 2
local itemCache = {}
local itemCacheTime = 0
local characterSet
local characterSetTime = 0

function ns.Companions.HasSyndicator()
    if not IsLoaded("Syndicator") or type(Syndicator) ~= "table" then
        return false
    end
    local api = Syndicator.API
    if type(api) ~= "table" or type(api.GetInventoryInfoByItemID) ~= "function" then
        return false
    end
    if type(api.IsReady) == "function" then
        local ok, ready = pcall(api.IsReady)
        return ok and ready == true
    end
    return true
end

function ns.Companions.ClearSyndicatorCache()
    itemCache = {}
    characterSet = nil
end

-- Set of "First Last" names Syndicator has data for, or nil.
function ns.Companions.GetSyndicatorCharacters()
    if not ns.Companions.HasSyndicator() or type(Syndicator.API.GetAllCharacters) ~= "function" then
        return nil
    end
    if characterSet and GetTime() - characterSetTime < 10 then
        return characterSet
    end
    local ok, list = pcall(Syndicator.API.GetAllCharacters)
    if not ok or type(list) ~= "table" then
        return nil
    end
    characterSet = {}
    for _, fullName in ipairs(list) do
        if type(fullName) == "string" then
            local name = string.match(fullName, "^(.-)%-[^%-]+$") or fullName
            characterSet[name] = true
        end
    end
    characterSetTime = GetTime()
    return characterSet
end

-- name -> { bags, bank, mail } for one item, or nil when
-- Syndicator is not available. Characters missing from the
-- result have none of the item.
function ns.Companions.GetSyndicatorCounts(itemID)
    if not ns.Companions.HasSyndicator() then
        return nil
    end
    if GetTime() - itemCacheTime > CACHE_SECONDS then
        itemCache = {}
        itemCacheTime = GetTime()
    end
    local cached = itemCache[itemID]
    if cached ~= nil then
        return cached or nil
    end

    local ok, info = pcall(Syndicator.API.GetInventoryInfoByItemID, itemID, false, false)
    if not ok or type(info) ~= "table" or type(info.characters) ~= "table" then
        itemCache[itemID] = false
        return nil
    end
    local counts = {}
    for _, entry in ipairs(info.characters) do
        if type(entry) == "table" and type(entry.character) == "string" then
            counts[entry.character] = {
                bags = tonumber(entry.bags) or 0,
                bank = tonumber(entry.bank) or 0,
                mail = tonumber(entry.mail) or 0,
            }
        end
    end
    itemCache[itemID] = counts
    return counts
end

local function HookSyndicatorUpdates()
    if not ns.Companions.HasSyndicator() then
        return
    end
    local registry = Syndicator.CallbackRegistry
    if type(registry) ~= "table" or type(registry.RegisterCallback) ~= "function" then
        return
    end
    local owner = {}
    for _, eventName in ipairs({ "BagCacheUpdate", "MailCacheUpdate" }) do
        pcall(registry.RegisterCallback, registry, eventName, function()
            ns.Companions.ClearSyndicatorCache()
            ns.Fire("PTF_INVENTORY_CHANGED")
        end, owner)
    end
end

ns.On("PLAYER_LOGIN", HookSyndicatorUpdates)

-- ============================================================
-- /ptf probe: records what Syndicator and TradeSkill Master
-- expose on this client, to decide how to use them as extra
-- "who has what" sources. Writes ProfessionToolkitForeverDB.probe.
-- Only reads tables and calls lookup functions inside pcall.
-- ============================================================

local function Describe(
    value,
    depth
)
    if ns.IsSecret(value) then
        return "<secret>"
    end
    if type(value) ~= "table" then
        return tostring(value)
    end
    if depth <= 0 then
        return "{...}"
    end
    local parts = {}
    for key, inner in pairs(value) do
        parts[#parts + 1] = tostring(key) .. "=" .. Describe(inner, depth - 1)
        if #parts >= 25 then
            parts[#parts + 1] = "..."
            break
        end
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function ListKeys(tableValue)
    local keys = {}
    if type(tableValue) ~= "table" then
        return "not a table (" .. type(tableValue) .. ")"
    end
    for key, inner in pairs(tableValue) do
        keys[#keys + 1] = tostring(key) .. "(" .. type(inner) .. ")"
    end
    table.sort(keys)
    return table.concat(keys, ", ")
end

-- An item ID to test with: the first reagent of any queue.
local function SampleItemID()
    for _, queue in pairs(ns.db.queues) do
        if queue.reagents[1] then
            return queue.reagents[1].itemID
        end
    end
    return 2318
end

function ns.Companions.Probe()
    local lines = {}
    local function Log(text)
        lines[#lines + 1] = text
    end
    local itemID = SampleItemID()
    Log("build " .. tostring((select(2, GetBuildInfo()))) .. " / " .. tostring(ns.playerKey) .. " / sample itemID " .. itemID)

    -- Syndicator
    Log("Syndicator loaded: " .. tostring(IsLoaded("Syndicator")))
    if type(Syndicator) == "table" then
        Log("Syndicator keys: " .. ListKeys(Syndicator))
        Log("Syndicator.API keys: " .. ListKeys(Syndicator.API))
        local api = type(Syndicator.API) == "table" and Syndicator.API or {}
        if type(api.GetInventoryInfoByItemID) == "function" then
            local ok, result = pcall(api.GetInventoryInfoByItemID, itemID, false, false)
            Log("GetInventoryInfoByItemID ok=" .. tostring(ok) .. " " .. Describe(result, 4))
        end
        if type(api.GetAllCharacters) == "function" then
            local ok, result = pcall(api.GetAllCharacters)
            Log("GetAllCharacters ok=" .. tostring(ok) .. " " .. Describe(result, 2))
        end
        if type(api.GetCurrentCharacter) == "function" then
            local ok, result = pcall(api.GetCurrentCharacter)
            Log("GetCurrentCharacter ok=" .. tostring(ok) .. " " .. Describe(result, 2))
        end
    end

    -- TradeSkill Master
    Log("TradeSkillMaster loaded: " .. tostring(IsLoaded("TradeSkillMaster")))
    if type(TSM_API) == "table" then
        Log("TSM_API keys: " .. ListKeys(TSM_API))
        local itemString = "i:" .. itemID
        for _, name in ipairs({ "GetPlayerTotals", "GetGuildTotal", "GetAuctionQuantity" }) do
            if type(TSM_API[name]) == "function" then
                local results = { pcall(TSM_API[name], itemString) }
                local ok = table.remove(results, 1)
                local shown = {}
                for index = 1, #results do
                    shown[index] = Describe(results[index], 2)
                end
                Log(name .. "(" .. itemString .. ") ok=" .. tostring(ok) .. " " .. table.concat(shown, " | "))
            end
        end
        if type(TSM_API.GetCharacters) == "function" then
            local ok, result = pcall(TSM_API.GetCharacters, {})
            Log("GetCharacters ok=" .. tostring(ok) .. " " .. Describe(result, 2))
        end
    end

    ns.db.probe = {
        time = date("%Y-%m-%d %H:%M:%S"),
        lines = lines,
    }
    ns.Print("probe saved (" .. #lines .. " lines). /reload or log out, then upload ProfessionToolkitForever.lua.")
end
