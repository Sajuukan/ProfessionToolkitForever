local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Tooltip
-- On items any queue needs: which queues need how many, and how
-- many each character has in bags, bank, mail or mailed.
-- ============================================================

local MAX_CHARACTER_LINES = 8

-- ============================================================
-- Building the lines
-- ============================================================

local function CollectNeeds(itemID)
    local needs = {}
    for _, queue in ipairs(ns.Queue.List()) do
        for _, reagent in ipairs(queue.reagents) do
            if reagent.itemID == itemID then
                needs[#needs + 1] = {
                    amount = reagent.perCraft * (queue.count - queue.crafted),
                    recipeName = queue.recipeName,
                    creator = queue.creator,
                }
            end
        end
    end
    return needs
end

local function DescribeHoldings(
    characterKey,
    itemID
)
    local bags, bank, mail, transit = ns.Inventory.GetCounts(characterKey, itemID)
    if characterKey == ns.playerKey then
        bags = ns.Inventory.GetLiveBagCount(itemID)
    end
    local total = bags + bank + mail + transit
    if total == 0 then
        return nil, 0
    end
    local parts = {}
    if bags > 0 then
        parts[#parts + 1] = string.format(L["%d bags"], bags)
    end
    if bank > 0 then
        parts[#parts + 1] = string.format(L["%d bank"], bank)
    end
    if mail > 0 then
        parts[#parts + 1] = string.format(L["%d mail"], mail)
    end
    if transit > 0 then
        parts[#parts + 1] = string.format(L["%d mailed"], transit)
    end
    return table.concat(parts, ", "), total
end

-- Shared with the queue window's reagent amounts.
ns.Tooltip = ns.Tooltip or {}
ns.Tooltip.DescribeHoldings = DescribeHoldings

local function OnItemTooltip(
    tooltip,
    data
)
    if not ns.db or not ns.db.settings.showTooltip or not tooltip.AddLine then
        return
    end
    local itemID = type(data) == "table" and ns.SafeNumber(data.id)
    if not itemID then
        return
    end
    local needs = CollectNeeds(itemID)
    if #needs == 0 then
        return
    end

    tooltip:AddLine(" ")
    tooltip:AddLine("Profession Toolkit", 0.2, 0.8, 1)
    for _, need in ipairs(needs) do
        tooltip:AddDoubleLine(need.recipeName .. " (" .. need.creator .. ")", string.format(L["needs %d"], need.amount), 1, 1, 1, 1, 0.82, 0)
    end

    -- Syndicator already shows who has what; add only items mailed by this addon.
    if ns.Companions.HasSyndicator() then
        for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
            local _, _, _, transit = ns.Inventory.GetCounts(characterKey, itemID)
            if transit > 0 then
                tooltip:AddDoubleLine(characterKey, string.format(L["%d mailed"], transit), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
            end
        end
        return
    end

    local holders = {}
    for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
        local text, total = DescribeHoldings(characterKey, itemID)
        if text then
            holders[#holders + 1] = {
                name = characterKey,
                text = text,
                total = total,
            }
        end
    end
    table.sort(holders, function(a, b)
        return a.total > b.total
    end)
    for index = 1, math.min(#holders, MAX_CHARACTER_LINES) do
        local holder = holders[index]
        tooltip:AddDoubleLine(holder.name, holder.text, 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    if #holders == 0 then
        tooltip:AddLine(L["None of your characters have any."], 0.8, 0.8, 0.8)
    end
end

-- ============================================================
-- Hook
-- ============================================================

ns.On("PLAYER_LOGIN", function()
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and itemType then
        TooltipDataProcessor.AddTooltipPostCall(itemType, OnItemTooltip)
    end
end)
