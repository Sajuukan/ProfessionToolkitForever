local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Queue
-- Queue data, reagent needs, the "who still needs what" math,
-- craft counting and recipe tracking.
-- ============================================================

ns.Queue = {}

local Queue = ns.Queue
local BASIC_REAGENT = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1

-- ============================================================
-- Recipe tracking (Track Recipe box in the profession window)
-- ============================================================

local function CanTrack()
    return C_TradeSkillUI.SetRecipeTracked ~= nil and C_TradeSkillUI.IsRecipeTracked ~= nil
end

local function TrackRecipe(queue)
    if not ns.db.settings.trackRecipes or not CanTrack() then
        return
    end
    if C_TradeSkillUI.IsRecipeTracked(queue.recipeID, false) then
        return
    end
    local ok = pcall(C_TradeSkillUI.SetRecipeTracked, queue.recipeID, true, false)
    queue.weTracked = ok or nil
end

local function UntrackRecipe(queue)
    if not queue.weTracked or not CanTrack() then
        return
    end
    -- Tracking belongs to the character that queued the recipe.
    if queue.creator ~= ns.playerKey then
        return
    end
    pcall(C_TradeSkillUI.SetRecipeTracked, queue.recipeID, false, false)
    queue.weTracked = nil
end

-- ============================================================
-- Reading a recipe
-- ============================================================

-- Returns reagents (basic, required: { itemID, perCraft }), the
-- output item ID and how many one craft makes; nil if unreadable.
function Queue.ReadRecipe(recipeID)
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
    if type(schematic) ~= "table" or type(schematic.reagentSlotSchematics) ~= "table" then
        return nil
    end
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local first = type(slot.reagents) == "table" and slot.reagents[1]
        if slot.reagentType == BASIC_REAGENT and slot.required and first and first.itemID then
            reagents[#reagents + 1] = {
                itemID = first.itemID,
                perCraft = slot.quantityRequired or 1,
            }
        end
    end
    return reagents, schematic.outputItemID, schematic.quantityMin or 1
end

-- ============================================================
-- Adding, changing and removing
-- ============================================================

function Queue.FindOwn(recipeID)
    for _, queue in pairs(ns.db.queues) do
        if queue.creator == ns.playerKey and queue.recipeID == recipeID then
            return queue
        end
    end
    return nil
end

function Queue.Add(
    recipeID,
    crafts
)
    local existing = Queue.FindOwn(recipeID)
    if existing then
        existing.count = existing.count + crafts
        ns.Print(string.format(L["%s queue is now x%d."], existing.recipeName, existing.count - existing.crafted))
        ns.Fire("PTF_QUEUES_CHANGED")
        return existing
    end

    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeID)
    local reagents, outputItemID, outputQty = Queue.ReadRecipe(recipeID)
    if not recipeInfo or not reagents then
        ns.Print(L["could not read that recipe. Select it again and retry."])
        return nil
    end
    if #reagents == 0 then
        ns.Print(string.format(L["%s has no basic reagents to queue."], tostring(recipeInfo.name)))
        return nil
    end

    -- Not on the WoW Forever allowlist (build 1.60.1.70338), though it works
    -- in game: call it only if it exists, and carry on without the
    -- profession (cards then say "Queue · Profession") if it fails.
    local skillLineID, professionName, professionID
    if C_TradeSkillUI.GetTradeSkillLineForRecipe then
        local ok, lineID, name, profID = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, recipeID)
        if ok then
            skillLineID, professionName, professionID = lineID, name, profID
        end
    end

    local queue = {
        id = ns.db.nextQueueID,
        creator = ns.playerKey,
        recipeID = recipeID,
        recipeName = recipeInfo.name,
        icon = recipeInfo.icon,
        outputItemID = outputItemID,
        outputQty = math.max(1, outputQty or 1),
        professionID = professionID,
        skillLineID = skillLineID,
        professionName = professionName,
        count = crafts,
        crafted = 0,
        reagents = reagents,
        created = time(),
    }
    ns.db.queues[queue.id] = queue
    ns.db.nextQueueID = queue.id + 1

    TrackRecipe(queue)
    ns.Print(string.format(L["queued %s x%d."], queue.recipeName, crafts))
    ns.Fire("PTF_QUEUES_CHANGED")
    return queue
end

