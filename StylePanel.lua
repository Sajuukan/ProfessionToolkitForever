local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Style page
-- Options > AddOns > Profession Toolkit Forever > Style: pick a
-- skin, share it with the other Forever addons, open the skin
-- editor, and see a preview. Built by Options.lua at login.
-- ============================================================

local PlainText = ns.OptionsHelpers.PlainText
local CreateLogoHeader = ns.OptionsHelpers.CreateLogoHeader
local COLUMN_LEFT = ns.OptionsHelpers.COLUMN_LEFT
local CONTROL_X = ns.OptionsHelpers.CONTROL_X

-- ============================================================
-- Style page (Options > AddOns > Profession Toolkit Forever >
-- Style): pick a skin, share it with the other Forever addons,
-- open the skin editor.
-- ============================================================

local styleControls = {}

-- The skin this page shows: the shared one while "all Forever
-- addons" is on, otherwise Profession Toolkit's own choice.
local function ShownSkinName()
    local FS = SkinItForever
    if FS:IsUnified() then
        return FS:GetUnifiedSkin()
    end
    local own = ns.db.settings.skin or FS.DEFAULT
    if not FS:Exists(own) then
        return FS.DEFAULT
    end
    return own
end

local function ChooseSkin(
    name
)
    local FS = SkinItForever
    if FS:IsUnified() then
        FS:SetUnified(true, name)
    else
        ns.db.settings.skin = name
        ns.Skin.Apply()
        ns.RefreshStylePage()
    end
end

local function SkinText(
    name
)
    if name == SkinItForever.DEFAULT then
        -- Short, so it fits the dropdown box; the page text explains it.
        return L["Default (own look)"]
    end
    return name
end

local function GetSkinOptions()
    local options = {}
    for _, name in ipairs(SkinItForever:GetSkinNames()) do
        options[#options + 1] = { value = name, text = SkinText(name) }
    end
    return options
end

function ns.RefreshStylePage()
    if not styleControls.dropdown then
        return
    end
    local FS = SkinItForever
    local name = ShownSkinName()
    styleControls.dropdown:SetSelectedValue(name, SkinText(name))
    if styleControls.preview then
        styleControls.preview:SetLook(FS:GetSkin(name) or ns.Skin.DefaultLook())
    end
    styleControls.unify:SetChecked(FS:IsUnified())
end

function ns.BuildStylePanel(
    optionsPanel
)
    local stylePanel = CreateFrame("Frame")
    stylePanel.name = "Style"
    stylePanel.parent = optionsPanel.name

    CreateLogoHeader(stylePanel, "- " .. L["Style"])

    local description = PlainText(stylePanel, "GameFontHighlight", 580)
    description:SetPoint("TOPLEFT", stylePanel, "TOPLEFT", COLUMN_LEFT, -52)

    if not ns.Skin.HasLibrary() then
        description:SetText(L["STYLE_MISSING"])
        return stylePanel
    end
    local FS = SkinItForever
    description:SetText(L["STYLE_DESCRIPTION"])

    local label = PlainText(stylePanel, "GameFontNormal")
    label:SetPoint("TOPLEFT", description, "BOTTOMLEFT", 0, -26)
    label:SetText(L["Skin"])

    -- Same dropdown as Mailbox Forever's settings: the game's Options
    -- box with gold arrows to step through the skins.
    local dropdown = ns.UI:CreateDropdown(stylePanel, 320, GetSkinOptions, function(_, value)
        ChooseSkin(value)
    end)
    dropdown:SetPoint("LEFT", label, "LEFT", CONTROL_X - COLUMN_LEFT, 0)
    styleControls.dropdown = dropdown

    local unify = CreateFrame("CheckButton", nil, stylePanel, "UICheckButtonTemplate")
    unify:SetPoint("TOPLEFT", label, "BOTTOMLEFT", -4, -20)
    unify:SetScript("OnClick", function(self)
        if self:GetChecked() then
            -- The other addons take this page's skin.
            FS:SetUnified(true, ShownSkinName())
        else
            -- Keep this skin here; the others go back to their own.
            ns.db.settings.skin = FS:GetUnifiedSkin()
            FS:SetUnified(false)
        end
    end)
    styleControls.unify = unify
    local unifyLabel = PlainText(stylePanel, "GameFontHighlight", 560)
    unifyLabel:SetPoint("LEFT", unify, "RIGHT", 4, 0)
    unifyLabel:SetText(L["Use this skin in all Profession Toolkit addons"])

    local unifyNote = PlainText(stylePanel, "GameFontHighlightSmall", 560)
    unifyNote:SetPoint("TOPLEFT", unifyLabel, "BOTTOMLEFT", 0, -4)
    unifyNote:SetText(L["STYLE_UNIFY_NOTE"])

    local editButton = ns.UI.CreateButton(stylePanel, L["Edit skins..."], 140, function()
        FS:OpenEditor(ShownSkinName(), addonName)
    end)
    editButton:SetPoint("TOPLEFT", unify, "BOTTOMLEFT", 4, -34)

    local editNote = PlainText(stylePanel, "GameFontHighlightSmall", 420)
    editNote:SetPoint("LEFT", editButton, "RIGHT", 10, 0)
    editNote:SetText(L["Copy a skin, change its colours, or share it as text (/fskins)."])

    -- Preview: the game closes other windows while Settings is open,
    -- so the chosen skin is shown here on a small sample window.
    if FS.CreatePreview then
        local previewLabel = PlainText(stylePanel, "GameFontNormal")
        previewLabel:SetPoint("TOPLEFT", editButton, "BOTTOMLEFT", 0, -28)
        previewLabel:SetText(L["Preview"])
        local preview = FS:CreatePreview(stylePanel, "Profession Toolkit", addonName)
        preview:SetPoint("TOPLEFT", previewLabel, "BOTTOMLEFT", 0, -8)
        -- Click it to change the skin's colours in the skin editor.
        preview:SetClickToOpen(function()
            FS:OpenEditor(ShownSkinName(), addonName)
        end)
        styleControls.preview = preview
    end

    stylePanel:SetScript("OnShow", ns.RefreshStylePage)
    ns.RefreshStylePage()
    return stylePanel
end
