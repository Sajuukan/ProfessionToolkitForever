local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Mover
-- Runs one item move at a time for Gather, Buy Reagents and
-- Mail-it. A step returns:
--   "done"           move on to the next step
--   "again"          run the same step again right away
--   check function   run the same step again once a bag update
--                    makes the check true
--   false, reason    stop
-- Probes on build 71309 showed a move settles within 2-3 bag
-- updates.
-- ============================================================

ns.Mover = {}

local Mover = ns.Mover
local MAX_WAIT_UPDATES = 6

local job

-- ============================================================
-- Running a job
-- ============================================================

local function Finish(
    success,
    message
)
    local finished = job
    job = nil
    if not finished then
        return
    end
    ClearCursor()
    if message then
        ns.Print(finished.name .. ": " .. message)
    end
    if finished.onFinish then
        finished.onFinish(success)
    end
    ns.Fire("PTF_MOVER_CHANGED")
end

local function RunSteps()
    while job do
        if job.isValid and not job.isValid() then
            Finish(false, L["stopped (window closed)."])
            return
        end

        local step = job.steps[job.index]
        if not step then
            Finish(true, job.doneMessage)
            return
        end

        local ok, result, reason = pcall(step)
        if not ok then
            Finish(false, string.format(L["error: %s"], tostring(result)))
            return
        end
        if result == false then
            Finish(false, reason or "stopped.")
            return
        end
        if type(result) == "function" then
            job.check = result
            job.waited = 0
            return
        end
        -- "again" runs the same step right away; "done" moves on.
        if result ~= "again" then
            job.index = job.index + 1
        end
    end
end

-- Name of the running job ("Gather", "Buy Reagents", "Mail-it"), or nil.
function Mover.CurrentName()
    return job and job.name or nil
end

function Mover.IsBusy()
    return job ~= nil
end

-- options: isValid(), onFinish(success), doneMessage
function Mover.Start(
    name,
    steps,
    options
)
    if job then
        ns.Print(string.format(L["%s is still running."], job.name))
        return false
    end
    if InCombatLockdown() then
        ns.Print(L["not available in combat."])
        return false
    end
    options = options or {}
    job = {
        name = name,
        steps = steps,
        index = 1,
        isValid = options.isValid,
        onFinish = options.onFinish,
        doneMessage = options.doneMessage,
    }
    ns.Fire("PTF_MOVER_CHANGED")
    RunSteps()
    return true
end

function Mover.Stop(message)
    if job then
        Finish(false, message or "stopped.")
    end
end

ns.On("BAG_UPDATE_DELAYED", function()
    if not job or not job.check then
        return
    end
    job.waited = job.waited + 1
    local ok, settled = pcall(job.check)
    if ok and settled then
        job.check = nil
        RunSteps()
    elseif not ok or job.waited >= MAX_WAIT_UPDATES then
        Finish(false, L["stopped (an item did not arrive in time)."])
    end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    Mover.Stop(L["stopped (entered combat)."])
end)

-- ============================================================
-- Slot helpers
-- ============================================================

function Mover.FindEmptySlot(bagIDs)
    for _, bag in ipairs(bagIDs) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            if not C_Container.GetContainerItemInfo(bag, slot) then
                return bag, slot
            end
        end
    end
    return nil
end

-- Unlocked stacks of an item, largest first.
function Mover.FindStacks(
    bagIDs,
    itemID
)
    local stacks = {}
    for _, bag in ipairs(bagIDs) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked then
                stacks[#stacks + 1] = {
                    bag = bag,
                    slot = slot,
                    count = info.stackCount or 1,
                }
            end
        end
    end
    table.sort(stacks, function(a, b)
        return a.count > b.count
    end)
    return stacks
end

-- Check function: true once a slot holds the item, unlocked.
function Mover.SlotSettled(
    bag,
    slot,
    itemID
)
    return function()
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info ~= nil and info.itemID == itemID and not info.isLocked
    end
