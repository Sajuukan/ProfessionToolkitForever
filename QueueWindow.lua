local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Queue window (approved mockup)
-- A summary line, then one card per queue in a scroll area capped
-- at one open and three collapsed cards, then "Where to get it"
-- below the scroll area. Queues start open; click a card's header
-- to collapse it. Docks beside the profession window until you
-- drag it; Reset position docks it again.
-- ============================================================

local UI = ns.UI
local C = UI.COLORS

-- Width: cards plus margins; the scrollbar adds BAR_WIDTH only
-- while it is shown, and "Where to get it" always spans it all.
local CARD_WIDTH = 400
local SCROLL_WIDTH = CARD_WIDTH
local MARGIN = 12
local BAR_WIDTH = 22
local WINDOW_WIDTH = CARD_WIDTH + MARGIN * 2
local CARD_GAP = 10
local MAX_QUEUE_HEIGHT = 540
local MAX_SOURCES_HEIGHT = 400  -- Where to get it scrolls past this
local DOCK_GAP = 60
local ROW_HEIGHT = 22

local window
local cardPool
local sourceCards = {}     -- the "Where to get it" card (one, merged)
local floatWindow          -- Where to get it as its own window
local auctionHouseOpen = false
local floatClosed = false      -- closed (X or Escape): hidden until the queue window or AH opens again
local hidingFloat = false      -- our own Hide, not the player closing it
local floatDragging = false
local followMouseUp = false    -- GLOBAL_MOUSE_UP is listened for (ends a drag-out)
local shownByDock = false
local collapsed = {}
local pendingRemove = {}   -- queueID -> true after the first click on X
local countdown = nil      -- { left = seconds, token = table } while auto-closing

local AUTO_CLOSE_SECONDS = 5
local REMOVE_CONFIRM_SECONDS = 4

local function Plural(count, one, many)
    return string.format(count == 1 and one or many, count)
end

-- ============================================================
-- Position and docking
-- ============================================================

-- A dragged position wins everywhere. Until then, or after Reset
-- position, the window docks beside the profession window: on its
-- right, or on its left when the screen has no room on the right.
local function Place()
    window:ClearAllPoints()
    local saved = ns.db.settings.freePosition
    if saved then
        window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved.left, saved.top)
        window.isDocked = false
        return
    end

    local professionRight = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame:GetRight()
    if professionRight then
        local scale = ProfessionsFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local roomOnRight = UIParent:GetRight() - professionRight * scale
        -- Offsets are in the window's own (scaled) units: divide by its
        -- scale so the gap stays the same on screen at any Window Scale.
        local windowScale = window:GetScale()
        if roomOnRight >= DOCK_GAP + window:GetWidth() * windowScale then
            window:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", DOCK_GAP / windowScale, 0)
        else
            window:SetPoint("TOPRIGHT", ProfessionsFrame, "TOPLEFT", -8 / windowScale, 0)
        end
        window.isDocked = true
        return
    end

    window:SetPoint("TOPLEFT", UIParent, "CENTER", 80, 300)
    window.isDocked = false
end

local function SavePosition(frame)
    local left = frame:GetLeft()
    local top = frame:GetTop()
    if not left or not top then
        return
    end
    ns.db.settings.freePosition = {
        left = left,
        top = top,
    }
    Place()
end

local function ResetPosition()
    ns.db.settings.freePosition = nil
    Place()
end

-- ============================================================
-- Notice (flashing line, e.g. "click Craft-it again")
-- ============================================================

local noticeToken = 0

function ns.ShowQueueNotice(
    text,
    seconds
)
    if not window then
        return
    end
    noticeToken = noticeToken + 1
    local token = noticeToken
    window.notice:SetText(text)
    window.notice:Show()
    window.noticeFlash:Play()
    if C_Timer and C_Timer.After then
        C_Timer.After(seconds or 15, function()
            if token == noticeToken then
                ns.HideQueueNotice()
            end
        end)
    end
end

function ns.HideQueueNotice()
    if not window then
        return
    end
    window.noticeFlash:Stop()
    window.notice:Hide()
end

-- ============================================================
-- Cards
-- ============================================================

local Refresh

local function BuildReagentRow(card)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(CARD_WIDTH - 20, ROW_HEIGHT - 2)

    row.icon = UI.CreateIcon(row, 18)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    UI.SetItemTooltip(row.icon, function()
        return row.itemID
    end)

    row.name = UI.CreateText(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)

    row.amount = UI.CreateText(row, "GameFontHighlight")
    row.amount:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.amount:SetJustifyH("RIGHT")

    -- Hover the amount: where every character keeps this item.
    local hover = CreateFrame("Frame", nil, row)
    hover:SetPoint("TOPLEFT", row.amount, "TOPLEFT", -6, 3)
    hover:SetPoint("BOTTOMRIGHT", row.amount, "BOTTOMRIGHT", 4, -3)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        if row.itemID then
            ns.ShowHoldingsTooltip(self, row.itemID, row.creator)
        end
    end)
    hover:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row.amountHover = hover
    return row
end

-- Tooltip listing who holds an item: the queue's creator first,
-- then every other character that has some.
function ns.ShowHoldingsTooltip(
    owner,
    itemID,
    creator
)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(UI.ItemName(itemID))
    local keys = {}
    for key in pairs(ns.Inventory.GetCharacterKeys()) do
        if key ~= creator then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    if creator then
        table.insert(keys, 1, creator)
    end
    local any = false
    for _, key in ipairs(keys) do
        local text = ns.Tooltip.DescribeHoldings(key, itemID)
        if text then
            any = true
            local name = key == ns.playerKey and L["You"] or key
            GameTooltip:AddDoubleLine(name, text, 1, 0.82, 0, 1, 1, 1)
        end
    end
    if not any then
        GameTooltip:AddLine(L["None of your characters have any."], 0.73, 0.73, 0.73)
    end
    GameTooltip:Show()
end

