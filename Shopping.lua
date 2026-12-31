local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Shopping list ("Where to get it")
-- For one crafter's queues (yours or, on an alt, another
-- character's): everything not in the crafter's bags yet,
-- grouped by where to get it, in this order:
--   your bank, your mail, mailed to you, other characters (most
--   first), a vendor, crafting it (one level), not on any character.
-- Sources are used up oldest queue first, so two queues are never
-- sent to the same bank leather.
-- ============================================================

ns.Shopping = {}

local Shopping = ns.Shopping

-- ============================================================
-- Helpers
-- ============================================================

-- Characters (not the crafter) holding an item, most first.
local function OtherHolders(
    itemID,
    creator
)
    local others = {}
    for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
        if characterKey ~= creator then
            local total = ns.Inventory.GetTotal(characterKey, itemID)
            if total > 0 then
                others[#others + 1] = { name = characterKey, total = total }
            end
        end
    end
    table.sort(others, function(a, b)
        if a.total == b.total then
            return a.name < b.name
        end
        return a.total > b.total
    end)
    return others
end

-- Ordered groups: list of { key, title, kind, items = { itemID -> amount }, order = { itemID } }.
local function NewGroups()
    local groups = {
        list = {},
        byKey = {},
    }
    function groups:Add(
        key,
        title,
        kind,
        itemID,
        amount
    )
        local group = self.byKey[key]
        if not group then
            group = {
                key = key,
                title = title,
                kind = kind,
                index = #self.list + 1,
                amounts = {},
                order = {},
            }
            self.byKey[key] = group
            self.list[#self.list + 1] = group
        end
        if not group.amounts[itemID] then
            group.order[#group.order + 1] = itemID
            group.amounts[itemID] = 0
        end
        group.amounts[itemID] = group.amounts[itemID] + amount
    end
    return groups
end

local KIND_ORDER = {
    bank = 1,
    mail = 2,
    mailed = 3,
    character = 4,
    vendor = 5,
    craft = 6,
    missing = 7,
}

-- Where a craft's own materials are: one line of text.
local function DescribeCraftMaterials(
    craft,
    crafts
)
    local parts = {}
    for _, reagent in ipairs(craft.reagents) do
        local need = reagent.perCraft * crafts
        local steps = {}
        local short = need
        for _, holder in ipairs(OtherHolders(reagent.itemID, nil)) do
            if short <= 0 then
                break
            end
            local take = math.min(short, holder.total)
            steps[#steps + 1] = string.format(L["%d on %s"], take, holder.name)
            short = short - take
        end
        if short > 0 then
            if ns.db.vendorItems[reagent.itemID] then
                steps[#steps + 1] = string.format(L["buy %d"], short)
            else
                steps[#steps + 1] = string.format(L["%d not on any character"], short)
            end
        end
        parts[#parts + 1] = need .. " " .. ns.UI.ItemName(reagent.itemID) .. ": " .. table.concat(steps, ", ")
    end
    return table.concat(parts, " · ")
end

-- ============================================================
-- Building the list
-- ============================================================

-- Builds "Where to get it" for one crafter or several (a list of
-- character keys). With several, everything is merged into one list
-- and each item is counted once: a crafter's bags go to their own
-- queues, and another character's stock is shared out between
-- crafters, never promised twice.
-- Returns { { title, kind, lines = { text, ... }, items }, ... } in
-- order, plus result.totals = { { itemID, need, inBags }, ... }.
function Shopping.Build(creators)
    if type(creators) ~= "table" then
        creators = { creators }
    end
    local isCrafter = {}
    for _, creator in ipairs(creators) do
        isCrafter[creator] = true
    end

    -- What each character still has free, per item (bags, bank, mail and
    -- mail on its way), after its own queues' bags are counted.
    local free = {}
    local function Free(characterKey, itemID)
        free[characterKey] = free[characterKey] or {}
        local left = free[characterKey][itemID]
        if left == nil then
            left = ns.Inventory.GetTotal(characterKey, itemID)
            free[characterKey][itemID] = left
        end
        return left
    end
    local function Use(characterKey, itemID, amount)
        local left = Free(characterKey, itemID) - amount
        free[characterKey][itemID] = left
    end

    -- Each crafter's own bank, mail and mail on its way, per item.
    local own = {}
    local function OwnPool(creator, itemID)
        own[creator] = own[creator] or {}
        local pool = own[creator][itemID]
        if not pool then
            local _, bank, mail, transit = ns.Inventory.GetCounts(creator, itemID)
            pool = { bank = bank, mail = mail, transit = transit }
            own[creator][itemID] = pool
        end
        return pool
    end

    local totals = {}
    local totalsByItem = {}
    local work = {}   -- { creator, itemID, short } in order
    for _, creator in ipairs(creators) do
        local status = ns.Queue.EvaluateCreator(creator)
        local queues = ns.Queue.List(function(queue)
            return queue.creator == creator
        end)
        for _, queue in ipairs(queues) do
            local entry = status[queue.id]
            for _, item in ipairs(entry and entry.items or {}) do
                local itemID = item.itemID
                local total = totalsByItem[itemID]
                if not total then
                    total = { itemID = itemID, need = 0, inBags = 0 }
                    totalsByItem[itemID] = total
                    totals[#totals + 1] = total
                end
                total.need = total.need + item.need
                total.inBags = total.inBags + item.inBags
                -- The crafter's bags are spoken for by their own queues.
                Use(creator, itemID, item.inBags)
                local short = item.need - item.inBags
                if short > 0 then
                    work[#work + 1] = { creator = creator, itemID = itemID, short = short, covered = item.covered or 0 }
                end
            end
        end
    end

    local groups = NewGroups()
    local craftCreator = {}
    -- Items that already have a sub-craft queue making them.
    local craftQueued = {}
    for _, queue in pairs(ns.db.queues) do
        if queue.subItemID then
            craftQueued[queue.subItemID] = true
        end
    end

    for _, job in ipairs(work) do
        local creator, itemID, short = job.creator, job.itemID, job.short
        local pool = OwnPool(creator, itemID)
        local mine = creator == ns.playerKey

        local function TakeOwn(key, groupKey, title, kind)
            local amount = math.min(short, pool[key], Free(creator, itemID))
            if amount <= 0 then
                return
            end
            pool[key] = pool[key] - amount
            Use(creator, itemID, amount)
            groups:Add(groupKey .. ":" .. creator, title, kind, itemID, amount)
            short = short - amount
        end

        TakeOwn("bank", "bank", mine and L["Your bank"] or string.format(L["%s's bank"], creator), "bank")
        TakeOwn("mail", "mail", mine and L["Your mail"] or string.format(L["%s's mail"], creator), "mail")
        TakeOwn("transit", "mailed", mine and L["Mailed to you"] or string.format(L["Mailed to %s"], creator), "mailed")

        -- What the crafter's own sub-craft queue is making isn't asked
        -- of other characters.
        short = short - math.min(short, job.covered or 0)

        -- Other characters, most free first.
        if short > 0 then
            local holders = {}
            for characterKey in pairs(ns.Inventory.GetCharacterKeys()) do
                if characterKey ~= creator then
                    local left = Free(characterKey, itemID)
                    if left > 0 then
                        holders[#holders + 1] = { name = characterKey, left = left }
                    end
                end
            end
            table.sort(holders, function(a, b)
                if a.left == b.left then
                    return a.name < b.name
                end
                return a.left > b.left
            end)
            for _, holder in ipairs(holders) do
                if short <= 0 then
                    break
                end
                local amount = math.min(short, holder.left)
                Use(holder.name, itemID, amount)
                local name = holder.name == ns.playerKey and L["You"] or holder.name
                groups:Add("char:" .. holder.name, name, "character", itemID, amount)
                short = short - amount
            end
        end

        if short > 0 then
            if ns.db.vendorItems[itemID] then
                groups:Add("vendor", L["Vendor"], "vendor", itemID, short)
            elseif ns.Craftables.Find(itemID, creator) then
                craftCreator[itemID] = craftCreator[itemID] or creator
                groups:Add("craft", L["Craft it"], "craft", itemID, short)
            else
                groups:Add("missing", L["Not on any character"], "missing", itemID, short)
            end
        end
    end

    table.sort(groups.list, function(a, b)
        if KIND_ORDER[a.kind] == KIND_ORDER[b.kind] then
            return a.index < b.index
        end
        return KIND_ORDER[a.kind] < KIND_ORDER[b.kind]
    end)

    local result = { totals = totals }
    for _, group in ipairs(groups.list) do
        local lines = {}
        if group.kind == "craft" then
            for _, itemID in ipairs(group.order) do
                local amount = group.amounts[itemID]
                local crafter, craft = ns.Craftables.Find(itemID, craftCreator[itemID])
                local crafts = math.ceil(amount / craft.outputQty)
                local text = string.format(L["Craft %d %s - %s (%s)"], amount, ns.UI.ItemName(itemID), crafter, tostring(craft.professionName or craft.recipeName))
                if craftQueued[itemID] then
                    text = text .. " " .. L["- queued"]
                end
                lines[#lines + 1] = {
                    text = text,
                    detail = DescribeCraftMaterials(craft, crafts),
                }
            end
        else
            local parts = {}
            for _, itemID in ipairs(group.order) do
                parts[#parts + 1] = group.amounts[itemID] .. " " .. ns.UI.ItemName(itemID)
            end
            lines[1] = { text = table.concat(parts, " · ") }
        end
        local items = {}
        for _, itemID in ipairs(group.order) do
            items[#items + 1] = { itemID = itemID, amount = group.amounts[itemID] }
        end
        result[#result + 1] = {
            title = group.title,
            kind = group.kind,
            lines = lines,
            items = items,
        }
    end
    return result
end

-- ============================================================
-- Auction house: search and prices
-- With Auctionator, searches go to its Shopping tab as exact names
-- (Auctionator.API.v1.MultiSearchExact) and prices come from its
-- saved scan data. Without it, Blizzard's own search box is used,
-- one item at a time, and there are no prices.
-- ============================================================

local AUCTIONATOR_CALLER = "Profession Toolkit Forever"

function Shopping.IsAuctionHouseOpen()
    return (AuctionHouseFrame and AuctionHouseFrame:IsShown())
        or (AuctionFrame and AuctionFrame:IsShown())
        or false
end

local function AuctionatorAPI()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if type(api) == "table" then
        return api
    end
    return nil
end

function Shopping.HasAuctionator()
    local api = AuctionatorAPI()
    return api ~= nil and type(api.MultiSearchExact) == "function"
end

-- Auctionator's last seen price in copper, or nil.
function Shopping.AuctionPrice(itemID)
    local api = AuctionatorAPI()
    if not api or type(api.GetAuctionPriceByItemID) ~= "function" then
        return nil
    end
    local ok, price = pcall(api.GetAuctionPriceByItemID, AUCTIONATOR_CALLER, itemID)
    if ok and type(price) == "number" and price > 0 then
        return price
    end
    return nil
end

local function SearchName(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if type(name) == "string" and name ~= "" and not ns.IsSecret(name) then
        return name
    end
    if C_Item.RequestLoadItemDataByID then
        C_Item.RequestLoadItemDataByID(itemID)
    end
    return nil
end

-- Blizzard's search box: types the name and starts the search.
local function BlizzardSearch(name)
    local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
    if bar and bar.SearchBox and bar.SearchBox.SetText then
        bar.SearchBox:SetText(name)
        if type(bar.StartSearch) == "function" then
            bar:StartSearch()
        elseif bar.SearchButton and bar.SearchButton.Click then
            bar.SearchButton:Click()
        end
        return true
    end
    if BrowseName and BrowseName.SetText and AuctionFrameBrowse_Search then
        BrowseName:SetText(name)
        AuctionFrameBrowse_Search()
        return true
    end
    return false
end

-- Searches the auction house for these items (needs it open).
function Shopping.SearchAuctionHouse(itemIDs)
    if not Shopping.IsAuctionHouseOpen() then
        ns.Print(L["open the auction house first."])
        return
    end
    local names = {}
    for _, itemID in ipairs(itemIDs) do
        local name = SearchName(itemID)
        if name then
            names[#names + 1] = name
        end
    end
    if #names == 0 then
        ns.Print(L["item names are still loading. Try again in a moment."])
        return
    end
    if Shopping.HasAuctionator() then
        local ok, problem = pcall(AuctionatorAPI().MultiSearchExact, AUCTIONATOR_CALLER, names)
        if not ok then
            ns.Print(string.format(L["Auctionator couldn't search: %s"], tostring(problem)))
        end
        return
    end
    if not BlizzardSearch(names[1]) then
        ns.Print(L["couldn't find the auction house search box."])
        return
    end
    if #names > 1 then
        ns.Print(string.format(L["searching for %s. Without Auctionator, items are searched one at a time."], names[1]))
    end
end

-- ============================================================
-- Tooltip lines for the Gather and Buy Reagents buttons
-- "Where to get it" for this character's queues, as tooltip lines.
--   skipKind: a group kind to leave out ("bank" for Gather).
--   skipItems: { [itemID] = true } items to leave out (what this
--   vendor sells, for Buy Reagents).
-- Returns how many lines were added (tooltip nil: only counts).
-- ============================================================

function Shopping.AddWhereLines(
    tooltip,
    heading,
    skipKind,
    skipItems
)
    local added = 0
    for _, group in ipairs(Shopping.Build(ns.playerKey)) do
        if group.kind ~= skipKind then
            local parts = {}
            for _, entry in ipairs(group.items) do
                if not (skipItems and skipItems[entry.itemID]) then
                    parts[#parts + 1] = entry.amount .. " " .. ns.UI.ItemName(entry.itemID)
                end
            end
            if #parts > 0 and not tooltip then
                added = added + 1
            elseif #parts > 0 then
                if added == 0 and heading then
                    tooltip:AddLine(" ")
                    tooltip:AddLine(heading, 1, 0.82, 0)
                end
                local missing = group.kind == "missing"
                if group.kind == "craft" then
                    for _, line in ipairs(group.lines) do
                        tooltip:AddLine(line.text, 1, 1, 1, true)
                    end
                else
                    tooltip:AddDoubleLine(table.concat(parts, ", "), group.title, 1, 1, 1, missing and 1 or 0.7, missing and 0.42 or 0.7, missing and 0.42 or 0.7)
                end
                added = added + 1
            end
        end
    end
    return added
end

