local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Options
-- A settings page in the game's Options window (AddOns tab).
-- The Style sub-page is in StylePanel.lua.
-- ============================================================

local CHECKBOXES = {
    { key = "dockQueueWindow", label = L["Show the queue window beside the profession window"] },
    { key = "trackRecipes", label = L["Track queued recipes (checks Track Recipe, unchecks it when done)"] },
    { key = "showMailPanels", label = L["Show other characters' queues on the Send Mail tab"] },
    { key = "showTooltip", label = L["Show queue needs and who has them in item tooltips"] },
    { key = "showMinimapButton", label = L["Show the minimap button"] },
    {
        key = "autoReplaceEnchant",
        label = L["Enchanting: Craft buttons also accept 'Replace enchant?'"],
        note = L["When the box is showing, pressing Craft All or a queue's Craft button replaces your existing enchant without asking. Useful when levelling Enchanting on your own gear."],
    },
}

local category
local optionsPanel
local stylePanel

-- Text on the game's Options pages keeps the game's colours
-- (ns.UI.CreateText would follow the skin).
local function PlainText(
    parent,
    fontTemplate,
    width
)
    local label = parent:CreateFontString(nil, "ARTWORK", fontTemplate or "GameFontHighlight")
    label:SetJustifyH("LEFT")
    if width then
        label:SetWidth(width)
        label:SetWordWrap(true)
    end
    return label
end

-- ============================================================
-- Page
-- ============================================================

-- Profession order: crafting, then gathering, then secondary.
local PROFESSION_GROUP = {
    [164] = 1, [165] = 1, [171] = 1, [197] = 1,  -- Blacksmithing, Leatherworking, Alchemy, Tailoring
    [202] = 1, [333] = 1, [755] = 1, [773] = 1,  -- Engineering, Enchanting, Jewelcrafting, Inscription
    [182] = 2, [186] = 2, [393] = 2,             -- Herbalism, Mining, Skinning
    [185] = 3, [356] = 3, [129] = 3, [794] = 3,  -- Cooking, Fishing, First Aid, Archaeology
}

local function SortedProfessions(record)
    local list = {}
    for professionID, professionName in pairs(record.professions) do
        list[#list + 1] = {
            name = professionName,
            group = PROFESSION_GROUP[professionID] or 2,
        }
    end
    table.sort(list, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        return a.name < b.name
    end)
    return list
end

