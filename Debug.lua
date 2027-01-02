local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Debug recorder
-- /ptf debug        start or stop recording
-- /ptf debug clear  empty the log
-- Records mouse clicks (which frame), profession events, Craft-it
-- decisions and what is open, into ProfessionToolkitForeverDB.debugLog
-- (newest 400 lines). Reload or log out, then upload the file.
-- ============================================================

ns.Debug = {}

local Debug = ns.Debug
local MAX_LINES = 400

-- ============================================================
-- Log
-- ============================================================

function Debug.IsOn()
    return ns.db ~= nil and ns.db.debugOn == true
end

function Debug.Log(text)
    if not Debug.IsOn() then
        return
    end
    local log = ns.db.debugLog
    log[#log + 1] = date("%H:%M:%S") .. string.format(".%03d ", math.floor((GetTime() % 1) * 1000)) .. text
    while #log > MAX_LINES do
        table.remove(log, 1)
    end
end

-- A frame's name for the log. Some names are secret on Forever (a unit
-- frame or nameplate under the mouse): those are never compared or
-- printed, only noted.
local function SafeName(frame)
    if type(frame) ~= "table" then
        return ns.IsSecret(frame) and "(secret)" or tostring(frame)
    end
    if frame.GetDebugName then
        local ok, name = pcall(frame.GetDebugName, frame)
        if ok and ns.IsSecret(name) then
            return "(frame with a secret name)"
        end
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
    end
    if frame.GetName then
        local ok, name = pcall(frame.GetName, frame)
        if ok and ns.IsSecret(name) then
            return "(frame with a secret name)"
        end
        if ok and type(name) == "string" then
            return name
        end
    end
    return "(unnamed frame)"
end

local function Shown(frame)
    return type(frame) == "table" and frame.IsShown ~= nil and frame:IsShown() == true
end

-- What is open right now, in one line.
function Debug.Snapshot()
    local parts = {}
    local tradeSkill = C_TradeSkillUI
    local info = tradeSkill.GetBaseProfessionInfo and tradeSkill.GetBaseProfessionInfo()
    if type(info) == "table" then
        parts[#parts + 1] = "profession=" .. tostring(info.professionID) .. "/" .. tostring(info.professionName)
    end
    if tradeSkill.IsTradeSkillReady then
        parts[#parts + 1] = "ready=" .. tostring(tradeSkill.IsTradeSkillReady())
    end
    parts[#parts + 1] = "ProfessionsFrame=" .. tostring(Shown(ProfessionsFrame))
    if type(ProfessionsFrame) == "table" then
        local page = ProfessionsFrame.CraftingPage
        parts[#parts + 1] = "CraftingPage=" .. tostring(Shown(page))
        if ProfessionsFrame.GetTab then
            local ok, tab = pcall(ProfessionsFrame.GetTab, ProfessionsFrame)
            parts[#parts + 1] = "tab=" .. (ok and tostring(tab) or "?")
        end
    end
    parts[#parts + 1] = "ProfessionsBookFrame=" .. tostring(Shown(ProfessionsBookFrame))

    -- Any other shown top-level frame whose name starts "Profession".
    local others = {}
    for key, value in pairs(_G) do
        if type(key) == "string" and string.find(key, "^Profession") and key ~= "ProfessionsFrame" and key ~= "ProfessionsBookFrame"
            and type(value) == "table" and value.IsShown and value.GetParent then
            local ok, shown = pcall(value.IsShown, value)
            local okParent, parent = pcall(value.GetParent, value)
            if ok and shown and okParent and parent == UIParent then
                others[#others + 1] = key
            end
        end
    end
    table.sort(others)
    if #others > 0 then
        parts[#parts + 1] = "alsoShown=" .. table.concat(others, ",")
    end
    return table.concat(parts, " ")
end

local function FormatArgs(...)
    local parts = {}
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if ns.IsSecret(value) then
            parts[#parts + 1] = "<secret>"
        else
            parts[#parts + 1] = tostring(value)
        end
    end
    return table.concat(parts, " | ")
end

-- ============================================================
-- Recording
-- ============================================================

local EVENTS = {
    "TRADE_SKILL_SHOW",
    "TRADE_SKILL_CLOSE",
    "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "OPEN_RECIPE_RESPONSE",
    "ADDON_ACTION_BLOCKED",
    "ADDON_ACTION_FORBIDDEN",
}

for _, eventName in ipairs(EVENTS) do
    local name = eventName
    ns.On(name, function(...)
        if Debug.IsOn() then
            Debug.Log(name .. ": " .. FormatArgs(...) .. "  [" .. Debug.Snapshot() .. "]")
        end
    end)
end

-- Which frame each mouse click lands on (tabs, buttons, windows).
ns.On("GLOBAL_MOUSE_DOWN", function(button)
    if not Debug.IsOn() then
        return
    end
    local foci = {}
    if GetMouseFoci then
        foci = GetMouseFoci() or {}
    elseif GetMouseFocus then
        foci = { GetMouseFocus() }
    end
    local names = {}
    for _, frame in ipairs(foci) do
        names[#names + 1] = SafeName(frame)
    end
    Debug.Log("click " .. tostring(button) .. ": " .. (#names > 0 and table.concat(names, " > ") or "(world)"))
end)

-- ============================================================
-- Commands
-- ============================================================

function Debug.Toggle(argument)
    if argument == "clear" then
        ns.db.debugLog = {}
        ns.Print("debug log cleared.")
        return
    end
    ns.db.debugOn = not ns.db.debugOn
    if ns.db.debugOn then
        Debug.Log("---- recording on, build " .. tostring((select(2, GetBuildInfo()))) .. "  [" .. Debug.Snapshot() .. "]")
        ns.Print("debug recording ON. Do the steps, then /ptf debug to stop and /reload to save.")
    else
        Debug.Log("---- recording off")
        ns.Print("debug recording OFF (" .. #ns.db.debugLog .. " lines). /reload or log out to save, then upload ProfessionToolkitForever.lua.")
    end
end