function Queue.ChangeCount(
    queueID,
    delta
)
    local queue = ns.db.queues[queueID]
    if not queue then
        return
    end
    local remaining = queue.count - queue.crafted + delta
    if remaining < 1 then
        remaining = 1
    end
    queue.count = queue.crafted + remaining
    ns.Fire("PTF_QUEUES_CHANGED")
end

-- Fills in a queue's icon and output item when they were not
-- saved (queues made before beta-10) or could not be read then.
function Queue.EnsureArt(queue)
    if queue.icon and queue.outputItemID then
        return
    end
    if not queue.icon then
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, queue.recipeID)
        if ok and type(info) == "table" and info.icon then
            queue.icon = info.icon
        end
    end
    if not queue.outputItemID then
        local ok, _, outputItemID = pcall(Queue.ReadRecipe, queue.recipeID)
        if ok and outputItemID then
            queue.outputItemID = outputItemID
        end
    end
    if not queue.icon and queue.outputItemID and C_Item.GetItemIconByID then
        queue.icon = C_Item.GetItemIconByID(queue.outputItemID)
    end
end

-- Sets how many crafts are left (from the count box).
-- Items made per craft. Saved on queues made from 1.0.3; older
-- queues read it from the recipe list (or 1 when unknown).
function Queue.GetOutputQty(queue)
    if queue.outputQty then
        return queue.outputQty
    end
    local craftables = ns.db.craftables and queue.outputItemID and ns.db.craftables[queue.outputItemID]
    local craft = craftables and craftables[queue.creator]
    if craft and craft.recipeID == queue.recipeID and craft.outputQty then
        return craft.outputQty
    end
    return 1
end

function Queue.SetRemaining(
    queueID,
    remaining
)
    local queue = ns.db.queues[queueID]
    if not queue or not remaining then
        return
    end
    remaining = math.max(1, math.floor(remaining))
    if queue.count - queue.crafted == remaining then
        return
    end
    queue.count = queue.crafted + remaining
    ns.Fire("PTF_QUEUES_CHANGED")
end

function Queue.Remove(queueID)
    local queue = ns.db.queues[queueID]
    if not queue then
        return
    end
    UntrackRecipe(queue)
    ns.db.queues[queueID] = nil
    ns.Fire("PTF_QUEUES_CHANGED")
end

function Queue.RemoveAll()
    for queueID in pairs(ns.db.queues) do
        Queue.Remove(queueID)
    end
end

-- ============================================================
-- Listing
-- ============================================================

