local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Craftables
-- When a character opens one of its professions, every recipe it
-- has learned is recorded by the item it makes. The shopping list
-- uses this for items no character has and no vendor sells: who
-- can craft it, and from what.
-- Saved as craftables[outputItemID][character] = {
--   recipeID, recipeName, professionName, outputQty,
--   reagents = { { itemID, perCraft } } }
-- ============================================================

ns.Craftables = {}

local Craftables = ns.Craftables
local scannedThisSession = {}

-- ============================================================
-- Recording
-- ============================================================

local function IsOwnProfession()
    local tradeSkill = C_TradeSkillUI
    if tradeSkill.IsTradeSkillLinked and tradeSkill.IsTradeSkillLinked() then
        return false
    end
    if tradeSkill.IsTradeSkillGuild and tradeSkill.IsTradeSkillGuild() then
        return false
    end
    if tradeSkill.IsNPCCrafting and tradeSkill.IsNPCCrafting() then
        return false
    end
    return true
end

-- Reads every learned recipe of the open profession, once per
-- profession per session (newly learned recipes are added below).
local function ScanOpenProfession()
    local tradeSkill = C_TradeSkillUI
    if not tradeSkill.IsTradeSkillReady or not tradeSkill.IsTradeSkillReady() or not IsOwnProfession() then
        return
    end
    local info = tradeSkill.GetBaseProfessionInfo and tradeSkill.GetBaseProfessionInfo()
    local professionID = type(info) == "table" and ns.SafeNumber(info.professionID)
    if not professionID or professionID == 0 or scannedThisSession[professionID] then
        return
    end
    local recipeIDs = tradeSkill.GetAllRecipeIDs and tradeSkill.GetAllRecipeIDs()
    if type(recipeIDs) ~= "table" or #recipeIDs == 0 then
        return
    end
    scannedThisSession[professionID] = true

    for _, recipeID in ipairs(recipeIDs) do
        Craftables.Record(recipeID)
    end
end

-- The profession a recipe belongs to. The recipe list can hold more
-- than the open profession's recipes (seen on build 71309), so the
-- name comes from the recipe itself, never from the open tab.
local function ProfessionNameFor(recipeID)
    if not C_TradeSkillUI.GetTradeSkillLineForRecipe then
        return nil
    end
    local ok, _, professionName = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
    if ok and type(professionName) == "string" and professionName ~= "" then
        return professionName
    end
    return nil
end

function Craftables.Record(recipeID)
    local recipe = C_TradeSkillUI.GetRecipeInfo(recipeID)
    if type(recipe) ~= "table" or not recipe.learned or recipe.isDummyRecipe or recipe.isRecraft or recipe.isSalvageRecipe then
        return
    end
    local reagents, outputItemID, outputQty = ns.Queue.ReadRecipe(recipeID)
    if not outputItemID or not reagents or #reagents == 0 then
        return
    end
    local byCharacter = ns.db.craftables[outputItemID]
    if not byCharacter then
        byCharacter = {}
        ns.db.craftables[outputItemID] = byCharacter
    end
    byCharacter[ns.playerKey] = {
        recipeID = recipeID,
        recipeName = recipe.name,
        professionName = ProfessionNameFor(recipeID),
        outputQty = math.max(1, outputQty or 1),
        reagents = reagents,
    }
end

-- ============================================================
-- Lookup
-- ============================================================

-- Who can craft an item: returns character, recipe data, or nil.
-- The preferred character (usually the queue's crafter) wins.
function Craftables.Find(
    itemID,
    preferredCharacter
)
    local byCharacter = ns.db.craftables[itemID]
    if not byCharacter then
        return nil
    end
    if preferredCharacter and byCharacter[preferredCharacter] then
        return preferredCharacter, byCharacter[preferredCharacter]
    end
    local names = {}
    for name in pairs(byCharacter) do
        names[#names + 1] = name
    end
    table.sort(names)
    if names[1] then
        return names[1], byCharacter[names[1]]
    end
    return nil
end

-- ============================================================
-- Events
-- ============================================================

ns.On("TRADE_SKILL_SHOW", ScanOpenProfession)
ns.On("TRADE_SKILL_LIST_UPDATE", ScanOpenProfession)

ns.On("NEW_RECIPE_LEARNED", function(recipeID)
    local id = ns.SafeNumber(recipeID)
    if id then
        Craftables.Record(id)
    end
end)

-- beta-10 to beta-15 saved the open tab's name: correct it once.
ns.On("PLAYER_LOGIN", function()
    if ns.db.craftablesNamesFixed then
        return
    end
    for _, byCharacter in pairs(ns.db.craftables) do
        for _, craft in pairs(byCharacter) do
            craft.professionName = ProfessionNameFor(craft.recipeID) or craft.professionName
        end
    end
    ns.db.craftablesNamesFixed = true
end)
