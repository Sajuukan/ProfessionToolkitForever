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

-- Your own queue for a recipe (not a linked sub-craft queue).
function Queue.FindOwn(recipeID)
    for _, queue in pairs(ns.db.queues) do
        if queue.creator == ns.playerKey and queue.recipeID == recipeID and not queue.parentID then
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
    -- Sub-craft queues are made from the saved recipe list, which has no
    -- profession ID; Craft-it uses it to tell whether the right
    -- profession is open.
    if not queue.professionID and C_TradeSkillUI.GetTradeSkillLineForRecipe then
        local ok, lineID, name, professionID = pcall(C_TradeSkillUI.GetTradeSkillLineForRecipe, queue.recipeID)
        if ok and ns.SafeNumber(professionID) then
            queue.professionID = professionID
            queue.skillLineID = queue.skillLineID or lineID
            queue.professionName = queue.professionName or name
        end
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
    -- A sub-craft removed by hand stays removed for that recipe.
    local parent = queue.parentID and ns.db.queues[queue.parentID]
    if parent and queue.subItemID then
        parent.skipSub = parent.skipSub or {}
        parent.skipSub[queue.subItemID] = true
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
--   items = { { itemID, need, inBags, total, missing, covered, toGet } }
-- }
-- missing: what the crafter doesn't hold. covered: the part of that
-- their own sub-craft queue is making. toGet: the rest, which other
-- characters mail or a vendor sells.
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
            local missing = need - total
            local covered = 0
            if missing > 0 then
                for _, sub in pairs(ns.db.queues) do
                    if sub.parentID == queue.id and sub.subItemID == itemID then
                        covered = math.min(missing, math.max(0, sub.count - sub.crafted) * math.max(1, sub.outputQty or 1))
                    end
                end
            end
            items[#items + 1] = {
                itemID = itemID,
                need = need,
                inBags = inBags,
                total = total,
                missing = missing,
                covered = covered,
                toGet = missing - covered,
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
        if item.toGet > 0 then
            local inBags = ns.Inventory.GetLiveBagCount(item.itemID)
            local _, inBank, inMail = ns.Inventory.GetCounts(ns.playerKey, item.itemID)
            result[#result + 1] = {
                itemID = item.itemID,
                missing = item.toGet,
                inBags = inBags,
                inBank = inBank,
                inMail = inMail,
                send = math.min(item.toGet, inBags),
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
            if item.toGet > 0 then
                needsSomething = true
                local total = byItem[item.itemID]
                if not total then
                    total = { itemID = item.itemID, missing = 0 }
                    byItem[item.itemID] = total
                    result[#result + 1] = total
                end
                total.missing = total.missing + item.toGet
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
                if item.toGet > 0 then
                    missingByItem[item.itemID] = (missingByItem[item.itemID] or 0) + item.toGet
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
-- Sub-crafts
-- When a queue needs something one of your characters can craft
-- (Bolts of Woolen Cloth for Woolen Bags) and no character holds
-- enough, a linked queue for the shortfall is added on whoever can
-- craft it. It follows the shortfall: it shrinks as the items turn
-- up and goes away when nothing is left to craft or its parent
-- queue goes. Gather, Buy Reagents and Craft-it then cover its
-- materials like any other queue. Sub-crafts can have their own
-- sub-crafts, up to MAX_SUB_DEPTH levels.
-- ============================================================

local MAX_SUB_DEPTH = 3
local syncing = false

local function FindSub(
    parentID,
    itemID
)
    for _, queue in pairs(ns.db.queues) do
        if queue.parentID == parentID and queue.subItemID == itemID then
            return queue
        end
    end
    return nil
end

-- How many of an item your other characters hold (not the crafter):
-- those are mailed, not crafted.
local function HeldByOthers(
    itemID,
    creator
)
    local total = 0
    for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
        if characterKey ~= creator then
            total = total + ns.Inventory.GetTotal(characterKey, itemID)
        end
    end
    return total
end

-- How many of an item the crafter could make from their own bags,
-- bank and mail, following their own sub-recipes down (copper ore
-- to copper bars to bronze bars). Not counting what they already
-- hold of the item itself.
-- What the crafter holds: live bags for the character you're on
-- (as EvaluateCreator counts them), saved counts for the rest.
local function OwnHeld(
    creator,
    itemID
)
    local bags, bank, mail, transit = ns.Inventory.GetCounts(creator, itemID)
    if creator == ns.playerKey then
        bags = ns.Inventory.GetLiveBagCount(itemID)
    end
    return bags + bank + mail + transit
end

local function OwnMakeable(
    creator,
    itemID,
    depth,
    seen
)
    if depth > MAX_SUB_DEPTH or seen[itemID] then
        return 0
    end
    local crafter, craft = ns.Craftables.Find(itemID, creator)
    if crafter ~= creator or not craft or not craft.reagents or #craft.reagents == 0 then
        return 0
    end
    seen[itemID] = true
    local crafts
    for _, reagent in ipairs(craft.reagents) do
        local supply = OwnHeld(creator, reagent.itemID)
            + OwnMakeable(creator, reagent.itemID, depth + 1, seen)
        local possible = math.floor(supply / math.max(1, reagent.perCraft or 1))
        if not crafts or possible < crafts then
            crafts = possible
        end
    end
    seen[itemID] = nil
    return (crafts or 0) * math.max(1, craft.outputQty or 1)
end

local function NewSubQueue(
    parent,
    itemID,
    crafter,
    craft,
    crafts
)
    local reagents = {}
    for index, reagent in ipairs(craft.reagents or {}) do
        reagents[index] = { itemID = reagent.itemID, perCraft = reagent.perCraft }
    end
    local queue = {
        id = ns.db.nextQueueID,
        creator = crafter,
        recipeID = craft.recipeID,
        recipeName = craft.recipeName,
        outputItemID = itemID,
        outputQty = math.max(1, craft.outputQty or 1),
        professionName = craft.professionName,
        count = crafts,
        crafted = 0,
        reagents = reagents,
        -- Same time as its parent, so it lists right after it.
        created = parent.created,
        parentID = parent.id,
        parentName = parent.recipeName,
        subItemID = itemID,
        depth = (parent.depth or 0) + 1,
    }
    ns.db.queues[queue.id] = queue
    ns.db.nextQueueID = queue.id + 1
    return queue
end

-- Brings the linked sub-craft queues in line with what is still
-- short. Returns true when anything changed.
function Queue.SyncSubCrafts()
    if syncing or not ns.db or not ns.db.queues or not ns.Craftables then
        return false
    end
    syncing = true
    local changed = false
    local wanted = {}

    for _ = 1, MAX_SUB_DEPTH do
        local passChanged = false
        local statusByCreator = {}
        for _, queue in ipairs(Queue.List()) do
            if (queue.depth or 0) < MAX_SUB_DEPTH then
                local status = statusByCreator[queue.creator]
                if not status then
                    status = Queue.EvaluateCreator(queue.creator)
                    statusByCreator[queue.creator] = status
                end
                local entry = status[queue.id]
                for _, item in ipairs(entry and entry.items or {}) do
                    local itemID = item.itemID
                    local skipped = queue.skipSub and queue.skipSub[itemID]
                    local sub = FindSub(queue.id, itemID)
                    -- The crafter's own stock comes first: whatever they can
                    -- make themselves is crafted, not mailed from an alt.
                    -- Only the rest waits on other characters' stock.
                    local short = 0
                    local crafter, craft
                    if item.missing > 0 and not skipped then
                        crafter, craft = ns.Craftables.Find(itemID, queue.creator)
                        local fromOwn = 0
                        if crafter == queue.creator then
                            local makeable = OwnMakeable(queue.creator, itemID, (queue.depth or 0) + 1, {})
                            fromOwn = math.min(item.missing, makeable)
                        end
                        local rest = item.missing - fromOwn
                        short = fromOwn + math.max(0, rest - HeldByOthers(itemID, queue.creator))
                    end
                    -- Never a recipe that needs its own output.
                    if craft and craft.recipeID == queue.recipeID then
                        crafter, craft = nil, nil
                    end
                    if short > 0 and crafter and craft then
                        local crafts = math.ceil(short / math.max(1, craft.outputQty or 1))
                        if not sub then
                            sub = NewSubQueue(queue, itemID, crafter, craft, crafts)
                            passChanged = true
                        elseif sub.count - sub.crafted ~= crafts then
                            sub.count = sub.crafted + crafts
                            passChanged = true
                        end
                        wanted[sub.id] = true
                    end
                end
            end
        end
        changed = changed or passChanged
        if not passChanged then
            break
        end
    end

    -- Sub-crafts with nothing left to make, or whose parent is gone.
    for queueID, queue in pairs(ns.db.queues) do
        if queue.parentID and (not wanted[queueID] or not ns.db.queues[queue.parentID]) then
            ns.db.queues[queueID] = nil
            changed = true
        end
    end
    syncing = false
    return changed
end

-- Sub-craft queues of a queue, for the cards.
function Queue.ListSubs(parentID)
    return Queue.List(function(queue)
        return queue.parentID == parentID
    end)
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
    -- A sub-craft queue for this recipe counts first: its crafts feed
    -- the queue above it, and it follows the shortfall from there.
    local queue
    for _, candidate in pairs(ns.db.queues) do
        if candidate.creator == ns.playerKey and candidate.recipeID == recipeID and candidate.parentID then
            queue = candidate
            break
        end
    end
    if queue then
        queue.crafted = queue.crafted + 1
        ns.Fire("PTF_QUEUES_CHANGED")
        return
    end
    queue = Queue.FindOwn(recipeID)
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