-- Queues sorted oldest first; optional filter function(queue).
function Queue.List(filter)
    local list = {}
    for _, queue in pairs(ns.db.queues) do
        if not filter or filter(queue) then
            list[#list + 1] = queue
        end
    end
    table.sort(list, function(a, b)
        if a.created == b.created then
            return a.id < b.id
        end
        return a.created < b.created
    end)
    return list
end

function Queue.ListOwn()
    return Queue.List(function(queue)
        return queue.creator == ns.playerKey
    end)
end

function Queue.ListOthers()
    return Queue.List(function(queue)
        return queue.creator ~= ns.playerKey
    end)
end

-- ============================================================
-- Needs and status
-- A creator's items are shared out to their queues oldest first,
-- so two queues never count the same leather twice.
-- ============================================================

-- Returns status[queueID] = {
--   state = "bags" | "ready" | "missing",
--   items = { { itemID, need, inBags, total, missing } }
-- }
function Queue.EvaluateCreator(creator)
    local queues = Queue.List(function(queue)
        return queue.creator == creator
    end)

    local bagPool = {}
    local totalPool = {}
    local isPlayer = creator == ns.playerKey

    local status = {}
    for _, queue in ipairs(queues) do
        local remainingCrafts = queue.count - queue.crafted
        local items = {}
        local allInBags = true
        local allHeld = true

        for _, reagent in ipairs(queue.reagents) do
            local itemID = reagent.itemID
            if bagPool[itemID] == nil then
                local bags, bank, mail, transit = ns.Inventory.GetCounts(creator, itemID)
                if isPlayer then
                    bags = ns.Inventory.GetLiveBagCount(itemID)
                end
                bagPool[itemID] = bags
                totalPool[itemID] = bags + bank + mail + transit
            end

            local need = reagent.perCraft * remainingCrafts
            local inBags = math.min(need, bagPool[itemID])
            local total = math.min(need, totalPool[itemID])
            bagPool[itemID] = bagPool[itemID] - inBags
            totalPool[itemID] = totalPool[itemID] - total

            if inBags < need then
                allInBags = false
            end
            if total < need then
                allHeld = false
            end
            items[#items + 1] = {
                itemID = itemID,
                need = need,
                inBags = inBags,
                total = total,
                missing = need - total,
            }
        end

        local state = "missing"
        if allInBags then
            state = "bags"
        elseif allHeld then
            state = "ready"
        end
        status[queue.id] = {
            state = state,
            items = items,
        }
    end
    return status
end

-- What the current character should send for another creator's
-- queue: list of { itemID, missing, inBags, inBank, send }.
function Queue.GetContribution(
    queue,
    creatorStatus
)
    local result = {}
    local entry = creatorStatus[queue.id]
    if not entry then
        return result
    end
    for _, item in ipairs(entry.items) do
        if item.missing > 0 then
            local inBags = ns.Inventory.GetLiveBagCount(item.itemID)
            local _, inBank, inMail = ns.Inventory.GetCounts(ns.playerKey, item.itemID)
            result[#result + 1] = {
                itemID = item.itemID,
                missing = item.missing,
                inBags = inBags,
                inBank = inBank,
                inMail = inMail,
                send = math.min(item.missing, inBags),
            }
        end
    end
    return result
end

-- What this character can send one crafter for all of that crafter's
-- queues together (item totals, first-seen order), so one Mail-it
-- sends full stacks instead of a part-stack per queue.
-- Returns { { itemID, missing, inBags, inBank, inMail, send } }, and
-- how many of the crafter's queues still need something.
function Queue.GetCreatorContribution(
    creator,
    creatorStatus
)
    local result = {}
    local byItem = {}
    local queuesNeeding = 0
    for _, queue in ipairs(Queue.List(function(q) return q.creator == creator end)) do
        local entry = creatorStatus[queue.id]
        local needsSomething = false
        for _, item in ipairs(entry and entry.items or {}) do
            if item.missing > 0 then
                needsSomething = true
                local total = byItem[item.itemID]
                if not total then
                    total = { itemID = item.itemID, missing = 0 }
                    byItem[item.itemID] = total
                    result[#result + 1] = total
                end
                total.missing = total.missing + item.missing
            end
        end
        if needsSomething then
            queuesNeeding = queuesNeeding + 1
        end
    end
    for _, total in ipairs(result) do
        local inBags = ns.Inventory.GetLiveBagCount(total.itemID)
        local _, inBank, inMail = ns.Inventory.GetCounts(ns.playerKey, total.itemID)
        total.inBags = inBags
        total.inBank = inBank
        total.inMail = inMail
        total.send = math.min(total.missing, inBags)
    end
    return result, queuesNeeding
end

-- Missing across all queues after every character's holdings,
-- as itemID -> count. Used by Buy Reagents.
function Queue.GetAccountShortfall()
    local missingByItem = {}
    local creators = {}
    for _, queue in pairs(ns.db.queues) do
        creators[queue.creator] = true
    end
    for creator in pairs(creators) do
        local status = Queue.EvaluateCreator(creator)
        for _, entry in pairs(status) do
            for _, item in ipairs(entry.items) do
                if item.missing > 0 then
                    missingByItem[item.itemID] = (missingByItem[item.itemID] or 0) + item.missing
                end
            end
        end
    end

    -- Other characters' items can be mailed, so they cover the gap.
    for itemID, missing in pairs(missingByItem) do
        local available = 0
        for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
            if not creators[characterKey] then
                available = available + ns.Inventory.GetTotal(characterKey, itemID)
            end
        end
        local left = missing - available
        if left > 0 then
            missingByItem[itemID] = left
        else
            missingByItem[itemID] = nil
        end
    end
    return missingByItem
end

-- ============================================================
-- Craft counting (spell ID equals recipe ID on build 71309)
-- ============================================================

-- Recipe data is surely loaded while a profession is open.
ns.On("TRADE_SKILL_SHOW", function()
    for _, queue in pairs(ns.db.queues) do
        Queue.EnsureArt(queue)
    end
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, castGUID, spellID)
    local recipeID = ns.SafeNumber(spellID)
    if not recipeID then
        return
    end
    local queue = Queue.FindOwn(recipeID)
    if not queue then
        return
    end
    queue.crafted = queue.crafted + 1
    if queue.crafted >= queue.count then
        ns.Print(string.format(L["%s queue finished."], queue.recipeName))
        Queue.Remove(queue.id)
    else
        ns.Fire("PTF_QUEUES_CHANGED")
    end
end, "player")