local function BuildCard(content)
    local card = CreateFrame("Frame", nil, content, "BackdropTemplate")
    card:SetWidth(CARD_WIDTH)
    UI.ApplyBackdrop(card, C.CARD, C.CARD_BORDER)

    -- Header strip: click to collapse or open.
    local header = UI.CreateCardHeader(card, true)
    card.chevron = UI.CreateArrow(header, 14, "down")
    card.chevron:SetPoint("LEFT", header, "LEFT", 6, 0)
    header.text:SetPoint("LEFT", card.chevron, "RIGHT", 4, 0)
    header:SetScript("OnClick", function()
        local queueID = card.queueID
        collapsed[queueID] = not collapsed[queueID] or nil
        Refresh()
    end)
    card.header = header

    -- Remove needs a second click within a few seconds.
    card.removeButton = UI.CreateCloseButton(header, 24, function()
        local queueID = card.queueID
        if pendingRemove[queueID] then
            pendingRemove[queueID] = nil
            GameTooltip:Hide()
            ns.Queue.Remove(queueID)
            return
        end
        pendingRemove[queueID] = true
        Refresh()
        if C_Timer and C_Timer.After then
            C_Timer.After(REMOVE_CONFIRM_SECONDS, function()
                if pendingRemove[queueID] then
                    pendingRemove[queueID] = nil
                    Refresh()
                end
            end)
        end
    end)
    card.removeButton:SetPoint("RIGHT", header, "RIGHT", 0, 0)
    card.removeButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if pendingRemove[card.queueID] then
            GameTooltip:SetText(L["Click again to remove this queue."])
        else
            GameTooltip:SetText(L["Remove this queue"])
            GameTooltip:AddLine(L["Click twice to remove it."], 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    card.removeButton:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- Recipe line: icon, name, who queued it, count.
    card.icon = UI.CreateIcon(card, 38)
    card.icon:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 8, -9)
    UI.SetItemTooltip(card.icon, function()
        local queue = ns.db.queues[card.queueID]
        return queue and queue.outputItemID
    end)

    card.name = UI.CreateText(card, "GameFontNormalLarge", CARD_WIDTH - 160)
    UI.SetTextRole(card.name, C.RECIPE)
    card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 8, -2)
    card.name:SetWordWrap(false)

    card.by = UI.CreateText(card, "GameFontHighlightSmall", CARD_WIDTH - 160)
    card.by:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    UI.SetTextRole(card.by, C.GRAY)

    card.plus = UI.CreateStepButton(card, "right", window.scroll, function()
        ns.Queue.ChangeCount(card.queueID, 1)
    end)
    card.plus:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -8, -19)

    card.countBox = UI.CreateNumberBox(card, 34, 1)
    card.countBox:SetPoint("RIGHT", card.plus, "LEFT", -6, 0)
    card.countBox:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then
            return
        end
        local value = tonumber(self:GetText())
        if value and value >= 1 then
            ns.Queue.SetRemaining(card.queueID, value)
        end
    end)
    card.countBox:SetScript("OnEnter", function(self)
        local queue = ns.db.queues[card.queueID]
        if not queue then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Crafts left to make"])
        if queue.parentID then
            GameTooltip:AddLine(string.format(L["Set by the %s queue: it follows what that queue is still short."], tostring(queue.parentName)), 1, 1, 1, true)
        end
        local perCraft = ns.Queue.GetOutputQty(queue)
        if perCraft > 1 then
            local remaining = queue.count - queue.crafted
            GameTooltip:AddLine(string.format(L["Makes %d per craft: %d items in all."], perCraft, remaining * perCraft), 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    card.countBox:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    card.countBox:SetScript("OnEditFocusLost", function(self)
        local queue = ns.db.queues[card.queueID]
        if queue then
            self:SetText(tostring(queue.count - queue.crafted))
        end
    end)

    card.minus = UI.CreateStepButton(card, "left", window.scroll, function()
        ns.Queue.ChangeCount(card.queueID, -1)
    end)
    card.minus:SetPoint("RIGHT", card.countBox, "LEFT", -8, 0)

    -- Open part: progress bar, reagent rows, Craft-it.
    local bar = CreateFrame("StatusBar", nil, card, "BackdropTemplate")
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    bar:SetSize(CARD_WIDTH - 18, 8)
    bar:SetPoint("TOPLEFT", card.icon, "BOTTOMLEFT", 0, -10)
    bar:SetMinMaxValues(0, 1)
    UI.ApplyBackdrop(bar, C.BAR_BACK, C.CARD_BORDER)
    card.bar = bar

    card.rows = {}

    -- First click opens the profession on the recipe with the count
    -- filled in; once it's showing, the button reads "Craft N" and the
    -- next click crafts them.
    card.craftButton = UI.CreateStyledButton(card, L["Craft-it"], 80, 22, function()
        local queue = ns.db.queues[card.queueID]
        if not queue then
            return
        end
        -- Same as Craft All: a "Replace enchant?" box comes first.
        if ns.Profession.HandleReplaceEnchantPress() then
            return
        end
        if ns.Profession.IsShowingRecipe(queue.recipeID) then
            ns.Profession.CraftQueued(queue)
        else
            ns.Profession.CraftIt(queue)
        end
    end)
    UI.SkinnableButton(card.craftButton, "primary")
    card.craftButton:SetMotionScriptsWhileDisabled(true)
    card.craftButton:SetScript("OnEnter", function(self)
        if self:IsEnabled() or not card.entry then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Not ready to craft"])
        for _, item in ipairs(card.entry.items) do
            local waiting = item.total - item.inBags
            if waiting > 0 then
                GameTooltip:AddLine(string.format(L["%d %s waiting in your bank or mail"], waiting, UI.ItemName(item.itemID)), 1, 0.72, 0.3, true)
            end
            if item.toGet > 0 then
                GameTooltip:AddLine(string.format(L["%d %s missing - see Where to get it"], item.toGet, UI.ItemName(item.itemID)), 1, 0.42, 0.42, true)
            end
        end
        for _, sub in ipairs(ns.Queue.ListSubs(card.queueID)) do
            local who = sub.creator == ns.playerKey and "" or (" - " .. sub.creator)
            GameTooltip:AddLine(string.format(L["Craft %s first (queued)%s"], tostring(sub.recipeName), who), 0.6, 0.8, 1, true)
        end
        GameTooltip:Show()
    end)
    card.craftButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    card.status = UI.CreateText(card, "GameFontHighlight", CARD_WIDTH - 110)
    return card
end

local function GetRow(
    card,
    index
)
    local row = card.rows[index]
    if not row then
        row = BuildReagentRow(card)
        card.rows[index] = row
    end
    row:Show()
    return row
end

local function HideRowsFrom(
    card,
    first
)
    for index = first, #card.rows do
        card.rows[index]:Hide()
    end
end

local function ColorFor(
    have,
    need,
    heldSomewhere
)
    if have >= need then
        return C.GREEN
    elseif heldSomewhere then
        return C.ORANGE
    end
    return C.RED
end

-- Shared layout: header 26, recipe line to 73. Returns the height.
local function LayoutOpenPart(
    card,
    rowCount,
    showButton,
    showBar
)
    local top = 73 + 10
    if showBar then
        card.bar:Show()
        top = top + 8 + 8
    else
        card.bar:Hide()
    end
    for index = 1, rowCount do
        local row = card.rows[index]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(top + (index - 1) * ROW_HEIGHT))
    end
    local buttonTop = top + rowCount * ROW_HEIGHT + 4
    card.status:ClearAllPoints()
    if showButton then
        card.craftButton:Show()
        card.craftButton:ClearAllPoints()
        card.craftButton:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -buttonTop)
        card.status:SetPoint("LEFT", card.craftButton, "RIGHT", 10, 0)
    else
        card.craftButton:Hide()
        card.status:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(buttonTop + 4))
    end
    return buttonTop + 22 + 10
