local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Mail
-- On the Send Mail tab, a panel lists other characters' queues.
-- Each queue shows what its creator still needs and what this
-- character can send. Mail-it fills in the recipient and the
-- subject and attaches exact amounts; you click Send.
-- Exact amounts: a stack is split into a free bag slot first,
-- then attached once it settles (proven on build 71309).
-- ============================================================

local CARD_WIDTH = 400
local PANEL_WIDTH = CARD_WIDTH + 24
local BAR_WIDTH = 22
local PANEL_HEIGHT = 440
local ROW_HEIGHT = 22
local UI = ns.UI
local C = UI.COLORS

local panel
local cardPool
local crafterPool

-- ============================================================
-- Attaching
-- ============================================================

local function FindFreeAttachmentSlot()
    for slot = 1, (ATTACHMENTS_MAX_SEND or 12) do
        if not GetSendMailItem(slot) then
            return slot
        end
    end
    return nil
end

-- Each pass makes one stack of exactly what is left to send (up to
-- a full stack) and attaches it, so every attachment is as full as
-- possible (postage is charged per attachment):
--   a stack of the exact size        -> attach it
--   largest stack bigger than needed -> split the needed amount off
--   largest stack smaller than that  -> top it up from another stack
--   only one stack, and it is short  -> attach what there is
local function MailStep(
    itemID,
    amount
)
    local remaining = amount
    local attachedSlots = {}

    local function Attach(stack)
        local slot = FindFreeAttachmentSlot()
        if not slot then
            return false, string.format(L["MAIL_FULL"], ATTACHMENTS_MAX_SEND or 12)
        end
        ClearCursor()
        C_Container.PickupContainerItem(stack.bag, stack.slot)
        ClickSendMailItemButton(slot)
        if GetCursorInfo() then
            ClearCursor()
        end
        local _, attachedID, _, attachedCount = GetSendMailItem(slot)
        if attachedID ~= itemID then
            return false, string.format(L["stopped (could not attach %s)."], UI.ItemName(itemID))
        end
        -- An attached item may stay in its bag slot until sent.
        if C_Container.GetContainerItemInfo(stack.bag, stack.slot) then
            attachedSlots[stack.bag .. ":" .. stack.slot] = true
        end
        remaining = remaining - (attachedCount or stack.count)
        return "again"
    end

    return function()
        if remaining <= 0 then
            return "done"
        end
        local bagIDs = ns.Inventory.GetBagIDs()
        local stacks = {}
        for _, stack in ipairs(ns.Mover.FindStacks(bagIDs, itemID)) do
            if not attachedSlots[stack.bag .. ":" .. stack.slot] then
                stacks[#stacks + 1] = stack
            end
        end
        if #stacks == 0 then
            ns.Print(string.format(L["only %d of %d %s were in your bags."], amount - remaining, amount, UI.ItemName(itemID)))
            return "done"
        end

        local maxStack = ns.Mover.GetMaxStack(itemID, stacks[1].bag, stacks[1].slot)
        local target = maxStack and math.min(remaining, maxStack) or remaining
        for _, stack in ipairs(stacks) do
            if stack.count == target then
                return Attach(stack)
            end
        end

        local largest = stacks[1]
        if largest.count > target then
            return ns.Mover.MoveToEmptySlot(largest, target, itemID, bagIDs)
        end
        if stacks[2] then
            local topUp = math.min(stacks[2].count, target - largest.count)
            return ns.Mover.MergeInto(stacks[2], topUp, largest, itemID)
        end
        return Attach(largest)
    end
end

local function StartMailIt(queueID)
    local queue = ns.db.queues[queueID]
    if not queue then
        return
    end
    local status = ns.Queue.EvaluateCreator(queue.creator)
    local contribution = ns.Queue.GetContribution(queue, status)

    local steps = {}
    for _, item in ipairs(contribution) do
        if item.send > 0 then
            steps[#steps + 1] = MailStep(item.itemID, item.send)
        end
    end
    if #steps == 0 then
        ns.Print(string.format(L["nothing in your bags to send for %s."], queue.recipeName))
        return
    end

    SendMailNameEditBox:SetText(queue.creator)
    SendMailSubjectEditBox:SetText(queue.recipeName)

    ns.Mover.Start(L["Mail-it"], steps, {
        isValid = function()
            return SendMailFrame:IsShown()
        end,
        doneMessage = string.format(L["attached for %s. Check the mail and click Send."], queue.creator),
    })
end

-- One mail for all of a crafter's queues: the totals, in full stacks.
local function StartMailAll(creator)
    local status = ns.Queue.EvaluateCreator(creator)
    local contribution, queuesNeeding = ns.Queue.GetCreatorContribution(creator, status)
    local steps = {}
    for _, item in ipairs(contribution) do
        if item.send > 0 then
            steps[#steps + 1] = MailStep(item.itemID, item.send)
        end
    end
    if #steps == 0 then
        ns.Print(string.format(L["nothing in your bags to send for %s."], creator))
        return
    end

    SendMailNameEditBox:SetText(creator)
    SendMailSubjectEditBox:SetText(string.format(L["Profession Toolkit: %d recipes"], queuesNeeding))

    ns.Mover.Start(L["Mail-it"], steps, {
        isValid = function()
            return SendMailFrame:IsShown()
        end,
        doneMessage = string.format(L["attached for %s. Check the mail and click Send."], creator),
    })
end

-- How many attachments (stacks) sending these amounts takes.
local function CountStacks(contribution)
    local stacks = 0
    for _, item in ipairs(contribution) do
        if item.send > 0 then
            local maxStack = ns.Mover.GetMaxStack(item.itemID) or item.send
            stacks = stacks + math.ceil(item.send / math.max(maxStack, 1))
        end
    end
    return stacks
end

-- ============================================================
-- Cards (same look as the queue window)
-- ============================================================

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
    return row
end

local function BuildCard(content)
    local card = CreateFrame("Frame", nil, content, "BackdropTemplate")
    card:SetWidth(CARD_WIDTH)
    UI.ApplyBackdrop(card, C.CARD, C.CARD_BORDER)

    local header = UI.CreateCardHeader(card, false)
    header.text:SetPoint("LEFT", header, "LEFT", 10, 0)
    card.header = header

    card.icon = UI.CreateIcon(card, 38)
    card.icon:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 8, -9)
    UI.SetItemTooltip(card.icon, function()
        local queue = ns.db.queues[card.queueID]
        return queue and queue.outputItemID
    end)

    card.name = UI.CreateText(card, "GameFontNormalLarge", CARD_WIDTH - 70)
    UI.SetTextRole(card.name, C.RECIPE)
    card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 8, -2)
    card.name:SetWordWrap(false)
    card.forText = UI.CreateText(card, "GameFontHighlightSmall", CARD_WIDTH - 70)
    card.forText:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -4)
    UI.SetTextRole(card.forText, C.GRAY)

    card.rows = {}
    card.mailButton = UI.CreateStyledButton(card, L["Mail-it"], 80, 22, function()
        StartMailIt(card.queueID)
    end)
    UI.SkinnableButton(card.mailButton, "primary")
    card.status = UI.CreateText(card, "GameFontHighlight", CARD_WIDTH - 110)
    return card