end

-- Moves `count` of the stack at (bag, slot) into an empty slot of
-- destinationBags. Returns the check function, or false, reason.
function Mover.MoveToEmptySlot(
    stack,
    count,
    itemID,
    destinationBags
)
    local toBag, toSlot = Mover.FindEmptySlot(destinationBags)
    if not toBag then
        return false, L["stopped (no free bag slot)."]
    end

    ClearCursor()
    if count >= stack.count then
        C_Container.PickupContainerItem(stack.bag, stack.slot)
    else
        C_Container.SplitContainerItem(stack.bag, stack.slot, count)
    end
    if not GetCursorInfo() then
        return false, L["stopped (could not pick up the item)."]
    end
    C_Container.PickupContainerItem(toBag, toSlot)
    if GetCursorInfo() then
        ClearCursor()
        return false, L["stopped (could not place the item)."]
    end
    return Mover.SlotSettled(toBag, toSlot, itemID)
end

-- ============================================================
-- Stacking
-- ============================================================

-- Stack size of an item, or nil if it cannot be read. On Forever
-- C_Item.GetItemMaxStackSize takes an item location, not an ID,
-- so the ID-based lookups come first and a bag slot is the last try.
local maxStackCache = {}

function Mover.GetMaxStack(
    itemID,
    bag,
    slot
)
    if maxStackCache[itemID] then
        return maxStackCache[itemID]
    end
    local size
    if C_Item.GetItemMaxStackSizeByID then
        local ok, value = pcall(C_Item.GetItemMaxStackSizeByID, itemID)
        size = ok and ns.SafeNumber(value) or nil
    end
    if not size and C_Item.GetItemInfo then
        size = ns.SafeNumber((select(8, C_Item.GetItemInfo(itemID))))
    end
    if not size and bag and ItemLocation and C_Item.GetItemMaxStackSize then
        local ok, value = pcall(function()
            return C_Item.GetItemMaxStackSize(ItemLocation:CreateFromBagAndSlot(bag, slot))
        end)
        size = ok and ns.SafeNumber(value) or nil
    end
    if size and size > 0 then
        maxStackCache[itemID] = size
        return size
    end
    return nil
end

-- Check function: true once a slot holds `expected` of the item, unlocked.
function Mover.SlotHas(
    bag,
    slot,
    itemID,
    expected
)
    return function()
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info ~= nil and info.itemID == itemID and not info.isLocked and (info.stackCount or 1) == expected
    end
end

-- Moves `count` from `source` onto the `target` stack of the same item.
function Mover.MergeInto(
    source,
    count,
    target,
    itemID
)
    ClearCursor()
    if count >= source.count then
        C_Container.PickupContainerItem(source.bag, source.slot)
    else
        C_Container.SplitContainerItem(source.bag, source.slot, count)
    end
    if not GetCursorInfo() then
        return false, L["stopped (could not pick up the item)."]
    end
    C_Container.PickupContainerItem(target.bag, target.slot)
    if GetCursorInfo() then
        ClearCursor()
        return false, L["stopped (could not stack the item)."]
    end
    return Mover.SlotHas(target.bag, target.slot, itemID, target.count + count)
end

-- Moves `count` from `source` into the bags: onto an existing stack
-- of the item when it fits, otherwise into an empty slot.
function Mover.MoveToBags(
    source,
    count,
    itemID,
    bagIDs
)
    local maxStack = Mover.GetMaxStack(itemID, source.bag, source.slot)
    if not maxStack then
        return Mover.MoveToEmptySlot(source, count, itemID, bagIDs)
    end
    for _, stack in ipairs(Mover.FindStacks(bagIDs, itemID)) do
        local isSource = stack.bag == source.bag and stack.slot == source.slot
        if not isSource and stack.count + count <= maxStack then
            return Mover.MergeInto(source, count, stack, itemID)
        end
    end
    return Mover.MoveToEmptySlot(source, count, itemID, bagIDs)
end
