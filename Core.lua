local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Core
-- Namespace, event dispatch, internal messages, SavedVariables,
-- the current character's key and the slash command.
-- ============================================================

ns.VERSION = "1.3.0-beta-10"
ns.DB_VERSION = 1
ns.PREFIX = "|cff33ccffProfession Toolkit|r: "

local SETTING_DEFAULTS = {
    dockQueueWindow = true,
    showTooltip = true,
    trackRecipes = true,
    showMailPanels = true,
    showMinimapButton = true,
    -- Craft All and the queue cards' Craft buttons: a press also
    -- accepts the game's "Replace enchant?" box. Off unless the
    -- player turns it on (it replaces good enchants too).
    autoReplaceEnchant = false,
    scale = 1,
    minimapAngle = 200,
    -- "Default" is Profession Toolkit's own look (see Skin.lua).
    skin = "Default",
}

-- ============================================================
-- Output and value safety
-- ============================================================

function ns.Print(text)
    print(ns.PREFIX .. text)
end

function ns.IsSecret(value)
    if not issecretvalue then
        return false
    end
    local ok, result = pcall(issecretvalue, value)
    return ok and result == true
end

-- Returns a plain number, or nil for secret or non-number values.
function ns.SafeNumber(value)
    if type(value) ~= "number" or ns.IsSecret(value) then
        return nil
    end
    return value
end

-- ============================================================
-- Events and internal messages
-- One frame; listeners are kept in a table keyed by event name.
-- Internal messages (names starting with PTF_) use the same
-- table but are never registered on the frame.
-- ============================================================

local eventFrame = CreateFrame("Frame")
local listeners = {}

local function Dispatch(eventName, ...)
    local list = listeners[eventName]
    if not list then
        return
    end
    for index = 1, #list do
        local ok, err = pcall(list[index], ...)
        if not ok then
            ns.Print(string.format(L["error in %s: %s"], eventName, tostring(err)))
        end
    end
end

eventFrame:SetScript("OnEvent", function(_, eventName, ...)
    Dispatch(eventName, ...)
end)

function ns.On(
    eventName,
    callback,
    unit
)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(eventName) then
        return false
    end
    local list = listeners[eventName]
    if not list then
        list = {}
        listeners[eventName] = list
        if unit then
            eventFrame:RegisterUnitEvent(eventName, unit)
        else
            eventFrame:RegisterEvent(eventName)
        end
    end
    list[#list + 1] = callback
    return true
end

function ns.OnMessage(
    messageName,
    callback
)
    local list = listeners[messageName]
    if not list then
        list = {}
        listeners[messageName] = list
    end
    list[#list + 1] = callback
end

-- Queues or holdings changing can change what sub-crafts are needed,
-- so linked sub-craft queues are brought up to date first.
function ns.Fire(messageName, ...)
    if (messageName == "PTF_QUEUES_CHANGED" or messageName == "PTF_INVENTORY_CHANGED")
        and ns.Queue and ns.Queue.SyncSubCrafts and ns.Queue.SyncSubCrafts()
        and messageName ~= "PTF_QUEUES_CHANGED" then
        Dispatch("PTF_QUEUES_CHANGED")
    end
    Dispatch(messageName, ...)
end

-- ============================================================
-- Characters
-- ============================================================

function ns.GetCharacter(characterKey)
    local characters = ns.db.characters
    local record = characters[characterKey]
    if not record then
        record = {
            professions = {},
            bags = {},
            bank = {},
            mail = {},
            seen = {},
        }
        characters[characterKey] = record
    end
    return record
end

local function BuildPlayerKey()
    local name, surname = UnitName("player")
    if ns.IsSecret(name) or type(name) ~= "string" then
        return nil
    end
    if type(surname) == "string" and not ns.IsSecret(surname) and surname ~= "" then
        return name .. " " .. surname
    end
    return name
end

-- ============================================================
-- SavedVariables (read and created only in ADDON_LOADED)
-- ============================================================

local function InitDatabase()
    ProfessionToolkitForeverDB = ProfessionToolkitForeverDB or {}
    local db = ProfessionToolkitForeverDB

    db.version = db.version or ns.DB_VERSION
    db.settings = db.settings or {}
    for key, value in pairs(SETTING_DEFAULTS) do
        if db.settings[key] == nil then
            db.settings[key] = value
        end
    end
    db.characters = db.characters or {}
    db.queues = db.queues or {}
    db.inTransit = db.inTransit or {}
    db.nextQueueID = db.nextQueueID or 1
    db.vendorItems = db.vendorItems or {}
    db.craftables = db.craftables or {}
    db.unknownReagents = db.unknownReagents or {}
    db.debugLog = db.debugLog or {}
    -- beta-5 saved a docked offset as a screen position; drop it.
    db.settings.queueWindowPoint = nil
    db.settings.dockOffsetX = nil
    db.settings.dockOffsetY = nil

    ns.db = db
end

ns.On("ADDON_LOADED", function(loadedName)
    if loadedName == addonName then
        InitDatabase()
    end
end)

-- Core's PLAYER_LOGIN listener is registered first, so the player
-- key exists before any other module's PLAYER_LOGIN listener runs.
ns.On("PLAYER_LOGIN", function()
    ns.playerKey = BuildPlayerKey() or "Unknown"
    ns.GetCharacter(ns.playerKey)
end)

-- ============================================================
-- Slash command
-- ============================================================

-- Removing every queue needs the same request twice within
-- 10 seconds. (No StaticPopup: writing to Blizzard's popup table
-- taints it and blocks Blizzard's own protected calls.)
local CONFIRM_SECONDS = 10
local resetArmedAt

function ns.RequestRemoveAll()
    if resetArmedAt and GetTime() - resetArmedAt <= CONFIRM_SECONDS then
        resetArmedAt = nil
        ns.Queue.RemoveAll()
        ns.Print(L["all queues removed."])
        return true
    end
    resetArmedAt = GetTime()
    ns.Print(string.format(L["CONFIRM_REMOVE_ALL"], CONFIRM_SECONDS))
    return false
end

SLASH_PROFESSIONTOOLKITFOREVER1 = "/ptf"
SlashCmdList.PROFESSIONTOOLKITFOREVER = function(message)
    local command = string.lower(strtrim(message or ""))
    if command == "options" then
        ns.OpenOptions()
    elseif command == "reset" then
        ns.RequestRemoveAll()
    elseif command == "debug" or command == "debug clear" then
        ns.Debug.Toggle(command == "debug clear" and "clear" or nil)
    elseif command == "probe" then
        ns.Companions.Probe()
    elseif command == "unknown" then
        ns.Craftables.ShowUnknownReagents()
    elseif command == "report" then
        ns.ShowReportProblem()
    elseif command == "" then
        ns.ToggleQueueWindow()
    else
        ns.Print("/ptf  - " .. L["show or hide the queue window"])
        ns.Print("/ptf options  - " .. L["open settings"])
        ns.Print("/ptf reset  - " .. L["remove all queues"])
        ns.Print("/ptf unknown  - " .. L["list reagents Forever Categories doesn't know yet"])
        ns.Print("/ptf report  - " .. L["show the address for reporting a problem"])
    end
end