end

local function FillCard(
    card,
    queue,
    creatorStatus
)
    card.queueID = queue.id
    card.header.text:SetText(string.format(L["Queue · %s"], tostring(queue.professionName or L["Profession"])))
    ns.Queue.EnsureArt(queue)
    card.icon.texture:SetTexture(queue.icon or UI.ItemIcon(queue.outputItemID))
    card.name:SetText(queue.recipeName .. " x" .. (queue.count - queue.crafted))
    card.forText:SetText(string.format(L["for %s"], queue.creator))

    local entry = creatorStatus[queue.id]
    local ready = entry and entry.state ~= "missing"
    local contribution = ready and {} or ns.Queue.GetContribution(queue, creatorStatus)

    local sending = {}
    for index, item in ipairs(contribution) do
        local row = card.rows[index]
        if not row then
            row = BuildReagentRow(card)
            card.rows[index] = row
        end
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(83 + (index - 1) * ROW_HEIGHT))
        row.itemID = item.itemID
        row.icon.texture:SetTexture(UI.ItemIcon(item.itemID))
        row.name:SetText(UI.ItemName(item.itemID) .. " " .. UI.Code(C.GRAY) .. string.format(L["needs %d"], item.missing) .. "|r")
        -- Where else this character has it: bank and mailbox (this row only
        -- shows at the mailbox, so the mailbox count is current).
        local text = string.format(L["you have %d"], item.inBags)
        local elsewhere = {}
        if item.inBank > 0 then
            elsewhere[#elsewhere + 1] = string.format(L["+%d bank"], item.inBank)
        end
        if (item.inMail or 0) > 0 then
            elsewhere[#elsewhere + 1] = string.format(L["+%d mail"], item.inMail)
        end
        if #elsewhere > 0 then
            text = text .. " (" .. table.concat(elsewhere, ", ") .. ")"
        end
        row.amount:SetText(text)
        UI.SetTextRole(row.amount, item.send > 0 and C.GREEN or C.GRAY)
        if item.send > 0 then
            sending[#sending + 1] = item.send .. " " .. UI.ItemName(item.itemID)
        end
    end
    for index = #contribution + 1, #card.rows do
        card.rows[index]:Hide()
    end

    local buttonTop = 83 + #contribution * ROW_HEIGHT + 4
    card.status:ClearAllPoints()
    if ready then
        card.mailButton:Hide()
        card.status:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(buttonTop + 4))
        card.status:SetText(L["Ready to craft - nothing to send"])
        UI.SetTextRole(card.status, C.GREEN)
    else
        card.mailButton:Show()
        card.mailButton:ClearAllPoints()
        card.mailButton:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -buttonTop)
        card.status:SetPoint("LEFT", card.mailButton, "RIGHT", 10, 0)
        if #sending > 0 then
            card.status:SetText(string.format(L["Sends %s"], table.concat(sending, ", ")))
            UI.SetTextRole(card.status, C.GREEN)
            if ns.Mover.IsBusy() then
                card.mailButton:Disable()
            else
                card.mailButton:Enable()
            end
        else
            card.status:SetText(L["Nothing to send from your bags"])
            UI.SetTextRole(card.status, C.GRAY)
            card.mailButton:Disable()
        end
    end
    local height = buttonTop + 22 + 10
    card:SetHeight(height)
    return height
end

-- ============================================================
-- "All queues" card: one per crafter with two or more queues that
-- still need something, above that crafter's own cards.
-- ============================================================

local function BuildCrafterCard(content)
    local card = CreateFrame("Frame", nil, content, "BackdropTemplate")
    card:SetWidth(CARD_WIDTH)
    UI.ApplyBackdrop(card, C.CARD, C.CARD_BORDER)

    local header = UI.CreateCardHeader(card, false)
    header.text:SetPoint("LEFT", header, "LEFT", 10, 0)
    card.header = header

    card.recipes = UI.CreateText(card, "GameFontHighlightSmall", CARD_WIDTH - 20)
    card.recipes:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -8)
    card.recipes:SetWordWrap(false)
    UI.SetTextRole(card.recipes, C.GRAY)

    card.rows = {}
    card.mailButton = UI.CreateStyledButton(card, L["Mail-it"], 80, 22, function()
        StartMailAll(card.creator)
    end)
    UI.SkinnableButton(card.mailButton, "primary")
    card.status = UI.CreateText(card, "GameFontHighlight", CARD_WIDTH - 110)
    return card