local function CharacterSummary()
    local entries = {}
    for name, record in pairs(ns.db.characters) do
        local professions = SortedProfessions(record)
        local names = {}
        for index, profession in ipairs(professions) do
            names[index] = profession.name
        end
        entries[#entries + 1] = {
            name = name,
            group = professions[1] and professions[1].group or 4,
            professions = table.concat(names, ", "),
            seen = record.seen.bags and date("%b %d %H:%M", record.seen.bags) or L["never"],
        }
    end
    -- Characters with a crafting profession first, then by name.
    table.sort(entries, function(a, b)
        if a.group ~= b.group then
            return a.group < b.group
        end
        return a.name < b.name
    end)

    local lines = {}
    for _, entry in ipairs(entries) do
        lines[#lines + 1] = entry.name .. ns.UI.COLOR_DIM .. "  " .. entry.professions .. "  " .. string.format(L["(bags read %s)"], entry.seen) .. "|r"
    end
    if ns.Companions.HasSyndicator() then
        lines[#lines + 1] = " "
        lines[#lines + 1] = ns.UI.COLOR_DIM .. L["Syndicator is loaded: bags, bank and mail counts come from it."] .. "|r"
    end
    if ns.Companions.HasMailboxForever() then
        lines[#lines + 1] = " "
        lines[#lines + 1] = ns.UI.COLOR_DIM .. L["Mailbox Forever is loaded: its character list is used too."] .. "|r"
    end
    return table.concat(lines, "\n")
end

-- ============================================================
-- Logo header (same layout as Mailbox Forever's Options pages):
-- the logo centred at the top, an optional suffix such as
-- "- Style" after it, and a divider underneath.
-- ============================================================

-- Page columns, matching Mailbox Forever's Options pages.
local COLUMN_LEFT = 25
local CONTROL_X = 175

local LOGO = {
    path = "Interface\\AddOns\\ProfessionToolkitForever\\Media\\Logo",
    width = 0.668,         -- part of the 1024-wide image that holds the logo
    pixels = 1024,
}

local function CreateLogoHeader(
    panel,
    suffix
)
    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(LOGO.path)
    logo:SetTexCoord(0, LOGO.width, 0, 1)
    logo:SetSize(LOGO.pixels / 2 * LOGO.width, 32)

    local shift = 0
    if suffix then
        local suffixText = PlainText(panel, "GameFontNormalLarge")
        suffixText:SetPoint("LEFT", logo, "RIGHT", 6, 0)
        suffixText:SetText(suffix)
        shift = (suffixText:GetStringWidth() + 6) / 2
    end
    logo:SetPoint("TOP", panel, "TOP", -shift, -6)

    -- Same divider as Mailbox Forever's pages.
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    divider:SetVertexColor(1, 1, 1, 0.5)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -40)
    divider:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -40)
    return logo
end

-- ============================================================
-- Report a problem: a small window holding the GitHub Issues
-- address, selected and ready to copy (links can't be clicked
-- in game). Typing doesn't change it.
-- ============================================================

local ISSUES_URL = "https://github.com/Sajuukan/ProfessionToolkitForever/issues"

local reportDialog

local function BuildReportDialog()
    local dialog = CreateFrame("Frame", "ProfessionToolkitForeverReportDialog", UIParent, "BackdropTemplate")
    dialog:SetSize(420, 118)
    dialog:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    dialog:SetFrameStrata("FULLSCREEN_DIALOG")
    dialog:SetToplevel(true)
    dialog:EnableMouse(true)
    dialog:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    dialog:Hide()
    table.insert(UISpecialFrames, "ProfessionToolkitForeverReportDialog")

    local title = PlainText(dialog, "GameFontNormal")
    title:SetPoint("TOP", dialog, "TOP", 0, -18)
    title:SetText(L["Report a problem"])

    local hint = PlainText(dialog, "GameFontHighlightSmall")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
    hint:SetText(L["Press Ctrl+C to copy, then paste it into your browser."])

    local box = CreateFrame("EditBox", nil, dialog, "InputBoxTemplate")
    box:SetSize(360, 22)
    box:SetPoint("TOP", hint, "BOTTOM", 0, -10)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(ISSUES_URL)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
    end)
    box:SetScript("OnEscapePressed", function()
        dialog:Hide()
    end)
    box:SetScript("OnEnterPressed", function()
        dialog:Hide()
    end)

    local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -4, -4)

    dialog:SetScript("OnShow", function()
        box:SetText(ISSUES_URL)
        box:SetCursorPosition(0)
        box:SetFocus()
        box:HighlightText()
    end)
    dialog.box = box
    return dialog
end

function ns.ShowReportProblem()
    reportDialog = reportDialog or BuildReportDialog()
    reportDialog:Show()
end

local function BuildPanel()
    optionsPanel = CreateFrame("Frame")
    optionsPanel.name = "Profession Toolkit Forever"

    CreateLogoHeader(optionsPanel)

    -- Top right, beside the logo.
    local report = ns.UI.CreateButton(optionsPanel, L["Report a problem"], 130, function()
        ns.ShowReportProblem()
    end)
    report:SetPoint("TOPRIGHT", optionsPanel, "TOPRIGHT", -12, -9)

    local version = PlainText(optionsPanel, "GameFontDisableSmall")
    version:SetPoint("TOPRIGHT", optionsPanel, "TOPRIGHT", -COLUMN_LEFT, -46)
    version:SetText(string.format(L["Version %s"], ns.VERSION))

    local offsetY = -56
    for _, option in ipairs(CHECKBOXES) do
        local settingKey = option.key
        local checkbox = CreateFrame("CheckButton", nil, optionsPanel, "UICheckButtonTemplate")
        checkbox:SetPoint("TOPLEFT", optionsPanel, "TOPLEFT", COLUMN_LEFT - 4, offsetY)
        checkbox:SetChecked(ns.db.settings[settingKey] == true)
        checkbox:SetScript("OnClick", function(self)
            ns.db.settings[settingKey] = self:GetChecked() == true
            ns.Fire("PTF_SETTINGS_CHANGED")
            ns.Fire("PTF_QUEUES_CHANGED")
        end)

        local label = PlainText(optionsPanel, "GameFontHighlight")
        label:SetPoint("LEFT", checkbox, "RIGHT", 4, 0)
        label:SetText(option.label)
        offsetY = offsetY - 30

        if option.note then
            local note = PlainText(optionsPanel, "GameFontDisableSmall", 520)
            note:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
            note:SetText(option.note)
            offsetY = offsetY - 14
        end
    end

    -- Window scale: queue window and mail panel. Same slider and
    -- range as Bank-it Forever and Mailbox Forever.
    local slider = ns.UI:CreateSlider(optionsPanel, L["Window Scale"], 250, {
        minValue = 0.5,
        maxValue = 2,
        step = 0.05,
        format = "%.2f",
        onChange = function(value)
            ns.db.settings.scale = value
            ns.ApplyQueueWindowScale(value)
            ns.ApplyMailPanelScale(value)
        end,
    })
    slider:SetPoint("TOPLEFT", optionsPanel, "TOPLEFT", COLUMN_LEFT + 8, offsetY - 26)
    slider:SetDisplayValue(ns.db.settings.scale or 1)
    offsetY = offsetY - 66

    local clearTransit = ns.UI.CreateButton(optionsPanel, L["Clear mailed records"], 180, function()
        ns.Inventory.ClearAllTransit()
        ns.Print(L["cleared mailed records."])
    end)
    clearTransit:SetPoint("TOPLEFT", optionsPanel, "TOPLEFT", 20, offsetY - 10)

    local removeAll = ns.UI.CreateButton(optionsPanel, "Remove all queues", 160, function(self)
        if ns.RequestRemoveAll() then
            self:SetText(L["Remove all queues"])
        else
            self:SetText(L["Click again to confirm"])
        end
    end)
    removeAll:SetPoint("LEFT", clearTransit, "RIGHT", 10, 0)

    local header = optionsPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", clearTransit, "BOTTOMLEFT", -4, -24)
    header:SetText(L["Characters"])

    local summary = PlainText(optionsPanel, "GameFontHighlight", 600)
    summary:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -8)
    optionsPanel:SetScript("OnShow", function()
        removeAll:SetText(L["Remove all queues"])
        summary:SetText(CharacterSummary())
    end)
end

-- Shared with StylePanel.lua (the Style sub-page).
ns.OptionsHelpers = {
    PlainText = PlainText,
    CreateLogoHeader = CreateLogoHeader,
    COLUMN_LEFT = COLUMN_LEFT,
    CONTROL_X = CONTROL_X,
}

-- ============================================================
-- Registration
-- ============================================================

ns.On("PLAYER_LOGIN", function()
    BuildPanel()
    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(optionsPanel, optionsPanel.name)
        Settings.RegisterAddOnCategory(category)
        -- Style comes first under Profession Toolkit's page.
        stylePanel = ns.BuildStylePanel(optionsPanel)
        if Settings.RegisterCanvasLayoutSubcategory then
            Settings.RegisterCanvasLayoutSubcategory(category, stylePanel, stylePanel.name)
        end
    end
end)

function ns.OpenOptions()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    else
        ns.Print(L["the settings page is not available on this client."])
    end
end
