local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Skin
-- When the Skin-it Forever library is installed, the chosen skin
-- recolours the queue window and the mail panel. "Default" is
-- Profession Toolkit's own look and is where every player
-- starts; the skin only changes when they pick one on the
-- Style page (or turn on "use this skin in all Forever addons").
-- ============================================================

local UI = ns.UI
local C = UI.COLORS

ns.Skin = {
    name = "Default",
    current = nil,
}

-- Profession Toolkit's own colours, kept to go back to Default.
local DEFAULT = {}
for role, color in pairs(C) do
    DEFAULT[role] = { color[1], color[2], color[3], color[4] }
end

-- Which SkinItForever colour each of our colour roles takes.
local TOKEN_FOR = {
    WINDOW = "windowBg",
    BORDER = "windowBorder",
    STRIP = "titleBg",
    CARD = "boxBg",
    CARD_BORDER = "boxBorder",
    CARD_STRIP = "boxTitleBg",
    BUTTON = "primaryBg",
    BUTTON_BORDER = "primaryBorder",
    BUTTON_OFF = "buttonBg",
    BUTTON_OFF_BORDER = "buttonBorder",
    ICON_BORDER = "iconFrame",
    BAR_BACK = "footerBg",
    GOLD = "sectionText",   -- the queue header arrow
    GREEN = "good",
    ORANGE = "warn",
    RED = "bad",
    GRAY = "mutedText",
    TEXT = "text",
    TITLE = "titleText",
    RECIPE = "recipeText",
    SECTION = "sectionText",
    DISABLED = "mutedText",
}

-- Profession Toolkit's own look, shaped like a skin, for the
-- Style page preview when "Default" is chosen.
local DEFAULT_LOOK_ROLES = {
    windowBg = "WINDOW", windowBorder = "BORDER", titleBg = "STRIP", titleLine = "BORDER",
    titleText = "TITLE", recipeText = "RECIPE", footerBg = "BAR_BACK", line = "CARD_BORDER",
    text = "TEXT", mutedText = "GRAY", sectionText = "SECTION", accent = "GOLD",
    countText = "GREEN", good = "GREEN", warn = "ORANGE", bad = "RED",
    tileBg = "CARD", tileBorder = "CARD_BORDER", tileActiveBg = "CARD_STRIP", tileActiveBorder = "GOLD",
    boxBg = "CARD", boxBorder = "CARD_BORDER", boxTitleBg = "CARD_STRIP", iconFrame = "ICON_BORDER",
}

function ns.Skin.DefaultLook()
    local colors = { tileBar = { 0, 0, 0, 0 } }
    for token, role in pairs(DEFAULT_LOOK_ROLES) do
        local color = DEFAULT[role]
        colors[token] = { color[1], color[2], color[3], color[4] or 1 }
    end
    return { isDefaultLook = true, gameButtons = true, colors = colors }
end

function ns.Skin.HasLibrary()
    return type(SkinItForever) == "table" and SkinItForever.Resolve ~= nil
end

-- Reads the skin in use and recolours everything.
function ns.Skin.Apply()
    local FS = SkinItForever
    local name, skin = "Default", nil
    if ns.Skin.HasLibrary() and ns.db then
        name, skin = FS:Resolve(ns.db.settings.skin or "Default")
    end
    ns.Skin.name = name
    ns.Skin.current = skin

    -- Update the colour tables in place: every part that reads
    -- them (now or at its next refresh) gets the new colours.
    for role, color in pairs(C) do
        local source = DEFAULT[role]
        local token = TOKEN_FOR[role]
        local skinned = skin and token and FS:GetColor(skin, token)
        if skinned then
            source = skinned
        end
        color[1] = source[1]
        color[2] = source[2]
        color[3] = source[3]
        color[4] = source[4]
    end

    UI.Repaint()
    ns.Fire("PTF_REFRESH")
end

ns.On("PLAYER_LOGIN", function()
    if ns.Skin.HasLibrary() then
        SkinItForever:RegisterAddon(
            addonName,
            "Profession Toolkit Forever",
            function()
                ns.Skin.Apply()
                if ns.RefreshStylePage then
                    ns.RefreshStylePage()
                end
            end,
            function(oldName, newName)
                if ns.db.settings.skin == oldName then
                    ns.db.settings.skin = newName
                end
            end
        )
    end
    ns.Skin.Apply()
end)