end

local function FillCrafterCard(
    card,
    creator,
    creatorStatus,
    contribution,
    queuesNeeding
)
    card.creator = creator
    card.header.text:SetText(string.format(L["All queues · for %s"], creator))

    local names = {}
    for _, queue in ipairs(ns.Queue.List(function(q) return q.creator == creator end)) do
        local entry = creatorStatus[queue.id]
        if entry and entry.state == "missing" then
            names[#names + 1] = queue.recipeName
        end
    end
    card.recipes:SetText(string.format(L["%d recipes · %s"], queuesNeeding, table.concat(names, ", ")))

    local top = 26 + 8 + 14 + 8
    local sending = {}
    for index, item in ipairs(contribution) do
        local row = card.rows[index]
        if not row then
            row = BuildReagentRow(card)
            card.rows[index] = row
        end
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -(top + (index - 1) * ROW_HEIGHT))
        row.itemID = item.itemID
        row.icon.texture:SetTexture(UI.ItemIcon(item.itemID))
        row.name:SetText(UI.ItemName(item.itemID) .. " " .. UI.Code(C.GRAY) .. string.format(L["needs %d"], item.missing) .. "|r")
        local text = string.format(L["you have %d"], item.inBags)
        local elsewhere = {}
        if item.inBank > 0 then
            elsewhere[#elsewhere + 1] = string.format(L["+%d bank"], item.inBank)
        end
        if (item.inMail or 0) > 0 then
            elsewhere[#elsewhere + 1] = string.format(L["+%d mail"], item.inMail)
        end
        if #elsewhere > 0 then
            text = text .. " (" .. table.concat(elsewhere, ", ") .. ")"
        end
        row.amount:SetText(text)
        UI.SetTextRole(row.amount, item.send > 0 and C.GREEN or C.GRAY)
        if item.send > 0 then
            sending[#sending + 1] = item.send .. " " .. UI.ItemName(item.itemID)
        end
    end
    for index = #contribution + 1, #card.rows do
        card.rows[index]:Hide()
    end

    local buttonTop = top + #contribution * ROW_HEIGHT + 4
    card.mailButton:ClearAllPoints()
    card.mailButton:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -buttonTop)
    card.status:ClearAllPoints()
    card.status:SetPoint("LEFT", card.mailButton, "RIGHT", 10, 0)
    if #sending > 0 then
        local stacks = CountStacks(contribution)
        local text = string.format(L["Sends %s"], table.concat(sending, ", ")) .. " "
            .. string.format(stacks == 1 and L["(%d stack)"] or L["(%d stacks)"], stacks)
        if stacks > (ATTACHMENTS_MAX_SEND or 12) then
            text = text .. " - " .. L["more than one mail"]
        end
        card.status:SetText(text)
        UI.SetTextRole(card.status, C.GREEN)
        if ns.Mover.IsBusy() then
            card.mailButton:Disable()
        else
            card.mailButton:Enable()
        end
    else
        card.status:SetText(L["Nothing to send from your bags"])
        UI.SetTextRole(card.status, C.GRAY)
        card.mailButton:Disable()
    end
    local height = buttonTop + 22 + 10
    card:SetHeight(height)
    return height
end

-- ============================================================
-- Panel
-- ============================================================

local function Refresh()
    if not panel or not panel:IsShown() then
        return
    end
    cardPool:Reset()
    crafterPool:Reset()

    -- Each crafter's queues together, in the order they were first queued.
    local creators = {}
    local queuesBy = {}
    for _, queue in ipairs(ns.Queue.ListOthers()) do
        if not queuesBy[queue.creator] then
            queuesBy[queue.creator] = {}
            creators[#creators + 1] = queue.creator
        end
        table.insert(queuesBy[queue.creator], queue)
    end
    local ordered = {}
    for _, creator in ipairs(creators) do
        ordered[#ordered + 1] = { crafter = creator }
        for _, queue in ipairs(queuesBy[creator]) do
            ordered[#ordered + 1] = { queue = queue }
        end
    end

    local statusByCreator = {}
    local offset = 0
    local canSend = 0
    for _, slot in ipairs(ordered) do
        if slot.crafter then
            local creator = slot.crafter
            local creatorStatus = statusByCreator[creator] or ns.Queue.EvaluateCreator(creator)
            statusByCreator[creator] = creatorStatus
            local contribution, queuesNeeding = ns.Queue.GetCreatorContribution(creator, creatorStatus)
            if queuesNeeding >= 2 then
                local card = crafterPool:Acquire()
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
                offset = offset + FillCrafterCard(card, creator, creatorStatus, contribution, queuesNeeding) + 10
            end
        else
            local queue = slot.queue
            local creatorStatus = statusByCreator[queue.creator]
            if not creatorStatus then
                creatorStatus = ns.Queue.EvaluateCreator(queue.creator)
                statusByCreator[queue.creator] = creatorStatus
            end
            local card = cardPool:Acquire()
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
            offset = offset + FillCard(card, queue, creatorStatus) + 10
            for _, item in ipairs(ns.Queue.GetContribution(queue, creatorStatus)) do
                if item.send > 0 then
                    canSend = canSend + 1
                    break
                end
            end
        end
    end
    local contentHeight = math.max(offset - 10, 1)
    panel.content:SetHeight(contentHeight)
    UI.UpdateScrollBar(panel.scroll, contentHeight)
    -- Wider only while the scrollbar is needed.
    local needsBar = contentHeight > panel.scroll:GetHeight() + 1
    panel:SetWidth(PANEL_WIDTH + (needsBar and BAR_WIDTH or 0))
    panel.summary:SetText(string.format(L["Other characters' queues · you can send for %s"], UI.Code(C.GREEN) .. canSend .. "|r"))
end

local function BuildPanel()
    if panel or not MailFrame then
        return
    end
    panel = UI.CreateStyledWindow("ProfessionToolkitForeverMailPanel", MailFrame, PANEL_WIDTH, PANEL_HEIGHT, L["Profession Toolkit · Mail"])
    panel:Hide()

    local summary = UI.CreateText(panel, "GameFontHighlight", PANEL_WIDTH - 28)
    summary:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -40)
    panel.summary = summary

    local divider = panel:CreateTexture(nil, "ARTWORK")
    UI.SetTextureRole(divider, C.CARD_BORDER, "color")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -63)
    divider:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -63)

    local scroll, content = UI.CreateScrollArea(panel, CARD_WIDTH, PANEL_HEIGHT - 86)
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -74)
    panel.scroll = scroll
    panel.content = content
    cardPool = UI.CreateRowPool(content, BuildCard)
    crafterPool = UI.CreateRowPool(content, BuildCrafterCard)

    panel:SetScript("OnShow", Refresh)
    panel:SetScale(ns.db.settings.scale or 1)
end

-- Dock beside Mailbox Forever's window when it is showing,
-- otherwise beside the mailbox itself.
local function PlacePanel()
    if not panel then
        return
    end
    panel:ClearAllPoints()
    -- Gap in the panel's own (scaled) units: divided by its scale so it
    -- stays the same on screen.
    local gap = 4 / (panel:GetScale() or 1)
    local mailboxForever = MailboxForeverFrame
    if mailboxForever and mailboxForever.IsShown and mailboxForever:IsShown() then
        panel:SetPoint("TOPLEFT", mailboxForever, "TOPRIGHT", gap, 0)
    else
        panel:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", gap, 0)
    end
end

function ns.ApplyMailPanelScale(newScale)
    if panel then
        panel:SetScale(newScale)
        if panel:IsShown() then
            PlacePanel()
        end
    end
end

local function UpdateVisibility()
    if not SendMailFrame or not SendMailFrame:IsShown() then
        if panel then
            panel:Hide()
        end
        return
    end
    if not ns.db.settings.showMailPanels or #ns.Queue.ListOthers() == 0 then
        if panel then
            panel:Hide()
        end
        return
    end
    BuildPanel()
    PlacePanel()
    panel:Show()
    Refresh()
end

-- ============================================================
-- Events
-- ============================================================

ns.On("PLAYER_LOGIN", function()
    if SendMailFrame then
        SendMailFrame:HookScript("OnShow", UpdateVisibility)
        SendMailFrame:HookScript("OnHide", UpdateVisibility)
    end
    -- Read-only: follow Mailbox Forever's window as it opens and closes.
    local mailboxForever = MailboxForeverFrame
    if mailboxForever and mailboxForever.HookScript then
        mailboxForever:HookScript("OnShow", PlacePanel)
        mailboxForever:HookScript("OnHide", PlacePanel)
    end
end)

ns.OnMessage("PTF_MAIL_CLOSED", function()
    ns.Mover.Stop()
    UpdateVisibility()
end)

ns.OnMessage("PTF_QUEUES_CHANGED", UpdateVisibility)
ns.OnMessage("PTF_INVENTORY_CHANGED", Refresh)
ns.OnMessage("PTF_MOVER_CHANGED", Refresh)
ns.OnMessage("PTF_REFRESH", Refresh)
ns.On("MAIL_SEND_INFO_UPDATE", Refresh)
