local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Inventory
-- Item counts per character: bags (with reagent bag), bank tabs
-- and mail inbox, read whenever this character can see them.
-- Mail sent to one of your characters is kept "in transit"
-- until that character's inbox is read.
-- ============================================================

ns.Inventory = {}

local Inventory = ns.Inventory

-- ============================================================
-- Container IDs
-- ============================================================

function Inventory.GetBagIDs()
    local ids = {}
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5
    for bag = 0, lastBag do
        ids[#ids + 1] = bag
    end
    return ids
end

-- Character bank tabs (CharacterBankTab_1..9 = 6..14 on build 71309).
function Inventory.GetBankIDs()
    local ids = {}
    if Enum and type(Enum.BagIndex) == "table" then
        for key, value in pairs(Enum.BagIndex) do
            if type(key) == "string" and string.find(key, "^CharacterBankTab_") and type(value) == "number" then
                ids[#ids + 1] = value
            end
        end
    end
    if #ids == 0 then
        for bag = 6, 14 do
            ids[#ids + 1] = bag
        end
    end
    table.sort(ids)
    return ids
end

local function CountContainers(bagIDs)
    local counts = {}
    for _, bag in ipairs(bagIDs) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
            end
        end
    end
    return counts
end

-- ============================================================
-- Scans (current character only)
-- ============================================================

function Inventory.ScanBags()
    local record = ns.GetCharacter(ns.playerKey)
    record.bags = CountContainers(Inventory.GetBagIDs())
    record.seen.bags = time()
end

function Inventory.ScanBank()
    if not Inventory.bankOpen then
        return
    end
    local record = ns.GetCharacter(ns.playerKey)
    record.bank = CountContainers(Inventory.GetBankIDs())
    record.seen.bank = time()
end

function Inventory.ScanInbox()
    local record = ns.GetCharacter(ns.playerKey)
    local counts = {}
    local shown = ns.SafeNumber((GetInboxNumItems())) or 0
    local maxAttachments = ATTACHMENTS_MAX_RECEIVE or 16

    for mailIndex = 1, shown do
        local hasItem = select(8, GetInboxHeaderInfo(mailIndex))
        if hasItem and not ns.IsSecret(hasItem) then
            for attachIndex = 1, maxAttachments do
                local _, itemID, _, count = GetInboxItem(mailIndex, attachIndex)
                if itemID then
                    counts[itemID] = (counts[itemID] or 0) + (count or 1)
                end
            end
        end
    end

    record.mail = counts
    record.seen.mail = time()

    -- The inbox now shows everything that was in transit to us.
    Inventory.ClearTransitTo(ns.playerKey)
end

-- ============================================================
-- In transit
-- ============================================================

-- If Syndicator is loaded, the recipient's Syndicator mail count is
-- remembered at send time. Should Syndicator itself count mail sent
-- to your characters, that rise is taken off "on the way" so the
-- same items are never counted twice.
function Inventory.AddTransit(
    toCharacter,
    itemID,
    count
)
    local baseline
    local syndicator = ns.Companions.GetSyndicatorCounts(itemID)
    if syndicator then
        local entry = syndicator[toCharacter]
        baseline = entry and entry.mail or 0
    end
    table.insert(ns.db.inTransit, {
        to = toCharacter,
        from = ns.playerKey,
        itemID = itemID,
        count = count,
        sent = time(),
        syndicatorMail = baseline,
    })
end

function Inventory.ClearTransitTo(characterKey)
    local kept = {}
    for _, entry in ipairs(ns.db.inTransit) do
        if entry.to ~= characterKey then
            kept[#kept + 1] = entry
        end
    end
    ns.db.inTransit = kept
end

function Inventory.ClearAllTransit()
    ns.db.inTransit = {}
    ns.Fire("PTF_INVENTORY_CHANGED")
end

function Inventory.GetTransitCount(
    characterKey,
    itemID,
    syndicatorMail
)
    local total = 0
    local baseline
    for _, entry in ipairs(ns.db.inTransit) do
        if entry.to == characterKey and entry.itemID == itemID then
            total = total + entry.count
            if entry.syndicatorMail and (not baseline or entry.syndicatorMail < baseline) then
                baseline = entry.syndicatorMail
            end
        end
    end
    if baseline and syndicatorMail then
        total = total - math.max(0, syndicatorMail - baseline)
    end
    return math.max(0, total)
end

-- Every character with data: our own records plus Syndicator's.
function Inventory.GetCharacterKeys()
    local keys = {}
    for key in pairs(ns.db.characters) do
        keys[key] = true
    end
    for key in pairs(ns.Companions.GetSyndicatorCharacters() or {}) do
        keys[key] = true
    end
    return keys
end

-- ============================================================
-- Lookups
-- ============================================================

-- Returns bags, bank, mail, transit counts of an item for a character.
-- Syndicator is used for characters it knows; our own scans cover
-- the rest, and Syndicator not being loaded.
function Inventory.GetCounts(
    characterKey,
    itemID
)
    local syndicatorCharacters = ns.Companions.GetSyndicatorCharacters()
    if syndicatorCharacters and syndicatorCharacters[characterKey] then
        local counts = ns.Companions.GetSyndicatorCounts(itemID)
        if counts then
            local entry = counts[characterKey]
            local mail = entry and entry.mail or 0
            return entry and entry.bags or 0,
                entry and entry.bank or 0,
                mail,
                Inventory.GetTransitCount(characterKey, itemID, mail)
        end
    end

    local record = ns.db.characters[characterKey]
    if not record then
        return 0, 0, 0, Inventory.GetTransitCount(characterKey, itemID)
    end
    return record.bags[itemID] or 0,
        record.bank[itemID] or 0,
        record.mail[itemID] or 0,
        Inventory.GetTransitCount(characterKey, itemID)
end

function Inventory.GetTotal(
    characterKey,
    itemID
)
    local bags, bank, mail, transit = Inventory.GetCounts(characterKey, itemID)
    return bags + bank + mail + transit
end

-- Live bag count for the current character (includes reagent bag).
function Inventory.GetLiveBagCount(itemID)
    return C_Item.GetItemCount(itemID, false, false, true, false) or 0
end

-- ============================================================
-- Sent mail -> in transit
-- SendMail is post-hooked to remember what was attached; the
-- record is kept only if the mail really goes out and the
-- recipient is one of your characters.
-- ============================================================

local pendingMail

local function SnapshotOutgoingMail(recipient)
    if type(recipient) ~= "string" or recipient == "" then
        pendingMail = nil
        return
    end
    local items = {}
    for slot = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local _, itemID, _, count = GetSendMailItem(slot)
        if itemID then
            items[#items + 1] = { itemID = itemID, count = count or 1 }
        end
    end
    pendingMail = {
        recipient = strtrim(recipient),
        items = items,
    }
end

if hooksecurefunc and SendMail then
    hooksecurefunc("SendMail", function(recipient)
        SnapshotOutgoingMail(recipient)
    end)
end

ns.On("MAIL_SEND_SUCCESS", function()
    if not pendingMail then
        return
    end
    local known = ns.Companions.GetKnownCharacters()
    if known[pendingMail.recipient] and pendingMail.recipient ~= ns.playerKey then
        for _, item in ipairs(pendingMail.items) do
            Inventory.AddTransit(pendingMail.recipient, item.itemID, item.count)
        end
    end
    pendingMail = nil
    Inventory.ScanBags()
    ns.Fire("PTF_INVENTORY_CHANGED")
end)

ns.On("MAIL_FAILED", function()
    pendingMail = nil
end)

-- ============================================================
-- Events
-- ============================================================

ns.On("PLAYER_LOGIN", function()
    Inventory.ScanBags()
end)

ns.On("BAG_UPDATE_DELAYED", function()
    ns.Companions.ClearSyndicatorCache()
    Inventory.ScanBags()
    Inventory.ScanBank()
    ns.Fire("PTF_INVENTORY_CHANGED")
end)

ns.On("BANKFRAME_OPENED", function()
    Inventory.bankOpen = true
    Inventory.ScanBank()
    ns.Fire("PTF_BANK_OPENED")
    ns.Fire("PTF_INVENTORY_CHANGED")
end)

ns.On("BANKFRAME_CLOSED", function()
    Inventory.bankOpen = false
    ns.Fire("PTF_BANK_CLOSED")
end)

ns.On("PLAYERBANKSLOTS_CHANGED", function()
    Inventory.ScanBank()
    ns.Fire("PTF_INVENTORY_CHANGED")
end)

ns.On("MAIL_SHOW", function()
    Inventory.mailOpen = true
end)

ns.On("MAIL_CLOSED", function()
    Inventory.mailOpen = false
    ns.Fire("PTF_MAIL_CLOSED")
end)

ns.On("MAIL_INBOX_UPDATE", function()
    Inventory.ScanInbox()
    ns.Fire("PTF_INVENTORY_CHANGED")
end)
