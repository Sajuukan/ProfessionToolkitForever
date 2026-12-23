local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Vendor
-- Buy Reagents: buys only the reagents that no tracked character
-- has, and only when you click the button. Each purchase is
-- confirmed by recounting the bags (the count rose on the 2nd
-- bag update in the build 71309 probe).
--
-- Items a vendor lists in bundles (Mild Spices: 5 for 9c) are
-- bought in exact amounts too: BuyMerchantItem(index, 1) on a
-- bundle gives 1 item at the per-item price on Forever (tested
-- in game Dec 2026), though the vendor window only sells whole
-- bundles.
-- ============================================================

local buyButton

-- ============================================================
-- Merchant lookups
-- ============================================================

local function FindMerchantIndex(itemID)
    local count = GetMerchantNumItems() or 0
    for index = 1, count do
        if GetMerchantItemID(index) == itemID then
            return index
        end
    end
    return nil
end

-- Returns price (per bundle), bundleSize (items per bundle), purchasable.
local function ReadMerchantItem(index)
    local info = C_MerchantFrame.GetItemInfo(index)
    if type(info) ~= "table" then
        return nil
    end
    if info.hasExtendedCost then
        return nil
    end
    return ns.SafeNumber(info.price), info.stackCount or 1, info.isPurchasable ~= false
end

-- Returns a list of { itemID, amount, index, cost }.
local function BuildBuyPlan()
    local plan = {}
    for itemID, amount in pairs(ns.Queue.GetAccountShortfall()) do
        local index = FindMerchantIndex(itemID)
        if index then
            local price, bundleSize, purchasable = ReadMerchantItem(index)
            if price and purchasable then
                plan[#plan + 1] = {
                    itemID = itemID,
                    amount = amount,
                    index = index,
                    -- Per-item price, rounded up as the vendor does.
                    cost = math.ceil(amount * price / bundleSize),
                }
            end
        end
    end
    table.sort(plan, function(a, b)
        return a.itemID < b.itemID
    end)
    return plan
end

-- ============================================================
-- Buy steps
-- ============================================================

local function BuyStep(
    itemID,
    amount
)
    local remaining = amount
    return function()
        if remaining <= 0 then
            return "done"
        end
        local index = FindMerchantIndex(itemID)
        if not index then
            return false, string.format(L["stopped (this vendor no longer sells %s)."], ns.UI.ItemName(itemID))
        end
        local price, bundleSize = ReadMerchantItem(index)
        if not price then
            return false, L["stopped (could not read the price)."]
        end

        -- Exact amounts, bundle or not (see the note at the top).
        local maxStack = GetMerchantItemMaxStack(index) or remaining
        if maxStack < 1 then
            maxStack = 1
        end
        local quantity = math.min(remaining, maxStack)
        local bought = quantity
        local cost = math.ceil(quantity * price / bundleSize)
        if GetMoney() < cost then
            return false, L["stopped (not enough gold)."]
        end

        local before = ns.Inventory.GetLiveBagCount(itemID)
        BuyMerchantItem(index, quantity)
        remaining = remaining - bought
        return function()
            return ns.Inventory.GetLiveBagCount(itemID) >= before + bought
        end
    end
end

local function StartBuy()
    local plan = BuildBuyPlan()
    if #plan == 0 then
        ns.Print(L["nothing to buy here."])
        return
    end
    local steps = {}
    for _, entry in ipairs(plan) do
        steps[#steps + 1] = BuyStep(entry.itemID, entry.amount)
    end
    ns.Mover.Start(L["Buy Reagents"], steps, {
        isValid = function()
            return MerchantFrame ~= nil and MerchantFrame:IsShown()
        end,
        doneMessage = L["done."],
    })
end

-- ============================================================
-- Button
-- ============================================================

local function RefreshButton()
    if not buyButton or not buyButton:IsShown() then
        return
    end
    local plan = BuildBuyPlan()
    buyButton.plan = plan
    local total = 0
    for _, entry in ipairs(plan) do
        total = total + entry.amount
    end
    buyButton:SetText(total > 0 and string.format(L["Buy Reagents (%d)"], total) or L["Buy Reagents"])
    if #plan > 0 and not ns.Mover.IsBusy() then
        buyButton:Enable()
    else
        buyButton:Disable()
    end
end

local function BuildButton()
    if buyButton or not MerchantFrame then
        return
    end
    buyButton = ns.UI.CreateStyledButton(MerchantFrame, L["Buy Reagents"], 130, 24, StartBuy)
    buyButton:SetPoint("TOPRIGHT", MerchantFrame, "BOTTOMRIGHT", 0, -2)
    -- The tooltip also shows while the button is greyed out, and says why.
    buyButton:SetMotionScriptsWhileDisabled(true)
    buyButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Profession Toolkit: Buy Reagents"])
        local busy = ns.Mover.CurrentName()
        if busy then
            GameTooltip:AddLine(string.format(L["Busy: %s is running."], busy), 1, 0.6, 0.2, true)
        end
        local plan = self.plan or {}
        local buyingHere = {}
        local total = 0
        for _, entry in ipairs(plan) do
            GameTooltip:AddDoubleLine(ns.UI.ItemName(entry.itemID) .. " x" .. entry.amount, ns.UI.FormatMoney(entry.cost), 1, 1, 1, 1, 1, 1)
            total = total + entry.cost
            buyingHere[entry.itemID] = true
        end
        if total > 0 then
            GameTooltip:AddDoubleLine(L["Total"], ns.UI.FormatMoney(total), 1, 0.82, 0, 1, 1, 1)
            -- What this vendor can't cover.
            ns.Shopping.AddWhereLines(GameTooltip, L["Elsewhere"], nil, buyingHere)
        else
            -- Reason first, then where each missing item is.
            local stillNeeded = 0
            for _ in pairs(ns.Queue.GetAccountShortfall()) do
                stillNeeded = stillNeeded + 1
            end
            if stillNeeded == 0 then
                GameTooltip:AddLine(L["Your characters already have everything your queues need."], 0.3, 1, 0.3, true)
            else
                GameTooltip:AddLine(L["This vendor sells nothing your queues still need."], 1, 1, 1, true)
                ns.Shopping.AddWhereLines(GameTooltip, L["Where to get it"])
            end
        end
        GameTooltip:Show()
    end)
    buyButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- ============================================================
-- Events
-- ============================================================

-- Remember which items vendors sell, for the "where to get it" hints.
local function RecordVendorItems()
    for index = 1, (GetMerchantNumItems() or 0) do
        local itemID = GetMerchantItemID(index)
        if itemID and ReadMerchantItem(index) then
            ns.db.vendorItems[itemID] = true
        end
    end
end

-- Shows Buy Reagents while a vendor is open and there are queues. Also
-- runs when a queue is made or changed at the vendor.
local merchantOpen = false

local function UpdateVisibility()
    if not buyButton or not merchantOpen then
        return
    end
    if next(ns.db.queues) then
        buyButton:Show()
        RefreshButton()
    else
        buyButton:Hide()
    end
end

ns.On("MERCHANT_SHOW", function()
    merchantOpen = true
    RecordVendorItems()
    BuildButton()
    UpdateVisibility()
end)

ns.On("MERCHANT_CLOSED", function()
    merchantOpen = false
    ns.Mover.Stop()
end)

ns.On("MERCHANT_UPDATE", RefreshButton)
ns.OnMessage("PTF_INVENTORY_CHANGED", RefreshButton)
ns.OnMessage("PTF_QUEUES_CHANGED", UpdateVisibility)
ns.OnMessage("PTF_MOVER_CHANGED", RefreshButton)
