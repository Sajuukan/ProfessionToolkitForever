local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Bank
-- Gather: pulls from the bank exactly what this character still
-- needs in its bags, for its own queues and for what it is due
-- to mail to other characters' queues.
-- ============================================================

local gatherButton

-- ============================================================
-- What to pull
-- ============================================================

-- Returns a sorted list of { itemID, amount }.
local function BuildGatherPlan()
    local wantInBags = {}

    -- Own queues: everything they need should end up in the bags.
    local ownStatus = ns.Queue.EvaluateCreator(ns.playerKey)
    for _, entry in pairs(ownStatus) do
        for _, item in ipairs(entry.items) do
            wantInBags[item.itemID] = (wantInBags[item.itemID] or 0) + item.need
        end
    end

    -- Other characters' queues: what they are still missing.
    local creators = {}
    for _, queue in ipairs(ns.Queue.ListOthers()) do
        creators[queue.creator] = true
    end
    for creator in pairs(creators) do
        local status = ns.Queue.EvaluateCreator(creator)
        for _, entry in pairs(status) do
            for _, item in ipairs(entry.items) do
                if item.missing > 0 then
                    wantInBags[item.itemID] = (wantInBags[item.itemID] or 0) + item.missing
                end
            end
        end
    end

    local plan = {}
    for itemID, want in pairs(wantInBags) do
        local inBags = ns.Inventory.GetLiveBagCount(itemID)
        local _, inBank = ns.Inventory.GetCounts(ns.playerKey, itemID)
        local amount = math.min(want - inBags, inBank)
        if amount > 0 then
            plan[#plan + 1] = {
                itemID = itemID,
                amount = amount,
            }
        end
    end
    table.sort(plan, function(a, b)
        return a.itemID < b.itemID
    end)
    return plan
end

-- ============================================================
-- Gather steps
-- ============================================================

local function GatherStep(
    itemID,
    amount
)
    local remaining = amount
    return function()
        if remaining <= 0 then
            return "done"
        end
        local stack = ns.Mover.FindStacks(ns.Inventory.GetBankIDs(), itemID)[1]
        if not stack then
            ns.Print(string.format(L["the bank had only %d of %d %s."], amount - remaining, amount, ns.UI.ItemName(itemID)))
            return "done"
        end
        local take = math.min(remaining, stack.count)
        local check, reason = ns.Mover.MoveToBags(stack, take, itemID, ns.Inventory.GetBagIDs())
        if not check then
            return false, reason
        end
        remaining = remaining - take
        return check
    end
end

local function StartGather()
    local plan = BuildGatherPlan()
    if #plan == 0 then
        ns.Print(L["nothing to gather from this bank."])
        return
    end
    local steps = {}
    for _, entry in ipairs(plan) do
        steps[#steps + 1] = GatherStep(entry.itemID, entry.amount)
    end
    ns.Mover.Start(L["Gather"], steps, {
        isValid = function()
            return ns.Inventory.bankOpen == true
        end,
        doneMessage = L["done."],
    })
end

-- ============================================================
-- Button
-- ============================================================

local function RefreshButton()
    if not gatherButton or not gatherButton:IsShown() then
        return
    end
    local plan = BuildGatherPlan()
    local total = 0
    for _, entry in ipairs(plan) do
        total = total + entry.amount
    end
    gatherButton:SetText(total > 0 and string.format(L["Gather (%d)"], total) or L["Gather"])
    if total > 0 and not ns.Mover.IsBusy() then
        gatherButton:Enable()
    else
        gatherButton:Disable()
    end
    gatherButton.plan = plan
end

local function BuildButton()
    if gatherButton or not BankFrame then
        return
    end
    gatherButton = ns.UI.CreateStyledButton(BankFrame, L["Gather"], 110, 24, StartGather)
    gatherButton:SetPoint("TOPRIGHT", BankFrame, "BOTTOMRIGHT", 0, -2)
    -- The tooltip also shows while the button is greyed out, and says why.
    gatherButton:SetMotionScriptsWhileDisabled(true)
    gatherButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Profession Toolkit: Gather"])
        local plan = self.plan or {}
        local busy = ns.Mover.CurrentName()
        if busy then
            GameTooltip:AddLine(string.format(L["Busy: %s is running."], busy), 1, 0.6, 0.2, true)
        end
        for _, entry in ipairs(plan) do
            GameTooltip:AddDoubleLine(ns.UI.ItemName(entry.itemID), entry.amount, 1, 1, 1, 1, 1, 1)
        end
        if #plan > 0 then
            -- What this bank can't cover.
            ns.Shopping.AddWhereLines(GameTooltip, L["Elsewhere"], "bank")
        elseif ns.Shopping.AddWhereLines(nil, nil, "bank") > 0 then
            -- Reason first, then where each missing item is.
            GameTooltip:AddLine(L["Nothing in this bank for your queues."], 1, 1, 1, true)
            ns.Shopping.AddWhereLines(GameTooltip, L["Where to get it"], "bank")
        elseif next(ns.Queue.List(function(queue) return queue.creator == ns.playerKey end)) then
            GameTooltip:AddLine(L["You already have everything in your bags - ready to craft."], 0.3, 1, 0.3, true)
        else
            GameTooltip:AddLine(L["Nothing to take from the bank for your queues."], 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    gatherButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- ============================================================
-- Events
-- ============================================================

-- Shows Gather while the bank is open and there are queues. Also runs
-- when a queue is made or changed at the bank, so the button turns on
-- without closing and reopening the bank.
local function UpdateVisibility()
    if not gatherButton or not ns.Inventory.bankOpen then
        return
    end
    if next(ns.db.queues) then
        ns.Inventory.ScanBank()
        gatherButton:Show()
        RefreshButton()
    else
        gatherButton:Hide()
    end
end

ns.OnMessage("PTF_BANK_OPENED", function()
    BuildButton()
    UpdateVisibility()
end)

ns.OnMessage("PTF_BANK_CLOSED", function()
    ns.Mover.Stop()
end)

ns.OnMessage("PTF_INVENTORY_CHANGED", RefreshButton)
ns.OnMessage("PTF_QUEUES_CHANGED", UpdateVisibility)
ns.OnMessage("PTF_MOVER_CHANGED", RefreshButton)