end

local function LayoutCollapsed(card)
    card.bar:Hide()
    card.craftButton:Hide()
    HideRowsFrom(card, 1)
    card.status:ClearAllPoints()
    card.status:SetPoint("TOPLEFT", card, "TOPLEFT", 54, -79)
    return 79 + 14 + 10
end

local STATUS = {
    bags = { L["Ready to craft"], C.GREEN },
    ready = { L["You have it all - gather it first"], C.ORANGE },
    missing = { L["Missing materials - see Where to get it"], C.RED },
}

-- This character's own queue.
local function FillOwnCard(
    card,
    queue,
    entry
)
    card.queueID = queue.id
    local isCollapsed = collapsed[queue.id] == true
    card.chevron:PointTo(isCollapsed and "right" or "down")
    if pendingRemove[queue.id] then
        card.header.text:SetText(UI.Code(C.RED) .. L["Click X again to remove this queue"] .. "|r")
    else
        card.header.text:SetText(string.format(L["Queue · %s"], tostring(queue.professionName or L["Profession"])))
    end
    card.entry = entry
    card.removeButton:Show()
    local isSub = queue.parentID ~= nil
    -- A sub-craft's count follows its parent queue, so no arrows and
    -- no typing in the box.
    card.minus:SetShown(not isSub)
    card.plus:SetShown(not isSub)
    card.countBox:Show()
    if isSub then
        card.countBox:ClearFocus()
        card.countBox:Disable()
    else
        card.countBox:Enable()
    end

    ns.Queue.EnsureArt(queue)
    card.icon.texture:SetTexture(queue.icon or UI.ItemIcon(queue.outputItemID))
    card.name:SetText(queue.recipeName)
    -- Your own queue: no "queued by"; note what a sub-craft is for, and
    -- multi-item recipes.
    local perCraft = ns.Queue.GetOutputQty(queue)
    local notes = {}
    if isSub then
        notes[#notes + 1] = string.format(L["for %s"], tostring(queue.parentName))
    end
    if perCraft > 1 then
        notes[#notes + 1] = string.format(L["makes %d per craft"], perCraft)
    end
    if #notes > 0 then
        card.by:SetText(table.concat(notes, " · "))
        card.by:Show()
    else
        card.by:SetText("")
        card.by:Hide()
    end
    if not card.countBox:HasFocus() then
        card.countBox:SetText(tostring(queue.count - queue.crafted))
    end

    local status = STATUS[entry.state]
    card.status:SetText(status[1])
    UI.SetTextRole(card.status, status[2])

    if isCollapsed then
        return LayoutCollapsed(card)
    end

    local have, need = 0, 0
    for index, item in ipairs(entry.items) do
        local row = GetRow(card, index)
        row.itemID = item.itemID
        row.creator = queue.creator
        row.icon.texture:SetTexture(UI.ItemIcon(item.itemID))
        row.name:SetText(UI.ItemName(item.itemID))
        row.amount:SetText(item.inBags .. " / " .. item.need)
        UI.SetTextRole(row.amount, ColorFor(item.inBags, item.need, item.total >= item.need))
        have = have + item.inBags
        need = need + item.need
    end
    HideRowsFrom(card, #entry.items + 1)

    local fraction = need > 0 and have / need or 1
    card.bar:SetValue(fraction)
    card.bar:SetStatusBarColor(unpack(fraction >= 1 and C.GREEN or C.ORANGE))

    if entry.state == "bags" then
        card.craftButton:Enable()
    else
        card.craftButton:Disable()
    end
    -- "Craft N" only when it can craft: everything in the bags and the
    -- recipe showing. A greyed-out button always reads Craft-it.
    if entry.state == "bags" and ns.Profession.IsShowingRecipe(queue.recipeID) then
        card.craftButton:SetText(string.format(L["Craft %d"], queue.count - queue.crafted))
    else
        card.craftButton:SetText(L["Craft-it"])
    end
    return LayoutOpenPart(card, #entry.items, true, true)
end

-- Another character's queue: what they need and what you have.
local function FillOtherCard(
    card,
    queue,
    creatorStatus
)
    card.queueID = queue.id
    card.entry = nil
    local isCollapsed = collapsed[queue.id] == true
    card.chevron:PointTo(isCollapsed and "right" or "down")
    card.header.text:SetText(string.format(L["Queue · %s"], tostring(queue.professionName or L["Profession"])))
    card.removeButton:Hide()
    card.minus:Hide()
    card.plus:Hide()
    card.countBox:Hide()

    ns.Queue.EnsureArt(queue)
    card.icon.texture:SetTexture(queue.icon or UI.ItemIcon(queue.outputItemID))
    card.name:SetText(queue.recipeName .. " x" .. (queue.count - queue.crafted))
    if queue.parentID then
        card.by:SetText(string.format(L["for %s - queued for %s"], tostring(queue.parentName), queue.creator))
    else
        card.by:SetText(string.format(L["queued by %s"], queue.creator))
    end
    card.by:Show()

    local entry = creatorStatus[queue.id]
    local ready = entry and entry.state ~= "missing"
    local contribution = ready and {} or ns.Queue.GetContribution(queue, creatorStatus)
    local canHelp = false
    local needsBank = false
    for _, item in ipairs(contribution) do
        if item.inBags + item.inBank > 0 then
            canHelp = true
        end
        if item.inBags < item.missing and item.inBank > 0 then
            needsBank = true
        end
    end
    if ready then
        card.status:SetText(L["Ready to craft"])
        UI.SetTextRole(card.status, C.GREEN)
    elseif needsBank then
        card.status:SetText(L["Gather at the bank, then Mail-it"])
        UI.SetTextRole(card.status, C.ORANGE)
    elseif canHelp then
        card.status:SetText(L["In your bags - Mail-it at the mailbox"])
        UI.SetTextRole(card.status, C.GREEN)
    else
        card.status:SetText(L["You have none of what they need"])
        UI.SetTextRole(card.status, C.GRAY)
    end

    if isCollapsed then
        return LayoutCollapsed(card)
    end

    for index, item in ipairs(contribution) do
        local row = GetRow(card, index)
        row.itemID = item.itemID
        row.creator = queue.creator
        row.icon.texture:SetTexture(UI.ItemIcon(item.itemID))
        row.name:SetText(UI.ItemName(item.itemID) .. " " .. UI.Code(C.GRAY) .. string.format(L["needs %d"], item.missing) .. "|r")
        local yours = item.inBags + item.inBank
        if item.inBank > 0 then
            row.amount:SetText(string.format(L["you have %d (%d in bank)"], yours, item.inBank))
        else
            row.amount:SetText(string.format(L["you have %d"], yours))
        end
        UI.SetTextRole(row.amount, yours > 0 and C.GREEN or C.GRAY)
    end
    HideRowsFrom(card, #contribution + 1)
    return LayoutOpenPart(card, #contribution, false, false)
end

-- ============================================================
-- Where to get it
-- ============================================================

-- The Where to get it card covers every crafter whose queues are
-- showing, so an alt (a bank alt buying at the Auction House) sees
-- everything still needed.
local function GetSourceCard(index)
    local card = sourceCards[index]
    if not card then
        -- Moved to wherever it shows (queue window or its own window)
        -- each time it's filled; the queue window may not exist yet.
        card = CreateFrame("Frame", nil, window and window.sourcesContent or UIParent, "BackdropTemplate")
        card:SetWidth(CARD_WIDTH)
        UI.ApplyBackdrop(card, C.CARD, C.CARD_BORDER)
        local header = UI.CreateCardHeader(card, false)
        header.text:SetPoint("LEFT", header, "LEFT", 10, 0)
        card.header = header
        card.lines = {}
        card.search = { buttons = {}, all = nil, items = {} }
        sourceCards[index] = card
        if index == 1 then
            ns.SetUpSourcesDrag(header)
            ns.SourcesHeaderForTests = function()
                return header
            end
        end
    end
    return card
end

local function GetSourceLine(card, index)
    local line = card.lines[index]
    if not line then
        line = UI.CreateText(card, "GameFontHighlight", CARD_WIDTH - 20)
        line:SetSpacing(2)
        card.lines[index] = line
    end
    line:Show()
    return line
end

-- Fills the Where to get it card; returns its height.
--   whose: "your", "their" or "crafters'" - whose bags the totals count.
local function FillSourceCard(card, title, groups, width, whose)
    card:SetWidth(width)
    card.header.text:SetText(title)
    for _, line in ipairs(card.lines) do
        line:Hide()
    end
    local top = 26 + 10
    local index = 0

    -- Needed for all queues: each reagent's total, what is already in
    -- the crafter's bags, and what is still to get.
    if groups.totals and #groups.totals > 0 then
        index = index + 1
        local titleLine = GetSourceLine(card, index)
        titleLine:SetWidth(width - 20)
        titleLine:ClearAllPoints()
        titleLine:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
        titleLine:SetText(UI.Code(C.SECTION) .. string.upper(L["Needed for all queues"]) .. "|r")
        top = top + titleLine:GetStringHeight() + 3
        for _, total in ipairs(groups.totals) do
            index = index + 1
            local line = GetSourceLine(card, index)
            line:SetWidth(width - 20)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
            local name = UI.ItemName(total.itemID)
            local toGet = total.need - total.inBags
            local allIn = {
                your = L["%s: %d needed · all in your bags"],
                their = L["%s: %d needed · all in their bags"],
                crafters = L["%s: %d needed · all in crafters' bags"],
            }
            local someIn = {
                your = L["%s: %d needed · %d in your bags · %d to get"],
                their = L["%s: %d needed · %d in their bags · %d to get"],
                crafters = L["%s: %d needed · %d in crafters' bags · %d to get"],
            }
            if toGet <= 0 then
                line:SetText(UI.Code(C.GREEN) .. string.format(allIn[whose], name, total.need) .. "|r")
            elseif total.inBags > 0 then
                line:SetText(string.format(someIn[whose], name, total.need, total.inBags, toGet))
            else
                line:SetText(string.format(L["%s: %d needed · %d to get"], name, total.need, toGet))
            end
            top = top + line:GetStringHeight() + 4
        end
        top = top + 6
    end
    for _, button in ipairs(card.search.buttons) do
        button:Hide()
    end
    if card.search.all then
        card.search.all:Hide()
    end
    local atAuctionHouse = ns.Shopping.IsAuctionHouseOpen()
    local buttonIndex = 0

    for _, group in ipairs(groups) do
        index = index + 1
        local titleLine = GetSourceLine(card, index)
        titleLine:SetWidth(width - 20)
        titleLine:ClearAllPoints()
        titleLine:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
        local color = UI.Code(group.kind == "missing" and C.RED or C.SECTION)
        titleLine:SetText(color .. string.upper(group.title) .. "|r")

        if group.kind == "missing" then
            -- One line per item, with its auction price (Auctionator)
            -- and, at the auction house, a Search button; Search all
            -- on the heading.
            local buttonWidth = atAuctionHouse and 64 or 0
            if atAuctionHouse then
                card.search.all = card.search.all or UI.CreateStyledButton(card, L["Search all"], 84, 18, function()
                    ns.Shopping.SearchAuctionHouse(card.search.items or {})
                end)
                UI.SkinnableButton(card.search.all, "normal")
                card.search.all:ClearAllPoints()
                card.search.all:SetPoint("RIGHT", card, "TOPRIGHT", -10, -top - 6)
                card.search.all:Show()
            end
            top = top + math.max(titleLine:GetStringHeight(), atAuctionHouse and 16 or 0) + 5

            local allItems = {}
            local total, priced, unpriced = 0, 0, 0
            for _, item in ipairs(group.items) do
                allItems[#allItems + 1] = item.itemID
                index = index + 1
                local line = GetSourceLine(card, index)
                line:SetWidth(width - 20 - buttonWidth)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
                local text = item.amount .. " " .. UI.ItemName(item.itemID)
                local price = ns.Shopping.AuctionPrice(item.itemID)
                if price then
                    text = text .. UI.Code(C.GRAY) .. " - " .. string.format(L["%s each"], UI.FormatMoney(price)) .. "|r"
                    total = total + price * item.amount
                    priced = priced + 1
                elseif ns.Shopping.HasAuctionator() then
                    unpriced = unpriced + 1
                end
                line:SetText(text)
                local lineHeight = line:GetStringHeight()
                if atAuctionHouse then
                    buttonIndex = buttonIndex + 1
                    local button = card.search.buttons[buttonIndex]
                    if not button then
                        button = UI.CreateStyledButton(card, L["Search"], 60, 18, function(self)
                            if self.itemID then
                                ns.Shopping.SearchAuctionHouse({ self.itemID })
                            end
                        end)
                        UI.SkinnableButton(button, "normal")
                        card.search.buttons[buttonIndex] = button
                    end
                    button.itemID = item.itemID
                    button:ClearAllPoints()
                    button:SetPoint("RIGHT", card, "TOPRIGHT", -10, -top - 7)
                    button:Show()
                    lineHeight = math.max(lineHeight, 18)
                end
                top = top + lineHeight + 4
            end
            card.search.items = allItems
            if priced > 0 then
                index = index + 1
                local line = GetSourceLine(card, index)
                line:SetWidth(width - 20)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
                local text = string.format(L["About %s for all of it"], UI.FormatMoney(total))
                if unpriced > 0 then
                    text = text .. " " .. string.format(L["(no price yet for %d)"], unpriced)
                end
                line:SetText(UI.Code(C.GRAY) .. text .. "|r")
                top = top + line:GetStringHeight() + 4
            end
            top = top + 6
        else
        top = top + titleLine:GetStringHeight() + 3

        for _, entry in ipairs(group.lines) do
            index = index + 1
            local line = GetSourceLine(card, index)
            line:SetWidth(width - 20)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -top)
            local text = entry.text
            if entry.detail then
                text = text .. "\n" .. UI.Code(C.GRAY) .. "   " .. entry.detail .. "|r"
            end
            line:SetText(text)
            top = top + line:GetStringHeight() + 4
        end
        top = top + 6
        end
    end
    local height = top + 4
    card:SetHeight(height)
    card:Show()
    return height
end

-- Every crafter whose queues are showing (yours first), their
-- shopping groups, and whose bags the totals count.
local function BuildSourceGroups()
    local crafters = {}
    if #ns.Queue.ListOwn() > 0 then
        crafters[1] = ns.playerKey
    end
    local seen = {}
    local others = {}
    for _, queue in ipairs(ns.Queue.ListOthers()) do
        if not seen[queue.creator] then
            seen[queue.creator] = true
            others[#others + 1] = queue.creator
        end
    end
    table.sort(others)
    for _, creator in ipairs(others) do
        crafters[#crafters + 1] = creator
    end
    local groups = #crafters > 0 and ns.Shopping.Build(crafters) or {}
    local whose = "crafters"
    if #crafters == 1 then
        whose = crafters[1] == ns.playerKey and "your" or "their"
    end
    return groups, whose
end

-- ============================================================
-- Where to get it as its own window
-- Drag the card's title out of the queue window to float it;
-- Re-attach puts it back. While the auction house is open it
-- always floats beside it, and goes back when it closes. It shows
-- with the queue window or at the auction house; X or Escape close
-- it until one of those opens again.
-- ============================================================

local function IsFloating()
    if ns.db.settings.sourcesDetached then
        return true
    end
    return auctionHouseOpen and not floatClosed
end

local function ShouldShowFloat()
    if floatClosed then
        return false
    end
    return auctionHouseOpen or (window ~= nil and window:IsShown())
end

local function HideFloat()
    if floatWindow and floatWindow:IsShown() then
        hidingFloat = true
        floatWindow:Hide()
        hidingFloat = false
    end
end

local function SaveFloatPosition()
    local left, top = floatWindow:GetLeft(), floatWindow:GetTop()
    if left and top then
        ns.db.settings.sourcesPosition = { left = left, top = top }
    end
end

local function PlaceFloat()
    floatWindow:ClearAllPoints()
    local saved = ns.db.settings.sourcesPosition
    if saved then
        floatWindow:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved.left, saved.top)
    elseif auctionHouseOpen and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        floatWindow:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 12, 0)
    else
        floatWindow:SetPoint("TOPLEFT", UIParent, "CENTER", 80, 200)
    end
end

local UpdateSources

local function Reattach()
    ns.db.settings.sourcesDetached = false
    if auctionHouseOpen then
        -- Back in the queue window for the rest of this visit.
        floatClosed = true
    end
    HideFloat()
    if Refresh then
        Refresh()
    end
end

local function BuildFloatWindow()
    if floatWindow then
        return
    end
    floatWindow = UI.CreateStyledWindow("ProfessionToolkitForeverSourcesWindow", UIParent, WINDOW_WIDTH, 300, L["Where to get it"])
    floatWindow:Hide()
    UI.MakeMovable(floatWindow, SaveFloatPosition)
    floatWindow:SetScale(ns.db.settings.scale or 1)
    -- X and Escape close it (until the queue window or AH opens
    -- again); Re-attach puts it back in the queue window.
    table.insert(UISpecialFrames, floatWindow:GetName())
    floatWindow:SetScript("OnHide", function()
        if hidingFloat then
            return
        end
        floatClosed = true
        if Refresh then
            Refresh()
        end
    end)

    local reattach = UI.CreateStyledButton(floatWindow, L["Re-attach"], 84, 20, Reattach)
    UI.SkinnableButton(reattach, "normal")
    reattach:SetPoint("RIGHT", floatWindow.closeButton, "LEFT", -4, 0)
    reattach:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Re-attach"])
        GameTooltip:AddLine(L["Put Where to get it back in the queue window."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    reattach:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    floatWindow.reattach = reattach

    local scroll, content = UI.CreateScrollArea(floatWindow, CARD_WIDTH, 200)
    scroll:SetPoint("TOPLEFT", floatWindow, "TOPLEFT", MARGIN, -40)
    floatWindow.scroll = scroll
    floatWindow.content = content
    PlaceFloat()
end

-- Fills the floating window (or hides it when there is nothing to get).
local function FillFloat(groups, whose)
    if #groups == 0 or not ShouldShowFloat() then
        HideFloat()
        return
    end
    BuildFloatWindow()
    local card = GetSourceCard(1)
    card:SetParent(floatWindow.content)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", floatWindow.content, "TOPLEFT", 0, 0)
    local total = FillSourceCard(card, L["Where to get it"], groups, CARD_WIDTH, whose)
    local screenHeight = UIParent:GetHeight() / floatWindow:GetScale()
    local height = math.min(total, MAX_SOURCES_HEIGHT + 200, math.max(160, screenHeight - 120))
    local overflow = total > height + 1
    floatWindow.scroll:SetHeight(height)
    floatWindow.content:SetHeight(math.max(total, 1))
    UI.UpdateScrollBar(floatWindow.scroll, total)
    floatWindow:SetWidth(overflow and WINDOW_WIDTH + BAR_WIDTH or WINDOW_WIDTH)
    floatWindow:SetHeight(40 + height + 12)
    if not floatWindow:IsShown() then
        PlaceFloat()
        floatWindow:Show()
    end
end

-- Fills Where to get it wherever it lives now. Returns its height in
-- the queue window (0 when it's floating or empty).
UpdateSources = function()
    local groups, whose = BuildSourceGroups()
    for index = 2, #sourceCards do
        sourceCards[index]:Hide()
    end
    if IsFloating() then
        FillFloat(groups, whose)
        return 0
    end
    if not floatDragging then
        HideFloat()
    end
    if #groups == 0 or not window then
        if sourceCards[1] then
            sourceCards[1]:Hide()
        end
        return 0
    end
    local card = GetSourceCard(1)
    card:SetParent(window.sourcesContent)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", window.sourcesContent, "TOPLEFT", 0, 0)
    return FillSourceCard(card, L["Where to get it"], groups, CARD_WIDTH, whose)
end

-- For the tests: run UpdateSources as if the queue window weren't
-- built yet and no card existed (as after a reload).
function ns.SourcesCardsForTests(replace)
    if replace then
        sourceCards = replace
    end
    return sourceCards
end

function ns.UpdateSourcesForTests(withoutWindow)
    local savedWindow = window
    if withoutWindow then
        window = nil
        sourceCards = {}
    end
    local ok, problem = pcall(UpdateSources)
    window = savedWindow
    if not ok then
        error(problem, 0)
    end
end

-- The card's title: drag it out of the queue window to float it, or
-- drag it to move the floating window.
function ns.SetUpSourcesDrag(header)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if InCombatLockdown() then
            return
        end
        if not IsFloating() then
            ns.db.settings.sourcesDetached = true
            floatClosed = false
            UpdateSources()
            if not floatWindow or not floatWindow:IsShown() then
                return
            end
            -- Start under the cursor, then follow it.
            local scale = floatWindow:GetEffectiveScale()
            local x, y = GetCursorPosition()
            floatWindow:ClearAllPoints()
            floatWindow:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 60, y / scale + 15)
            if Refresh then
                Refresh()
            end
            -- The card moved into the new window mid-drag, so its own
            -- drag-stop never comes. Follow the mouse only when the
            -- mouse-up anywhere on screen can end it; otherwise it just
            -- drops under the cursor, to be moved by its title.
            if not followMouseUp then
                return
            end
        end
        if floatWindow and floatWindow:IsShown() then
            floatDragging = true
            floatWindow:StartMoving()
        end
    end)
    header:SetScript("OnDragStop", function()
        if floatDragging and floatWindow then
            floatWindow:StopMovingOrSizing()
            SaveFloatPosition()
        end
        floatDragging = false
    end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Where to get it"])
        if IsFloating() then
            GameTooltip:AddLine(L["Drag to move. Re-attach puts it back in the queue window."], 1, 1, 1, true)
        else
            GameTooltip:AddLine(L["Drag this title out of the queue window to make it its own window."], 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- ============================================================
-- Refresh
-- ============================================================

Refresh = function()
    if not window or not window:IsShown() then
        return
    end
    cardPool:Reset()

    local own = ns.Queue.ListOwn()
    local others = ns.Queue.ListOthers()
    local ownStatus = ns.Queue.EvaluateCreator(ns.playerKey)

    -- Craft All: only for a character with something ready (or an
    -- enchant box to accept).
    local anyReady = ns.Profession.FindReplaceEnchantPopup() ~= nil
    for _, queue in ipairs(own) do
        if ownStatus[queue.id].state == "bags" then
            anyReady = true
        end
    end
    if anyReady then
        window.craftAll:Enable()
    else
        window.craftAll:Disable()
    end

    -- Summary line.
    -- Same three groups as the cards: ready, to gather, missing.
    local readyCount, gatherCount, missingCount = 0, 0, 0
    for _, queue in ipairs(own) do
        local state = ownStatus[queue.id].state
        if state == "bags" then
            readyCount = readyCount + 1
        elseif state == "ready" then
            gatherCount = gatherCount + 1
        else
            missingCount = missingCount + 1
        end
    end
    -- Only the parts with something to count are shown, so a character with
    -- no queues of its own doesn't read "0 recipes queued".
    local parts = {}
    -- When every one of your recipes is in the same group, say it once:
    -- "1 recipe queued and ready to craft" rather than repeating the count.
    local sameGroup
    if #own > 0 then
        if readyCount == #own then
            sameGroup = UI.Code(C.GREEN) .. L["ready to craft"] .. "|r"
        elseif gatherCount == #own then
            sameGroup = UI.Code(C.ORANGE) .. L["ready to gather from the bank"] .. "|r"
        elseif missingCount == #own then
            sameGroup = UI.Code(C.RED) .. L["missing materials"] .. "|r"
        end
    end
    if sameGroup then
        parts[#parts + 1] = Plural(#own, L["%d recipe queued and"], L["%d recipes queued and"]) .. " " .. sameGroup
    elseif #own > 0 then
        parts[#parts + 1] = Plural(#own, L["%d recipe queued"], L["%d recipes queued"])
    end
    if sameGroup then
        -- Already said in the first part.
    elseif readyCount > 0 then
        parts[#parts + 1] = UI.Code(C.GREEN)
            .. Plural(readyCount, L["%d recipe ready to craft"], L["%d recipes ready to craft"]) .. "|r"
    end
    if gatherCount > 0 and not sameGroup then
        parts[#parts + 1] = UI.Code(C.ORANGE)
            .. Plural(gatherCount, L["%d recipe to gather from the bank"], L["%d recipes to gather from the bank"]) .. "|r"
    end
    if missingCount > 0 and not sameGroup then
        parts[#parts + 1] = UI.Code(C.RED)
            .. Plural(missingCount, L["%d recipe missing materials"], L["%d recipes missing materials"]) .. "|r"
    end
    if #others > 0 then
        parts[#parts + 1] = Plural(#others, L["%d recipe queued by another character"], L["%d recipes queued by other characters"])
    end
    window.summary:SetText(table.concat(parts, " · "))

    -- Cards start below the summary, however many lines it takes.
    local listTop = 36 + window.summary:GetStringHeight() + 8
    window.divider:ClearAllPoints()
    window.divider:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -listTop)
    window.divider:SetPoint("TOPRIGHT", window, "TOPRIGHT", -1, -listTop)
    window.scroll:ClearAllPoints()
    window.scroll:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN, -(listTop + 10))

    -- Cards.
    local offset = 0
    for _, queue in ipairs(own) do
        local card = cardPool:Acquire()
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", window.content, "TOPLEFT", 0, -offset)
        local height = FillOwnCard(card, queue, ownStatus[queue.id])
        card:SetHeight(height)
        offset = offset + height + CARD_GAP
    end
    local statusByCreator = {}
    for _, queue in ipairs(others) do
        local creatorStatus = statusByCreator[queue.creator]
        if not creatorStatus then
            creatorStatus = ns.Queue.EvaluateCreator(queue.creator)
            statusByCreator[queue.creator] = creatorStatus
        end
        local card = cardPool:Acquire()
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", window.content, "TOPLEFT", 0, -offset)
        local height = FillOtherCard(card, queue, creatorStatus)
        card:SetHeight(height)
        offset = offset + height + CARD_GAP
    end

    local contentHeight = math.max(offset - CARD_GAP, 0)
    if #own == 0 and #others == 0 then
        -- The last queue just went (cards were showing): count down and close.
        if window.empty:IsShown() == false and not countdown then
            ns.StartAutoClose()
        end
        if countdown then
            window.empty:SetText(string.format(L["No more queues - closing in %d..."], countdown.left))
        else
            window.empty:SetText(L["No queues yet. Open a profession, pick a recipe and click Create queue of."])
        end
        window.empty:Show()
        contentHeight = 40
    else
        ns.CancelAutoClose()
        window.empty:Hide()
    end
    window.content:SetHeight(math.max(contentHeight, 1))

    -- Where to get it: one card in its own scroll area under the queue
    -- list; its scrollbar turns on only past MAX_SOURCES_HEIGHT.
    local sourcesTotal = UpdateSources()
    local sourcesHeight = math.min(sourcesTotal, MAX_SOURCES_HEIGHT)
    -- Never so tall that the window leaves the screen.
    local screenHeight = UIParent:GetHeight() / window:GetScale()
    sourcesHeight = math.min(sourcesHeight, math.max(120, screenHeight - 160 - 160))
    local sourcesOverflow = sourcesTotal > sourcesHeight + 1

    -- Queue area: as tall as its cards, up to the cap, and never so
    -- tall that the whole window leaves the screen.
    local screenCap = screenHeight - 160 - sourcesHeight
    local scrollHeight = math.max(120, math.min(contentHeight, MAX_QUEUE_HEIGHT, screenCap))
    if contentHeight < 120 then
        scrollHeight = math.max(contentHeight, 40)
    end
    local queueOverflow = contentHeight > scrollHeight + 1

    -- Narrow unless one of the two areas needs its scrollbar.
    window:SetWidth((queueOverflow or sourcesOverflow) and WINDOW_WIDTH + BAR_WIDTH or WINDOW_WIDTH)
    window.scroll:SetHeight(scrollHeight)
    UI.UpdateScrollBar(window.scroll, contentHeight)

    local sourcesScroll = window.sourcesScroll
    if sourcesTotal > 0 then
        sourcesScroll:ClearAllPoints()
        sourcesScroll:SetPoint("TOPLEFT", window.scroll, "BOTTOMLEFT", 0, -CARD_GAP)
        sourcesScroll:SetHeight(sourcesHeight)
        window.sourcesContent:SetHeight(math.max(sourcesTotal, 1))
        sourcesScroll:Show()
        UI.UpdateScrollBar(sourcesScroll, sourcesTotal)
    else
        sourcesScroll:Hide()
    end

    local height = listTop + 10 + scrollHeight + 12 + 34
    if sourcesTotal > 0 then
        height = height + sourcesHeight + CARD_GAP
    end
    window:SetHeight(height)
end

-- ============================================================
-- Auto-close: when the last queue finishes or is removed, the
-- window says "No more queues - closing in 5..." and closes.
-- A new queue during the countdown cancels it.
-- ============================================================

function ns.CancelAutoClose()
    countdown = nil
end

function ns.StartAutoClose()
    if not (C_Timer and C_Timer.After) then
        return
    end
    local token = {}
    countdown = { left = AUTO_CLOSE_SECONDS, token = token }
    local function Tick()
        if not countdown or countdown.token ~= token then
            return
        end
        countdown.left = countdown.left - 1
        if countdown.left <= 0 then
            countdown = nil
            if window and window:IsShown() then
                shownByDock = false
                window:Hide()
            end
            return
        end
        if window and window.empty then
            window.empty:SetText(string.format(L["No more queues - closing in %d..."], countdown.left))
        end
        C_Timer.After(1, Tick)
    end
    C_Timer.After(1, Tick)
end

-- ============================================================
-- Build and show
-- ============================================================

local function BuildWindow()
    if window then
        return
    end
    window = UI.CreateStyledWindow("ProfessionToolkitForeverQueueWindow", UIParent, WINDOW_WIDTH, 400, "Profession Toolkit")
    window:Hide()
    UI.MakeMovable(window, SavePosition)
    table.insert(UISpecialFrames, window:GetName())

    local summary = UI.CreateText(window, "GameFontHighlight", CARD_WIDTH)
    summary:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -38)
    window.summary = summary

    local divider = window:CreateTexture(nil, "ARTWORK")
    UI.SetTextureRole(divider, C.CARD_BORDER, "color")
    divider:SetHeight(1)
    window.divider = divider

    local scroll, content = UI.CreateScrollArea(window, SCROLL_WIDTH, 200)
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN, -74)
    window.scroll = scroll
    window.content = content
    cardPool = UI.CreateRowPool(content, BuildCard)

    local sourcesScroll, sourcesContent = UI.CreateScrollArea(window, CARD_WIDTH, 120)
    sourcesScroll:Hide()
    window.sourcesScroll = sourcesScroll
    window.sourcesContent = sourcesContent

    local empty = UI.CreateText(content, "GameFontDisable", SCROLL_WIDTH)
    empty:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -8)
    empty:SetText(L["No queues yet. Open a profession, pick a recipe and click Create queue of."])
    window.empty = empty


    local resetButton = UI.CreateStyledButton(window, L["Reset position"], 110, 22, ResetPosition)
    UI.SkinnableButton(resetButton, "normal")
    resetButton:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -12, 12)
    resetButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Reset position"])
        GameTooltip:AddLine(L["Dock this window beside the profession window again."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    resetButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- Craft All: one press per step through this character's queues
    -- (see Profession.CraftAll).
    local craftAll = UI.CreateStyledButton(window, L["Craft All"], 96, 22, function()
        ns.Profession.CraftAll()
    end)
    UI.SkinnableButton(craftAll, "primary")
    craftAll:SetPoint("RIGHT", resetButton, "LEFT", -6, 0)
    craftAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L["Craft All"])
        GameTooltip:AddLine(L["Works through this character's queues, sub-crafts first. Press it once for each step."], 1, 1, 1, true)
        local step = ns.Profession.CraftAllNextStep()
        if step then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["Next: %s"], step), 0.4, 1, 0.4, true)
        else
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Nothing is ready to craft yet."], 1, 0.5, 0.25, true)
        end
        GameTooltip:Show()
    end)
    craftAll:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    window.craftAll = craftAll

    local notice = UI.CreateText(window, "GameFontNormal", CARD_WIDTH - 236)
    UI.SetTextRole(notice, C.ORANGE)
    notice:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 14, 16)
    notice:Hide()
    local flash = notice:CreateAnimationGroup()
    local fade = flash:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.25)
    fade:SetDuration(0.6)
    flash:SetLooping("BOUNCE")
    window.notice = notice
    window.noticeFlash = flash

    window:SetScript("OnShow", function()
        floatClosed = false
        Refresh()
    end)
    window:SetScript("OnHide", function()
        ns.CancelAutoClose()
        -- A floating Where to get it goes with the queue window,
        -- except at the auction house.
        if not auctionHouseOpen then
            HideFloat()
        end
        -- Next time it opens empty, it stays open (no countdown).
        if #ns.Queue.List() == 0 then
            window.empty:Show()
        end
    end)
    window:SetScale(ns.db.settings.scale or 1)
    Place()
end

-- Scale from the settings slider. A dragged position is kept where it
-- is on screen (offsets are in the window's own, scaled units).
function ns.ApplyQueueWindowScale(newScale)
    if not window then
        return
    end
    local oldScale = window:GetScale()
    local saved = ns.db.settings.freePosition
    if saved and oldScale > 0 then
        saved.left = saved.left * oldScale / newScale
        saved.top = saved.top * oldScale / newScale
    end
    window:SetScale(newScale)
    if floatWindow then
        local saved = ns.db.settings.sourcesPosition
        local old = floatWindow:GetScale()
        if saved and old > 0 then
            saved.left = saved.left * old / newScale
            saved.top = saved.top * old / newScale
        end
        floatWindow:SetScale(newScale)
        PlaceFloat()
    end
    Place()
    Refresh()
end

function ns.ToggleQueueWindow()
    BuildWindow()
    if window:IsShown() then
        window:Hide()
        return
    end
    shownByDock = false
    Place()
    window:Show()
end

-- ============================================================
-- Events
-- ============================================================

ns.OnMessage("PTF_PROFESSION_SHOWN", function()
    if not ns.db.settings.dockQueueWindow then
        return
    end
    BuildWindow()
    if #ns.Queue.ListOwn() == 0 and not window:IsShown() then
        return
    end
    if not window:IsShown() then
        shownByDock = true
    end
    ns.HideQueueNotice()
    Place()
    window:Show()
    Refresh()
end)

ns.OnMessage("PTF_PROFESSION_HIDDEN", function()
    if not window then
        return
    end
    -- Craft-it closed another profession: stay open for the next click.
    if ns.Profession.keepQueueWindowOpen then
        ns.Profession.keepQueueWindowOpen = nil
        shownByDock = false
        return
    end
    if shownByDock then
        window:Hide()
        shownByDock = false
    elseif window:IsShown() then
        -- Craft N goes back to Craft-it.
        Refresh()
    end
end)

ns.OnMessage("PTF_QUEUES_CHANGED", function()
    -- Queues emptied while the window was closed: open it without a countdown.
    if window and not window:IsShown() and #ns.Queue.List() == 0 then
        window.empty:Show()
    end
    -- First queue made while the profession window is open: show it.
    if ns.db.settings.dockQueueWindow and ns.Profession.IsOpen() and #ns.Queue.ListOwn() > 0 then
        BuildWindow()
        if not window:IsShown() then
            shownByDock = true
            Place()
            window:Show()
        end
    end
    Refresh()
end)

ns.OnMessage("PTF_INVENTORY_CHANGED", Refresh)
ns.OnMessage("PTF_REFRESH", Refresh)

-- The floating Where to get it keeps up to date with the queue
-- window closed too (Refresh covers it while that's open).
local function RefreshFloating()
    if (window and window:IsShown()) or not IsFloating() then
        return
    end
    UpdateSources()
end

ns.OnMessage("PTF_QUEUES_CHANGED", RefreshFloating)
ns.OnMessage("PTF_INVENTORY_CHANGED", RefreshFloating)
ns.OnMessage("PTF_REFRESH", RefreshFloating)

local function OnAuctionHouse(isOpen)
    auctionHouseOpen = isOpen
    if isOpen then
        floatClosed = false
    end
    if window and window:IsShown() then
        Refresh()
    else
        -- Shows it at the auction house; hides it when the AH closes
        -- with the queue window closed.
        UpdateSources()
    end
end

-- Ends a drag that started on the card before it moved into the
-- floating window (see ns.SetUpSourcesDrag).
local function EndFloatDrag()
    if floatDragging and floatWindow then
        floatWindow:StopMovingOrSizing()
        SaveFloatPosition()
    end
    floatDragging = false
end

followMouseUp = ns.On("GLOBAL_MOUSE_UP", EndFloatDrag) ~= false

ns.On("AUCTION_HOUSE_SHOW", function()
    OnAuctionHouse(true)
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    OnAuctionHouse(false)
end)
