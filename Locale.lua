local addonName, ns = ...

-- ============================================================
-- Profession Toolkit Forever - Locale
-- Text the player reads, with English as the default and the
-- fallback. Same system as Mailbox Forever and Bank-it Forever.
--
-- How it works:
--   Code writes  L["Gather"]  instead of  "Gather".
--   If a translation exists for the client's language, L returns
--   it. If not, L returns the English text itself, so nothing is
--   ever blank.
--
-- Most keys ARE the English text. Long paragraphs use short keys
-- (below) with their English text here.
--
-- Text with values uses string.format placeholders, e.g.
--   string.format(L["queued %s x%d."], recipeName, crafts)
-- A translation may reorder them with %1$s / %2$d.
--
-- NOT translated (saved data and commands must stay stable):
--   /ptf command words, saved setting keys, debug messages,
--   skin names (they are saved as the player's choice).
--
-- Adding a translation later:
--   1. Create Locales\deDE.lua (use the client's GetLocale() code):
--        local addonName, ns = ...
--        if ns.LOCALE ~= "deDE" then return end
--        local L = ns.L
--        L["Gather"] = "Sammeln"
--   2. Add it to ProfessionToolkitForever.toc directly after
--      Locale.lua.
--   Only translate what you want; everything else stays English.
-- ============================================================

ns.LOCALE = (GetLocale and GetLocale()) or "enUS"

local L = setmetatable({}, {
    __index = function(_, key)
        return key
    end,
})

ns.L = L

-- ------------------------------------------------------------
-- Long text (short keys)
-- ------------------------------------------------------------

L["STYLE_DESCRIPTION"] =
    "Choose how the queue window and the mail panel look. Default is Profession Toolkit's own look. " ..
    "Mailbox Forever and Bank-it Forever each have a Style page of their own."

L["STYLE_MISSING"] =
    "Skins need Skin-it Forever. The CurseForge app installs it for you; if you install by hand, " ..
    "put the SkinItForever folder in your AddOns folder next to ProfessionToolkitForever, then restart the game."

L["STYLE_UNIFY_NOTE"] =
    "Mailbox Forever and Bank-it Forever switch to it too. Turn it off and they go back to their own skins."

L["CONFIRM_REMOVE_ALL"] =
    "this removes ALL queues on every character. Do it again within %d seconds to confirm."

L["MAIL_FULL"] =
    "the mail is full (%d items). Click Send, then Mail-it again for the rest."
