"""
Offline checks for the Profession Toolkit addons, run before every install
and by GitHub before every release.

Loads ForeverCategories, SkinItForever, Profession Toolkit Forever, Mailbox
Forever and Bank-it Forever together in Lua 5.1 (lupa) with game stubs, then
runs a fixed checklist. Prints PASS/FAIL per check and exits non-zero on any
failure.

    python3 -I run_all.py [addons folder]

The addons folder holds the five addon folders side by side (as in
Interface/AddOns, or as GitHub checks them out). Without it, the working
copies in /home/claude are used.
"""

import glob
import hashlib
import os
import re
import sys

from lupa import lua51

HERE = os.path.dirname(os.path.abspath(__file__))
ADDONS = [
    "ForeverCategories",
    "SkinItForever",
    "ProfessionToolkitForever",
    "MailboxForever",
    "BankItForever",
]

if len(sys.argv) > 1:
    FOLDERS = {a: os.path.join(sys.argv[1], a) for a in ADDONS}
else:
    HOME = "/home/claude"
    FOLDERS = {
        "ForeverCategories": HOME + "/src/fc/ForeverCategories",
        "SkinItForever": HOME + "/SkinItForever",
        "ProfessionToolkitForever": HOME + "/ProfessionToolkitForever",
        "MailboxForever": HOME + "/src/mbf/MailboxForever",
        "BankItForever": HOME + "/src/bif/BankItForever",
    }


def addon_lua(folder, recursive=True):
    """The addon's own Lua files: the tests and tools folders are not part of it."""
    pattern = folder + ("/**/*.lua" if recursive else "/*.lua")
    return [
        p for p in sorted(glob.glob(pattern, recursive=recursive))
        if "/tests/" not in p and "/tools/" not in p
    ]


SKINS = ["Blizzard", "Forever Dark", "Gilded Night", "Flat", "Parchment", "Graphite", "Default"]

results = []


def check(name, ok, detail=""):
    results.append(ok)
    print(("PASS " if ok else "FAIL ") + name + (("  - " + str(detail)) if detail and not ok else ""))


# ------------------------------------------------------------------
# 1. Syntax (Lua 5.1)
# ------------------------------------------------------------------
rt = lua51.LuaRuntime()
compile_check = rt.eval('function(s, n) local f, e = loadstring(s, n); return e or "ok" end')
bad = []
for addon, folder in FOLDERS.items():
    for path in addon_lua(folder):
        result = compile_check(open(path, encoding="utf-8").read(), path)
        if result != "ok":
            bad.append(result)
check("syntax: every Lua file compiles under Lua 5.1", not bad, bad[:3])

# ------------------------------------------------------------------
# 2. Lua 5.1 / Forever rules (cheap text checks)
# ------------------------------------------------------------------
rule_hits = []
for addon, folder in FOLDERS.items():
    if addon == "ForeverCategories":
        continue
    for path in addon_lua(folder):
        text = open(path, encoding="utf-8").read()
        first = next((l for l in text.splitlines() if l.strip() and not l.strip().startswith("--")), "")
        if not first.startswith("local addonName, ns = ..."):
            rule_hits.append(path + ": first line is not 'local addonName, ns = ...'")
        for pattern, why in [(r"\bgoto\b", "goto"), (r"StaticPopupDialogs\s*\[", "writes StaticPopupDialogs"),
                             (r"(?<![\w.:])GetItemInfo\(", "global GetItemInfo"), (r"(?<![\w.:])GetSpellInfo\(", "global GetSpellInfo"),
                             (r"\bloadfile\(|\bdofile\(|\brequire\(", "file loading")]:
            for m in re.finditer(pattern, text):
                line = text[: m.start()].count("\n") + 1
                code = text.splitlines()[line - 1]
                if "C_Item." in code or "C_Spell." in code or code.strip().startswith("--"):
                    continue
                # A file-local stand-in (local GetItemInfo = C_Item.GetItemInfo ...) is fine.
                name = why.split()[-1]
                if re.search(r"local\s+" + name + r"\s*=", text):
                    continue
                rule_hits.append("%s:%d: %s" % (path, line, why))
check("rules: Forever addon rules (first line, no goto, no blocked globals)", not rule_hits, rule_hits[:5])

# ------------------------------------------------------------------
# 3. Shared dropdown copies are identical
# ------------------------------------------------------------------
def dropdown_body(path):
    text = open(path, encoding="utf-8").read()
    start = text.index("function ", text.index(":CreateDropdown(") - 40)
    body = text[start:]
    body = re.sub(r"function [\w.]+:CreateDropdown\(", "function X:CreateDropdown(", body)
    return hashlib.md5(body.encode()).hexdigest()

hashes = {
    "Toolkit": dropdown_body(FOLDERS["ProfessionToolkitForever"] + "/UIHelpers.lua"),
    "Bank-it": dropdown_body(FOLDERS["BankItForever"] + "/UIHelpers.lua"),
}
mbf = open(FOLDERS["MailboxForever"] + "/UI/UIHelpers.lua", encoding="utf-8").read()
# Mailbox Forever's copy is the original, in the middle of its file:
# compare from the shared version line to the end of the function.
def version_line(text):
    m = re.search(r"-- Forever dropdown version: ([\d.]+)", text)
    return m.group(1) if m else None
versions = {
    "Toolkit": version_line(open(FOLDERS["ProfessionToolkitForever"] + "/UIHelpers.lua").read()),
    "Mailbox": version_line(mbf),
    "Bank-it": version_line(open(FOLDERS["BankItForever"] + "/UIHelpers.lua").read()),
}
check("dropdown: all three copies carry the same version line", len(set(versions.values())) == 1 and None not in versions.values(), versions)
check("dropdown: Toolkit and Bank-it copies are identical", hashes["Toolkit"] == hashes["Bank-it"], hashes)

# ------------------------------------------------------------------
# 4. Load everything
# ------------------------------------------------------------------
rt.execute(open(os.path.join(HERE, "stubs.lua")).read())
rt.execute('''
CreateFont = function(name) local f = {}; function f:SetFontObject() end; function f:SetTextColor() end; function f:SetShadowOffset() end; _G[name] = f; return f end
GameFontNormal = GameFontNormal or {}; GameFontNormalLarge = {}; GameFontHighlightLarge = {}; GameFontHighlight = {}
SlashCmdList = SlashCmdList or {}
UISpecialFrames = UISpecialFrames or {}
tinsert = table.insert
GetLocale = function() return "enUS" end
UnitClass = function() return "Warrior", "WARRIOR", 1 end
UnitLevel = UnitLevel or function() return 60 end
GetRealmName = GetRealmName or function() return "Realm" end
SendMailFrame = CreateFrame("Frame", "SendMailFrame", UIParent)
SUBS = {}
Settings = {
  RegisterCanvasLayoutCategory = function(f, n) return { GetID = function() return 1 end, name = n } end,
  RegisterAddOnCategory = function() end,
  OpenToCategory = function() end,
  RegisterCanvasLayoutSubcategory = function(c, f, n) table.insert(SUBS, (c.name or "?") .. " > " .. n); return { GetID = function() return 2 end } end,
}
ColorPickerFrame = { SetupColorPickerAndShow = function(self, info) PICKER = info end,
  GetColorRGB = function() return 0.1, 0.2, 0.3 end, GetColorAlpha = function() return 1 end }
''')

namespaces = {}


def load(addon):
    folder = FOLDERS[addon]
    ns = rt.eval("{}")
    toc = [l.strip().replace("\\", "/") for l in open("%s/%s.toc" % (folder, addon)) if l.strip().endswith(".lua")]
    for f in toc:
        chunk = rt.eval("function(p) local c, e = loadfile(p); if not c then return e end; return c end")(folder + "/" + f)
        if isinstance(chunk, str):
            raise RuntimeError(chunk)
        chunk(addon, ns)
    namespaces[addon] = ns
    return ns


load_errors = []
for addon in FOLDERS:
    try:
        load(addon)
        rt.execute('FireEvent("ADDON_LOADED", "%s")' % addon)
    except Exception as e:
        load_errors.append("%s: %s" % (addon, str(e).splitlines()[0]))
try:
    rt.execute('PLAYER = {"Crafter", "Two"}; FireEvent("PLAYER_LOGIN")')
except Exception as e:
    load_errors.append("PLAYER_LOGIN: " + str(e).splitlines()[0])
check("load: all five folders load and start", not load_errors, load_errors)
if load_errors:
    sys.exit(1)

FS = rt.eval("SkinItForever")
PTF = namespaces["ProfessionToolkitForever"]
BIF = namespaces["BankItForever"]
MF = rt.eval("MailboxForever")

# ------------------------------------------------------------------
# 5. Options pages
# ------------------------------------------------------------------
subs = list(rt.eval("SUBS").values())
check("options: Toolkit has a Style page", any(s.endswith("> Style") for s in subs) , subs)
mbf_subs = [s for s in subs if s.startswith("Mailbox")]
bif_subs = [s for s in subs if s.startswith("Bank")]
check("options: Mailbox lists Style before Help & Overrides", [s.split(" > ")[1] for s in mbf_subs][:2] == ["Style", rt.eval('MailboxForever.L["Help & Overrides"]')], mbf_subs)
check("options: Bank-it lists Style before Help & Overrides", [s.split(" > ")[1] for s in bif_subs][:2] == ["Style", rt.eval('function(ns) return ns.L["Help & Overrides"] end')(BIF)], bif_subs)

# ------------------------------------------------------------------
# 6. Windows build
# ------------------------------------------------------------------
errs = []
try:
    PTF.Queue.Add(2165, 3)
    rt.execute('FireEvent("BAG_UPDATE_DELAYED")')
    if PTF.ToggleQueueWindow:
        PTF.ToggleQueueWindow()
    rt.execute("MailboxForever:CreateMailUI()")
except Exception as e:
    errs.append(str(e).splitlines()[0])
check("windows: Toolkit queue window, Mailbox window and Bank-it window build",
      not errs and MF.MailFrame is not None and BIF.MainFrame is not None, errs)

# ------------------------------------------------------------------
# 7. Every skin on every addon
# ------------------------------------------------------------------
set_skin = rt.eval('''function(ptf, bif, name)
  ptf.db.settings.skin = name; ptf.Skin.Apply()
  MailboxForeverDB.Settings.Skin = name; MailboxForever.Skin:Apply()
  bif.db.skin = name; bif.Skin.Apply()
  return ptf.Skin.name .. "|" .. MailboxForever.Skin.name .. "|" .. bif.Skin.name
end''')
skin_errs = []
for name in SKINS:
    try:
        got = set_skin(PTF, BIF, name)
        if got != "|".join([name] * 3):
            skin_errs.append("%s -> %s" % (name, got))
    except Exception as e:
        skin_errs.append("%s: %s" % (name, str(e).splitlines()[0]))
check("skins: all seven looks apply to all three addons", not skin_errs, skin_errs)

white_tex = rt.eval('''function()
  local f = MailboxForever.MailFrame
  local t = {}
  f.Background.SetTexture = function(self, x) t.last = x end
  MailboxForeverDB.Settings.Skin = "Graphite"; MailboxForever.Skin:Apply()
  local skinned = t.last
  MailboxForeverDB.Settings.Skin = "Default"; MailboxForever.Skin:Apply()
  return tostring(skinned) .. "|" .. tostring(t.last)
end''')().split("|")
check("skins: Mailbox panels use plain white under a skin, tooltip texture in Default",
      "WHITE8X8" in white_tex[0] and "Tooltip" in white_tex[1], white_tex)

art = rt.eval('''function(bif)
  bif.db.skin = "Flat"; bif.Skin.Apply()
  local on = bif.MainFrame.skinArt.bg:IsShown()
  bif.db.skin = "Default"; bif.Skin.Apply()
  return tostring(on) .. "|" .. tostring(bif.MainFrame.skinArt.bg:IsShown())
end''')(BIF)
check("skins: Bank-it swaps the template frame for skin art and back", art == "true|false", art)

# ------------------------------------------------------------------
# 8. Shared skin ("all Forever addons")
# ------------------------------------------------------------------
shared = rt.eval('''function(ptf, bif)
  ptf.db.settings.skin = "Parchment"; MailboxForeverDB.Settings.Skin = "Graphite"; bif.db.skin = "Default"
  SkinItForever:SetUnified(true, "Flat")
  local on = ptf.Skin.name .. "," .. MailboxForever.Skin.name .. "," .. bif.Skin.name
  SkinItForever:SetUnified(false)
  local off = ptf.Skin.name .. "," .. MailboxForever.Skin.name .. "," .. bif.Skin.name
  return on .. "|" .. off
end''')(PTF, BIF)
check("shared skin: on switches all three, off returns each to its own", shared == "Flat,Flat,Flat|Parchment,Graphite,Default", shared)

# ------------------------------------------------------------------
# 9. Custom skins: copy, rename (follows), export/import, delete (falls back)
# ------------------------------------------------------------------
custom = rt.eval('''function(ptf)
  local out = {}
  local copy = SkinItForever:CopySkin("Gilded Night")
  ptf.db.settings.skin = copy; ptf.Skin.Apply()
  local renamed = SkinItForever:RenameCustom(copy, "My Night")
  out[#out+1] = tostring(renamed == "My Night" and ptf.db.settings.skin == "My Night")
  local text = SkinItForever:Export("My Night")
  local imported = SkinItForever:Import(text:gsub("name=My Night", "name=Shared Night"))
  out[#out+1] = tostring(imported == "Shared Night" and SkinItForever:GetSkin("Shared Night") ~= nil)
  local _, err = SkinItForever:Import("not a skin")
  out[#out+1] = tostring(err ~= nil)
  SkinItForever:DeleteCustom("My Night")
  out[#out+1] = tostring(ptf.Skin.name == "Default")
  SkinItForever:DeleteCustom("Shared Night")
  ptf.db.settings.skin = "Default"; ptf.Skin.Apply()
  return table.concat(out, ",")
end''')(PTF)
check("custom skins: rename follows, export/import round-trips, bad text refused, delete falls back", custom == "true,true,true,true", custom)

# ------------------------------------------------------------------
# 10. Style pages, previews and the editor
# ------------------------------------------------------------------
style = rt.eval('''function(bif)
  local out = {}
  local page = CreateFrame("Frame"); page.isBuilt = false
  MailboxForever:BuildEmbeddedStyle(page)
  for _, n in ipairs({"Parchment", "Default"}) do page.SkinDropdown:PickValue(n) end
  out[#out+1] = tostring(MailboxForeverDB.Settings.Skin == "Default" and page.Preview ~= nil)
  local bpage = CreateFrame("Frame"); bpage.isBuilt = false
  bif.BuildEmbeddedStyle(bpage)
  bpage.SkinDropdown:PickValue("Flat")
  out[#out+1] = tostring(bif.db.skin == "Flat" and bpage.Preview ~= nil)
  bpage.SkinDropdown:PickValue("Default")
  SkinItForever:OpenEditor("Gilded Night")
  out[#out+1] = tostring(SkinItForeverEditor ~= nil and SkinItForeverEditor.preview ~= nil)
  return table.concat(out, ",")
end''')(BIF)
check("style pages: Mailbox and Bank-it dropdowns save, previews and editor build", style == "true,true,true", style)

before = len(list(FS.GetSkinNames(FS).values()))
fsns = namespaces["SkinItForever"]
fsns.EditorPartClicked("box", rt.eval("SkinItForeverEditor"))
after = len(list(FS.GetSkinNames(FS).values()))
check("editor: clicking a built-in skin's part asks before copying", before == after, (before, after))

# ------------------------------------------------------------------
# 9b. Empty tile text is its own colour, starting from Muted text
# ------------------------------------------------------------------
split = rt.eval('''function(FS)
  local hex = function(c) return c and FS.ToHex(c) or "nil" end
  local out = {}
  for _, name in ipairs({ "Forever Dark", "Parchment", "Blizzard" }) do
    local skin = FS:GetSkin(name)
    out[#out + 1] = tostring(hex(FS:GetColor(skin, "emptyTileText")) == hex(FS:GetColor(skin, "mutedText")))
  end
  local custom = { base = "Forever Dark", colors = { mutedText = FS.Hex("112233") } }
  out[#out + 1] = hex(FS:GetColor(custom, "emptyTileText"))
  custom.colors.emptyTileText = FS.Hex("445566")
  out[#out + 1] = hex(FS:GetColor(custom, "mutedText"))
  out[#out + 1] = "0"
  return table.concat(out, ",")
end''')(FS)
check("skins: empty tile text starts as muted text and changes on its own", split.startswith("true,true,true,112233") and split.split(",")[3].startswith("112233") and split.split(",")[4].startswith("112233") and split.endswith(",0"), split)

# ------------------------------------------------------------------
# 9c. Each editable part has its own colours; game buttons hide theirs
# ------------------------------------------------------------------
parts = rt.eval('''function(FS)
  local shared = {}
  for _, info in ipairs(FS.PREVIEW_LAYOUTS) do
    local owner = {}
    for key, part in pairs(FS.PREVIEW_PARTS[info.key]) do
      for _, t in ipairs(part.tokens) do
        if owner[t] and owner[t] ~= key then shared[#shared + 1] = info.key .. ":" .. t .. "(" .. owner[t] .. "+" .. key .. ")" end
        owner[t] = key
        if not FS.TOKEN_INDEX[t] then shared[#shared + 1] = info.key .. ":" .. t .. "(unknown)" end
      end
    end
  end
  local blizz = FS:GetSkin("Blizzard")
  local dark = FS:GetSkin("Forever Dark")
  local out = {
    table.concat(shared, " "),
    #FS:PartTokens("primary", blizz, "bankit"), #FS:PartTokens("button", blizz, "toolkit"), #FS:PartTokens("close", blizz, "bankit"),
    #FS:PartTokens("iconButtons", blizz, "mailbox"), #FS:PartTokens("title", blizz, "bankit"),
    #FS:PartTokens("primary", dark, "bankit"), #FS:PartTokens("close", dark, "toolkit"), #FS:PartTokens("iconButtons", dark, "mailbox"),
    tostring(FS.ToHex(FS:GetColor(dark, "tileText")) == FS.ToHex(FS:GetColor(dark, "text"))),
    tostring(FS.ToHex(FS:GetColor(dark, "hintText")) == FS.ToHex(FS:GetColor(dark, "mutedText"))),
  }
  -- A custom skin from before the split gets its own copies on load,
  -- so changing Text afterwards leaves the status line alone.
  local old = { base = "Forever Dark", colors = { text = FS.Hex("112233") } }
  FS:FillMissingColors(old)
  local before = FS.ToHex(FS:GetColor(old, "statusText"))
  old.colors.text = FS.Hex("DB3DE0")
  out[#out + 1] = tostring(before == "112233FF" and FS.ToHex(FS:GetColor(old, "statusText")) == "112233FF")
  return table.concat(out, ",")
end''')(FS)
check("skins: within each addon's sample no colour is shared by two parts", parts.split(",")[0] == "", parts)
check("skins: game-button skins offer no button colours; others do", parts.split(",")[1:] == ["0","0","0","0","3","3","2","3","true","true","true"], parts)

cross = rt.eval('''function(FS)
  local shared = { windowBg=1, windowBorder=1, titleBg=1, titleLine=1, titleText=1, closeBg=1, closeInk=1,
    primaryBg=1, primaryBorder=1, primaryText=1, buttonBg=1, buttonBorder=1, buttonText=1, disabledText=1 }
  local seen, bad = {}, {}
  for _, info in ipairs(FS.PREVIEW_LAYOUTS) do
    for _, part in pairs(FS.PREVIEW_PARTS[info.key]) do
      for _, t in ipairs(part.tokens) do
        if seen[t] and seen[t] ~= info.key and not shared[t] then bad[#bad + 1] = t .. "(" .. seen[t] .. "+" .. info.key .. ")" end
        seen[t] = seen[t] or info.key
      end
    end
  end
  return table.concat(bad, " ")
end''')(FS)
check("skins: only window, title bar and button colours are shared between addons", cross == "", cross)

covered = rt.eval('''function(FS)
  local seen, missing = {}, {}
  for _, info in ipairs(FS.PREVIEW_LAYOUTS) do
    for _, part in pairs(FS.PREVIEW_PARTS[info.key]) do
      for _, t in ipairs(part.tokens) do seen[t] = true end
    end
  end
  for _, token in ipairs(FS.TOKENS) do
    if not seen[token.key] then missing[#missing + 1] = token.key end
  end
  return table.concat(missing, " ")
end''')(FS)
check("skins: every colour in the editor's list can be clicked in a sample", covered == "", covered)

side = rt.eval('''function(FS)
  FS:OpenEditor("Forever Dark", "toolkit")
  local e, w = SkinItForeverEditor, SkinItForeverPreviewWindow
  if not w then return "no window" end
  local points = {}
  w.SetPoint = function(self, a, rel, b) points[#points + 1] = a .. ">" .. b end
  w.ClearAllPoints = function() points = {} end
  w.GetWidth = function() return 354 end
  UIParent.GetRight = function() return 1920 end
  e.GetLeft = function() return 1200 end
  e.GetRight = function() return 1820 end
  FS:OpenEditor("Forever Dark")
  local nearEdge = points[1]
  e.GetLeft = function() return 300 end
  e.GetRight = function() return 920 end
  FS:OpenEditor("Forever Dark")
  local roomy = points[1]
  return tostring(nearEdge) .. "," .. tostring(roomy) .. "," .. tostring(w:GetParent() == e)
end''')(FS)
check("skins: the preview window sits right of the editor, or left when the right has no room", side == "TOPRIGHT>TOPLEFT,TOPLEFT>TOPRIGHT,true", side)

layouts = rt.eval('''function(FS)
  local out = {}
  for _, owner in ipairs({ "MailboxForever", "BankItForever", "ProfessionToolkitForever" }) do
    local p = FS:CreatePreview(UIParent, "x", owner)
    p:SetLook(FS:GetSkin("Parchment"))
    out[#out + 1] = p.layout
  end
  FS:OpenEditor("Forever Dark", "BankItForever")
  local e = SkinItForeverEditor.preview
  out[#out + 1] = e and e.layout or "none"
  FS:OpenEditor("Forever Dark", "toolkit")
  out[#out + 1] = e and e.layout or "none"
  return table.concat(out, ",")
end''')(FS)
check("skins: each Style page shows its own addon's sample; the editor opens on it", layouts == "mailbox,bankit,toolkit,bankit,toolkit", layouts)

ed = rt.eval('''function(FS)
  local ok, err = pcall(FS.OpenEditor, FS, "Blizzard")
  if not ok then return tostring(err) end
  ok, err = pcall(FS.OpenEditor, FS, "Forever Dark")
  return ok and "ok" or tostring(err)
end''')(FS)
check("skins: editor opens on Blizzard (button colours hidden) and on Forever Dark", ed == "ok", ed)

# ------------------------------------------------------------------
# 10a. Bank-it tab on the bank window
# ------------------------------------------------------------------
tabres = rt.eval('''function(ns)
  ns.context = "bank"
  ns.db.hidden = true
  BankFrame:Show()
  local tab = _G["BankItForeverBankTab"]
  if not tab then return "no tab" end
  local before = ns.IsPanelShown()
  tab.scripts.OnClick(tab)
  local opened = ns.IsPanelShown()
  local selected = tab.selected:IsShown()
  tab.scripts.OnClick(tab)
  local closed = not ns.IsPanelShown()
  local r = tostring(before) .. "," .. tostring(opened) .. "," .. tostring(selected) .. "," .. tostring(closed) .. "," .. tostring(ns.db.hidden)
  ns.db.hidden = nil
  BankFrame:Hide(); ns.context = nil
  return r
end''')(BIF)
check("bank tab: opens and closes the panel without changing the setting", tabres == "false,true,true,true,true", tabres)

# ------------------------------------------------------------------
# 10c. Window Scale keeps a dragged Bank-it panel where it is on screen
# ------------------------------------------------------------------
scaled = rt.eval('''function(ns)
  ns.MainFrame:SetScale(1)
  ns.db.pos = { "TOPLEFT", "BOTTOMLEFT", 100, 200 }
  ns.SetPanelScale(2)
  local r = ns.db.pos[3] .. "," .. ns.db.pos[4]
  ns.SetPanelScale(1)
  r = r .. "," .. ns.db.pos[3] .. "," .. ns.db.pos[4]
  ns.db.pos = nil
  return r
end''')(BIF)
check("scale: a dragged Bank-it panel keeps its screen position when the scale changes", scaled == "50.0,100.0,100.0,200.0" or scaled == "50,100,100,200", scaled)

# ------------------------------------------------------------------
# 10b. Gather / Buy Reagents tooltips ("where to get it" helper)
# ------------------------------------------------------------------
where = rt.eval('''function(ptf)
  local tip = { lines = {} }
  function tip:AddLine(t) self.lines[#self.lines + 1] = t end
  function tip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = a .. " | " .. b end
  local counted = ptf.Shopping.AddWhereLines(nil, nil, nil)
  local drawn = ptf.Shopping.AddWhereLines(tip, "Where to get it", nil)
  local busy = ptf.Mover.CurrentName()
  return tostring(counted == drawn) .. "," .. tostring(busy == nil) .. "," .. #tip.lines
end''')(PTF).split(",")
check("tooltips: where-to-get-it lines count and draw the same, nothing busy", where[0] == "true" and where[1] == "true", where)
src = open(FOLDERS["ProfessionToolkitForever"] + "/Bank.lua").read() + open(FOLDERS["ProfessionToolkitForever"] + "/Vendor.lua").read()
check("tooltips: Gather and Buy Reagents show their tooltip while greyed out", src.count("SetMotionScriptsWhileDisabled(true)") == 2)

# ------------------------------------------------------------------
# 10c. Toolkit 1.0.3: queue window wording, counts, button, auto-close
# ------------------------------------------------------------------
rt.execute("""
TIMERS = {}
C_Timer = { After = function(d, fn) table.insert(TIMERS, fn) end }
function RunTimers()
  local list = TIMERS; TIMERS = {}
  for _, fn in ipairs(list) do fn() end
end
function TextShown(prefix)
  for _, fs in ipairs(fontstrings) do
    if fs.shown ~= false and type(fs.text) == "string" and fs.text:find(prefix, 1, true) then return true end
  end
  return false
end
function TextSet(prefix)
  for _, fs in ipairs(fontstrings) do
    if type(fs.text) == "string" and fs.text:find(prefix, 1, true) then return true end
  end
  return false
end
""")
Q103_LUA = """function(ptf)
  local out = {}
  local win = ProfessionToolkitForeverQueueWindow
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  local me = ptf.GetCharacter(ptf.playerKey)
  me.bank = {}; me.bags = {}; me.mail = {}
  ptf.Queue.Add(2165, 3)
  containers[0][1] = { itemID = 2319, stackCount = 20 }
  containers[0][2] = { itemID = 2319, stackCount = 10 }
  if not win:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_REFRESH")
  local status = ptf.Queue.EvaluateCreator(ptf.playerKey)
  local _, entry = next(status)
  out[#out + 1] = tostring(entry.items[1].inBags == 12 and entry.state == "missing")
  out[#out + 1] = win.summary.text
  me.bank[2320] = 3
  ptf.Fire("PTF_REFRESH")
  out[#out + 1] = win.summary.text
  local P = ptf.Profession
  local savedButton, savedGet = P.queueButton, P.GetSelectedRecipeID
  local fs = newFrame()
  P.queueButton = newFrame()
  P.queueButton.GetFontString = function() return fs end
  P.GetSelectedRecipeID = function() return 2165 end
  P.UpdateQueueButton()
  out[#out + 1] = P.queueButton.text
  P.GetSelectedRecipeID = function() return 9999 end
  P.UpdateQueueButton()
  out[#out + 1] = P.queueButton.text
  P.queueButton, P.GetSelectedRecipeID = savedButton, savedGet
  ptf.db.queues[900] = { id = 900, creator = "Other - Realm", recipeID = 777, recipeName = "Test Thing",
    count = 2, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 } }, created = 1, icon = 1, outputItemID = 1 }
  ptf.Fire("PTF_REFRESH")
  out[#out + 1] = tostring(TextSet("In your bags - Mail-it at the mailbox"))
  ptf.db.queues[900] = nil
  ptf.Fire("PTF_REFRESH")
  for id in pairs(ptf.db.queues) do ptf.Queue.Remove(id) end
  out[#out + 1] = tostring(TextShown("closing in 5"))
  RunTimers(); out[#out + 1] = tostring(TextShown("closing in 4"))
  ptf.Queue.Add(2165, 1)
  RunTimers(); RunTimers()
  out[#out + 1] = tostring(win:IsShown())
  for id in pairs(ptf.db.queues) do ptf.Queue.Remove(id) end
  for i = 1, 6 do RunTimers() end
  out[#out + 1] = tostring(win:IsShown())
  ptf.ToggleQueueWindow()
  for i = 1, 6 do RunTimers() end
  out[#out + 1] = tostring(win:IsShown()) .. "/" .. tostring(TextShown("No queues yet"))
  ptf.ToggleQueueWindow()
  for b = 0, 7 do containers[b] = {} end
  me.bank = {}
  return table.concat(out, "\t")
end"""
q103 = rt.eval(Q103_LUA)(PTF).split("\t")
check("queue window: reagents count only up to what the recipe needs (bar can't fill early)", q103[0] == "true", q103)
check("queue window: one recipe in one group reads as one phrase",
      q103[1].startswith("1 recipe queued and ") and q103[1].endswith("missing materials|r")
      and "1 recipe missing" not in q103[1]
      and q103[2].startswith("1 recipe queued and ") and "ready to gather from the bank" in q103[2], q103[1:3])
mixed = rt.eval("""function(ptf)
  local win = ProfessionToolkitForeverQueueWindow
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  ptf.Queue.Add(2165, 1)
  ptf.Queue.Add(2166, 1)
  local saved = ptf.Queue.EvaluateCreator
  local out = {}
  local function run(states)
    ptf.Queue.EvaluateCreator = function(creator)
      local result, i = {}, 0
      local ids = {}
      for id in pairs(ptf.db.queues) do ids[#ids + 1] = id end
      table.sort(ids)
      for n, id in ipairs(ids) do result[id] = { state = states[n], items = {} } end
      return result
    end
    if not win:IsShown() then ptf.ToggleQueueWindow() end
    ptf.Fire("PTF_REFRESH")
    out[#out + 1] = (win.summary.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  pcall(run, { "bags", "missing" })
  pcall(run, { "bags", "bags" })
  ptf.Queue.EvaluateCreator = saved
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  ptf.Fire("PTF_REFRESH")
  for i = 1, 6 do RunTimers() end
  if win:IsShown() then ptf.ToggleQueueWindow() end
  return table.concat(out, "\t")
end""")(PTF).split("\t")
check("queue window: mixed groups keep the full line; all ready reads as one phrase",
      mixed == ["2 recipes queued · 1 recipe ready to craft · 1 recipe missing materials",
                "2 recipes queued and ready to craft"], mixed)
check("profession window: button reads Add to queue / Create queue of", q103[3:5] == ["Add to queue", "Create queue of"], q103[3:5])
check("queue window: another character's queue says Mail-it when the items are in your bags", q103[5] == "true", q103[5])
check("queue window: last queue gone counts down 5, 4; a new queue cancels; it closes at 0",
      q103[6:9] == ["true", "true", "true"] and q103[9] == "false", q103[6:10])
check("queue window: opened empty on purpose it stays open with no countdown", q103[10] == "true/true", q103[10])
other_only = rt.eval("""function(ptf)
  local win = ProfessionToolkitForeverQueueWindow
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  ptf.db.queues[901] = { id = 901, creator = "Other - Realm", recipeID = 777, recipeName = "Test Thing",
    count = 2, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 } }, created = 1, icon = 1, outputItemID = 1 }
  if not win:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_REFRESH")
  local one = win.summary.text
  ptf.db.queues[902] = { id = 902, creator = "Other - Realm", recipeID = 778, recipeName = "Test Thing 2",
    count = 1, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 } }, created = 2, icon = 1, outputItemID = 2 }
  ptf.Fire("PTF_REFRESH")
  local two = win.summary.text
  ptf.db.queues[901] = nil; ptf.db.queues[902] = nil
  ptf.Fire("PTF_REFRESH")
  for i = 1, 6 do RunTimers() end
  if win:IsShown() then ptf.ToggleQueueWindow() end
  return one .. "\t" .. two
end""")(PTF).split("\t")
check("queue window: with only other characters' queues the summary has no '0 recipes queued'",
      other_only == ["1 recipe queued by another character", "2 recipes queued by other characters"], other_only)
atstop = rt.eval("""function(ptf)
  local function find(parent, prefix)
    for _, b in ipairs(buttons) do
      if b.parent == parent and type(b.text) == "string" and b.text:find(prefix, 1, true) == 1 then return b end
    end
  end
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  ptf.Inventory.bankOpen = true
  ptf.Fire("PTF_BANK_OPENED")
  local gather = find(BankFrame, "Gather")
  local out = { tostring(gather ~= nil and not gather:IsShown()) }
  ptf.Queue.Add(2165, 1)
  out[#out + 1] = tostring(gather ~= nil and gather:IsShown())
  for id in pairs(ptf.db.queues) do ptf.Queue.Remove(id) end
  out[#out + 1] = tostring(gather ~= nil and not gather:IsShown())
  ptf.Inventory.bankOpen = false
  ptf.Fire("PTF_BANK_CLOSED")
  FireEvent("MERCHANT_SHOW")
  local buy = find(MerchantFrame, "Buy Reagents")
  out[#out + 1] = tostring(buy ~= nil and not buy:IsShown())
  ptf.Queue.Add(2165, 1)
  out[#out + 1] = tostring(buy ~= nil and buy:IsShown())
  FireEvent("MERCHANT_CLOSED")
  for id in pairs(ptf.db.queues) do ptf.Queue.Remove(id) end
  for i = 1, 6 do RunTimers() end
  local win = ProfessionToolkitForeverQueueWindow
  if win:IsShown() then ptf.ToggleQueueWindow() end
  return table.concat(out, ",")
end""")(PTF)
check("bank and vendor: queueing while open shows Gather / Buy Reagents without reopening",
      atstop == "true,true,true,true,true", atstop)
altwhere = rt.eval("""function(ptf)
  local win = ProfessionToolkitForeverQueueWindow
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  local me = ptf.GetCharacter(ptf.playerKey)
  me.bags = { [2319] = 2 }; me.bank = {}; me.mail = {}
  ptf.db.queues[903] = { id = 903, creator = "Other - Realm", recipeID = 777, recipeName = "Test Thing",
    count = 5, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 }, { itemID = 99999, perCraft = 1 } },
    created = 1, icon = 1, outputItemID = 1 }
  if not win:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_REFRESH")
  local groups = ptf.Shopping.Build("Other - Realm")
  local titles = {}
  for _, g in ipairs(groups) do titles[#titles + 1] = g.title end
  local out = table.concat(titles, "/") .. "," .. tostring(TextSet("Where to get it"))
    .. "," .. tostring(TextSet("NEEDED FOR ALL QUEUES")) .. "," .. tostring(TextSet(": 5 needed · 5 to get"))
    .. "," .. #groups.totals
  ptf.db.queues[903] = nil
  ptf.Fire("PTF_REFRESH")
  for i = 1, 6 do RunTimers() end
  if win:IsShown() then ptf.ToggleQueueWindow() end
  me.bags = {}
  return out
end""")(PTF)
check("queue window: on an alt, Where to get it shows totals for all queues and the crafter's needs, with you as 'You'",
      altwhere == "You/Not on any character,true,true,true,2", altwhere)
merged = rt.eval("""function(ptf)
  local win = ProfessionToolkitForeverQueueWindow
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  local me = ptf.GetCharacter(ptf.playerKey)
  me.bags = { [2319] = 6 }; me.bank = {}; me.mail = {}
  local function add(id, creator)
    ptf.db.queues[id] = { id = id, creator = creator, recipeID = 700 + id, recipeName = "Thing " .. id,
      count = 5, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 } }, created = id, icon = 1, outputItemID = id }
  end
  add(911, "Alpha - Realm"); add(912, "Beta - Realm"); add(913, "Gamma - Realm")
  local groups = ptf.Shopping.Build({ "Alpha - Realm", "Beta - Realm", "Gamma - Realm" })
  local parts = {}
  for _, g in ipairs(groups) do parts[#parts + 1] = g.title .. "=" .. g.items[1].amount end
  if not win:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_REFRESH")
  local one = tostring(TextSet(": 15 needed · 15 to get"))
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  me.bags = {}
  ptf.Fire("PTF_REFRESH")
  for i = 1, 6 do RunTimers() end
  if win:IsShown() then ptf.ToggleQueueWindow() end
  return table.concat(parts, "/") .. "," .. one .. "," .. groups.totals[1].need .. "," .. tostring(win.sourcesScroll:IsShown())
end""")(PTF)
check("queue window: one merged Where to get it for three crafters; your stock is counted once",
      merged == "You=6/Not on any character=9,true,15,false", merged)
mailall = rt.eval("""function(ptf)
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  containers[0][1] = { itemID = 2319, stackCount = 8 }
  local function add(id, creator, name)
    ptf.db.queues[id] = { id = id, creator = creator, recipeID = 700 + id, recipeName = name,
      count = 5, crafted = 0, reagents = { { itemID = 2319, perCraft = 1 } }, created = id, icon = 1, outputItemID = id }
  end
  add(921, "Other - Realm", "Thing A"); add(922, "Other - Realm", "Thing B")
  SendMailFrame:Hide(); SendMailFrame:Show()
  ptf.Fire("PTF_REFRESH")
  local out = { tostring(TextSet("All queues · for Other - Realm")), tostring(TextSet("2 recipes · Thing A, Thing B")),
    tostring(TextSet("Sends 8 ")) }
  ptf.db.queues[922] = nil
  local _, needing = ptf.Queue.GetCreatorContribution("Other - Realm", ptf.Queue.EvaluateCreator("Other - Realm"))
  out[#out + 1] = tostring(needing == 1)
  ptf.Fire("PTF_QUEUES_CHANGED")
  ptf.db.queues[921] = nil
  SendMailFrame:Hide()
  for b = 0, 7 do containers[b] = {} end
  return table.concat(out, ",")
end""")(PTF)
check("mail panel: an All queues card per crafter with 2+ queues, sending the totals in one mail",
      mailall == "true,true,true,true", mailall)
subcraft = rt.eval("""function(ptf)
  local BOLT, WOOL, THREAD = 2997, 2592, 2321
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  containers[0][1] = { itemID = BOLT, stackCount = 7 }
  ptf.db.craftables[BOLT] = { [ptf.playerKey] = { recipeID = 2964, recipeName = "Bolt of Woolen Cloth",
    professionName = "Tailoring", outputQty = 1, reagents = { { itemID = WOOL, perCraft = 3 } } } }
  ptf.db.queues[950] = { id = 950, creator = ptf.playerKey, recipeID = 3757, recipeName = "Woolen Bag",
    count = 4, crafted = 0, reagents = { { itemID = BOLT, perCraft = 3 }, { itemID = THREAD, perCraft = 1 } },
    created = 100, icon = 1, outputItemID = 4245 }
  local win0 = ProfessionToolkitForeverQueueWindow
  if win0 and not win0:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_QUEUES_CHANGED")
  local function sub()
    for _, q in pairs(ptf.db.queues) do if q.parentID == 950 then return q end end
  end
  local out = {}
  local s1 = sub()
  out[#out + 1] = s1 and (s1.recipeName .. "=" .. (s1.count - s1.crafted) .. ":" .. tostring(s1.creator == ptf.playerKey)) or "none"
  out[#out + 1] = tostring(TextSet("for Woolen Bag"))
  -- 3 more bolts in the bags: 2 left to craft
  containers[0][2] = { itemID = BOLT, stackCount = 3 }
  ptf.Fire("PTF_INVENTORY_CHANGED")
  out[#out + 1] = tostring(sub() and (sub().count - sub().crafted))
  -- an alt holds 2 bolts: they get mailed, nothing to craft
  local alt = ptf.GetCharacter("Alt - Realm")
  alt.bags = { [BOLT] = 2 }; alt.bank = {}; alt.mail = {}
  ptf.Fire("PTF_INVENTORY_CHANGED")
  out[#out + 1] = tostring(sub() == nil)
  alt.bags = {}
  ptf.Fire("PTF_INVENTORY_CHANGED")
  -- removed by hand: stays removed
  local again = sub()
  if again then ptf.Queue.Remove(again.id) end
  out[#out + 1] = tostring(sub() == nil and ptf.db.queues[950].skipSub ~= nil)
  -- the parent goes: no sub-crafts left behind
  ptf.db.queues[950].skipSub = nil
  ptf.Fire("PTF_QUEUES_CHANGED")
  out[#out + 1] = tostring(sub() ~= nil)
  ptf.Queue.Remove(950)
  local left = 0
  for _ in pairs(ptf.db.queues) do left = left + 1 end
  out[#out + 1] = tostring(left)
  ptf.db.craftables[BOLT] = nil
  for b = 0, 7 do containers[b] = {} end
  for i = 1, 6 do RunTimers() end
  local win = ProfessionToolkitForeverQueueWindow
  if win and win:IsShown() then ptf.ToggleQueueWindow() end
  return table.concat(out, ",")
end""")(PTF)
check("sub-crafts: a linked queue for the shortfall follows bags, alts, hand removal and its parent",
      subcraft == "Bolt of Woolen Cloth=5:true,true,2,true,true,true,0", subcraft)
ptf_src = open(FOLDERS["ProfessionToolkitForever"] + "/QueueWindow.lua").read()
check("queue window: greyed Craft-it has a tooltip; Remove asks for a second click",
      "card.craftButton:SetMotionScriptsWhileDisabled(true)" in ptf_src and "pendingRemove[queueID]" in ptf_src)

# ------------------------------------------------------------------
# 10d. Bank-it 2.4.0: category order (Default, A-Z, Custom)
# ------------------------------------------------------------------
BIF_ORDER_LUA = """function(bif)
  local out = {}
  local function names(mode)
    local t = {}
    for _, c in ipairs(bif.GetOrderedCategories(mode)) do t[#t + 1] = c.name end
    return table.concat(t, ",")
  end
  local function keys()
    local t = {}
    for _, c in ipairs(bif.GetOrderedCategories()) do t[#t + 1] = c.key end
    return t
  end
  bif.db.categoryOrderMode = nil; bif.db.categoryOrder = nil
  local default = names("default")
  -- A-Z
  bif.SetCategoryOrder("az")
  local az = {}
  for _, c in ipairs(bif.GetOrderedCategories()) do az[#az + 1] = c.name:lower() end
  local sorted = true
  for i = 2, #az do if az[i - 1] > az[i] then sorted = false end end
  out[#out + 1] = tostring(sorted and names() ~= default)
  -- moving a row while on A-Z switches to Custom from the A-Z order
  local before = keys()
  bif.MoveCategory(3, 1)
  local after = keys()
  out[#out + 1] = tostring(bif.GetCategoryOrderMode() == "custom" and after[1] == before[3] and after[2] == before[1])
  -- Default keeps the custom list; Custom brings it back
  local custom = table.concat(after, ",")
  bif.SetCategoryOrder("default")
  out[#out + 1] = tostring(names() == default)
  bif.SetCategoryOrder("custom")
  out[#out + 1] = tostring(table.concat(keys(), ",") == custom)
  -- a saved list missing a category (and with an unknown key) still shows all, new one last
  local saved = {}
  for i = 2, #after do saved[#saved + 1] = after[i] end
  table.insert(saved, 1, "NOT_A_CATEGORY")
  bif.SetCategoryOrder("custom", saved)
  local k = keys()
  out[#out + 1] = tostring(#k == #bif.Categories and k[#k] == after[1])
  -- the panel lays its headings out in the active order
  local f = bif.MainFrame
  local first = bif.GetOrderedCategories()[1]
  local group = f.categoryGroups[first.key]
  out[#out + 1] = tostring(group.header.text == first.name)
  -- the window builds, the dropdown shows Custom, Reset clears it
  bif.ShowCategoryOrderWindow()
  local win = BankItForeverCategoryOrderWindow
  out[#out + 1] = tostring(win:IsShown() and win.dropdown ~= nil)
  bif.ResetCategoryOrder()
  out[#out + 1] = tostring(bif.GetCategoryOrderMode() == "default" and bif.db.categoryOrder == nil and names() == default)
  win:Hide()
  return table.concat(out, "\\t")
end"""
bo = rt.eval(BIF_ORDER_LUA)(BIF).split("\t")
check("bank-it order: A-Z sorts the categories alphabetically", bo[0] == "true", bo)
check("bank-it order: moving a row on A-Z switches to Custom starting from that order", bo[1] == "true", bo)
check("bank-it order: Default keeps the custom order; Custom brings it back", bo[2:4] == ["true", "true"], bo[2:4])
check("bank-it order: a saved order missing a category still lists every one, new one last", bo[4] == "true", bo[4])
check("bank-it order: the panel and the Customize window build; Reset goes back to Default", bo[5:8] == ["true", "true", "true"], bo[5:8])

# ------------------------------------------------------------------
# 11. Localization
# ------------------------------------------------------------------
fallback = rt.eval('''function(ptf, bif, fs)
  local key = "Some text with no translation"
  return tostring(ptf.L[key] == key and bif.L[key] == key and MailboxForever.L[key] == key and fs.L[key] == key)
end''')(PTF, BIF, namespaces["SkinItForever"])
check("locale: every addon has a locale table that falls back to English", fallback == "true", fallback)

copyold = rt.eval("""function(ns)
  local FS = SkinItForever
  ForeverSkinsDB = {
    custom = { ["Old Night"] = { name = "Old Night", base = "Forever Dark", colors = { text = { 1, 0.4, 0.8, 1 } } },
               ["Not ours"] = { colors = "purple" } },
    unified = { on = true, skin = "Old Night" },
  }
  FS:ImportOldSkins()
  local out = tostring(FS:GetSkin("Old Night") ~= nil) .. "," .. tostring(FS:GetSkin("Not ours") == nil)
  -- Another author's data with a different shape is left alone.
  ForeverSkinsDB = { custom = "something else" }
  FS:ImportOldSkins()
  FS:DeleteCustom("Old Night")
  FS:SetUnified(false)
  ForeverSkinsDB = nil
  return out
end""")(namespaces["SkinItForever"])
check("skin-it: custom skins from the old ForeverSkins folder are copied once; other data is ignored",
      copyold == "true,true", copyold)

ALLOWED = {"Profession Toolkit", "Profession Toolkit Forever", "Forever Skins", "Skin-it Forever", " ", "1", "?"}
raw = []
for addon in ("ProfessionToolkitForever", "SkinItForever"):
    for path in addon_lua(FOLDERS[addon], recursive=False):
        if path.endswith(("Debug.lua", "Companions.lua", "Locale.lua")):
            continue
        for number, line in enumerate(open(path, encoding="utf-8"), 1):
            if line.strip().startswith("--"):
                continue
            # Colour and preview-part names are English data, translated where shown.
            if 'key = "' in line or "tokens = {" in line:
                continue
            for m in re.finditer(r'(?:(?:SetText|AddLine|Print|SetTitle)\(\s*|(?:doneMessage|label|title)\s*=\s*)"([^"]*)"', line):
                # Slash command words stay English by design.
                if m.group(1) not in ALLOWED and not m.group(1).startswith("/") and re.search(r"[a-z]", m.group(1)):
                    raw.append("%s:%d: %s" % (path.split("/")[-1], number, m.group(1)[:50]))
check("locale: no untranslated window/chat text in Toolkit or SkinItForever", not raw, raw[:5])

# ------------------------------------------------------------------
# 12. Nothing printed an error
# ------------------------------------------------------------------
# Library books resolve to Never Mail and leave Mailbox's unknown list
books = rt.execute("""
local FC = LibStub:GetLibrary("ForeverCategories-1.0")
MailboxForeverDB.UnknownItems = MailboxForeverDB.UnknownItems or {}
MailboxForeverDB.UnknownItems[215815] = { name = "Defensive Magics 101" }
local out = {}
for _, id in ipairs({ 203754, 215815, 228141 }) do
    out[#out + 1] = tostring(FC:GetItemType(id))
end
MailboxForever:GetItemCategory(215815)
out[#out + 1] = tostring(MailboxForeverDB.UnknownItems[215815] == nil)
local _, minor = LibStub:GetLibrary("ForeverCategories-1.0")
out[#out + 1] = tostring(minor >= 6)
return table.concat(out, ",")
""")
check("library books: Never Mail, dropped from the unknown list (library 6 or newer)", books == "NEVER,NEVER,NEVER,true,true", books)

# Item uses follow the live build (1.60.1.71619)
uses = rt.execute("""
local FC = LibStub:GetLibrary("ForeverCategories-1.0")
local t = FC:GetItemUses(248820) or {}
return table.concat({
    tostring(FC:GetItemMainProfession(248820)),
    tostring(t["Engineering"] == nil),
    tostring((FC:GetItemUses(248823) or {})["Engineering"] == nil),
    tostring(FC:GetItemMainProfession(266143)),
    tostring(FC:GetItemTier(266143)),
}, ",")
""")
check("item uses: live build (Torbernite to Enchanting, Marefoil off Engineering, Hexxed Cloth added)",
      uses == "Enchanting,true,true,Tailoring,REAGENT", uses)

# Report a problem: the address window in the Toolkit, Mailbox and Bank-it
report = rt.eval("""function(ptf, bif)
  local out = {}
  local function try(show, name, url)
    show()
    local d = _G[name]
    local box = d and d.box
    local ok = d and d:IsShown() and box and box:GetText() == url
    if ok then
      box:SetText("typed over")
      box.scripts.OnTextChanged(box, true)
      ok = box:GetText() == url
      box.scripts.OnEscapePressed(box)
      ok = ok and not d:IsShown()
    end
    out[#out + 1] = tostring(ok)
  end
  try(ptf.ShowReportProblem, "ProfessionToolkitForeverReportDialog",
      "https://github.com/Sajuukan/ProfessionToolkitForever/issues")
  try(function() MailboxForever:ShowReportProblem() end, "MailboxForeverReportDialog",
      "https://github.com/Sajuukan/MailboxForever/issues")
  try(bif.ShowReportProblem, "BankItForeverReportDialog",
      "https://github.com/Sajuukan/BankItForever/issues")
  return table.concat(out, ",")
end""")(PTF, BIF)
check("report a problem: address window in all three, typing can't change it, Escape closes", report == "true,true,true", report)

# Patch check: unknown trade goods from a profession's recipes are noted and listed
unknown = rt.eval("""function(ptf)
  local FC = LibStub:GetLibrary("ForeverCategories-1.0")
  local savedSchematic = C_TradeSkillUI.GetRecipeSchematic
  local savedInstant = C_Item.GetItemInfoInstant
  C_Item.GetItemInfoInstant = function(id)
    if id == 999002 then return id, nil, nil, nil, nil, 4, 0 end
    return id, nil, nil, nil, nil, 7, 0
  end
  C_TradeSkillUI.GetRecipeSchematic = function()
    return { reagentSlotSchematics = {
      { reagentType = 1, required = true, quantityRequired = 2, reagents = { { itemID = 2319 } } },
      { reagentType = 1, required = true, quantityRequired = 1, reagents = { { itemID = 999001 } } },
      { reagentType = 1, required = true, quantityRequired = 1, reagents = { { itemID = 999002 } } },
    } }
  end
  ptf.Craftables.CheckReagents(77001)
  C_TradeSkillUI.GetRecipeSchematic = savedSchematic
  local db = ProfessionToolkitForeverDB.unknownReagents
  local noted = tostring(db[999001] ~= nil) .. "," .. tostring(db[2319] == nil) .. "," .. tostring(db[999002] == nil)
  local before = #printed
  ptf.Craftables.ShowUnknownReagents()
  local listed = false
  for i = before + 1, #printed do
    if printed[i]:find("999001", 1, true) and printed[i]:find("Leatherworking", 1, true) then listed = true end
  end
  FC.ItemUses[999001] = { "R", { Leatherworking = 1 } }
  ptf.Craftables.ShowUnknownReagents()
  FC.ItemUses[999001] = nil
  C_Item.GetItemInfoInstant = savedInstant
  return noted .. "," .. tostring(listed) .. "," .. tostring(db[999001] == nil)
end""")(PTF)
check("patch check: unknown trade goods noted, listed with profession, dropped once known", unknown == "true,true,true,true,true", unknown)

# Craft All: sub-crafts first, enchant box accepted by a press or by the setting
craftall = rt.eval("""function(ptf)
  local out = {}
  local db = ProfessionToolkitForeverDB
  local savedQueues, savedEval = db.queues, ptf.Queue.EvaluateCreator
  db.queues = {
    [901] = { id = 901, creator = ptf.playerKey, recipeID = 5001, recipeName = "Woolen Bag", count = 1, crafted = 0, created = 10, reagents = {} },
    [902] = { id = 902, creator = ptf.playerKey, recipeID = 5002, recipeName = "Bolt of Woolen Cloth", count = 3, crafted = 0, created = 10,
              parentID = 901, depth = 1, reagents = {} },
    [903] = { id = 903, creator = "Someone Else", recipeID = 5003, recipeName = "Other", count = 1, crafted = 0, created = 1, reagents = {} },
  }
  local states = { [901] = "bags", [902] = "bags", [903] = "bags" }
  ptf.Queue.EvaluateCreator = function()
    local status = {}
    for id, state in pairs(states) do status[id] = { state = state, items = {} } end
    return status
  end
  local nextQueue = ptf.Profession.NextCraftAllQueue()
  out[#out + 1] = tostring(nextQueue and nextQueue.id)          -- 902: the sub-craft first
  states[902] = "missing"
  nextQueue = ptf.Profession.NextCraftAllQueue()
  out[#out + 1] = tostring(nextQueue and nextQueue.id)          -- 901 once the sub-craft isn't ready
  states[901] = "ready"
  out[#out + 1] = tostring(ptf.Profession.NextCraftAllQueue())  -- nil: nothing in the bags

  -- The enchant box. Setting off: a press leaves it alone (and doesn't
  -- enchant again). On: a press accepts it. Never accepted by itself.
  local clicks = 0
  StaticPopup1 = CreateFrame("Frame"); StaticPopup1.which = "REPLACE_TRADESKILL_ENCHANT"; StaticPopup1:Show()
  StaticPopup1Button1 = CreateFrame("Button")
  StaticPopup1Button1.Click = function() clicks = clicks + 1 end
  local savedCraft = ptf.Profession.CraftQueued
  local crafted = 0
  ptf.Profession.CraftQueued = function() crafted = crafted + 1 end
  db.settings.autoReplaceEnchant = false
  ptf.Profession.CraftAll()
  out[#out + 1] = clicks .. "/" .. crafted                       -- 0/0
  db.settings.autoReplaceEnchant = true
  FireEvent("REPLACE_TRADESKILL_ENCHANT"); RunTimers()
  out[#out + 1] = tostring(clicks)                               -- 0: never by itself
  ptf.Profession.CraftAll()
  out[#out + 1] = tostring(clicks)                               -- 1: the press accepts
  StaticPopup1.which = "REPLACE_ENCHANT"
  ptf.Profession.CraftAll()
  out[#out + 1] = tostring(clicks)                               -- 2: older name too
  -- A queue card's Craft button uses the same rule.
  out[#out + 1] = tostring(ptf.Profession.HandleReplaceEnchantPress()) .. ":" .. clicks   -- true:3
  db.settings.autoReplaceEnchant = false
  out[#out + 1] = tostring(ptf.Profession.HandleReplaceEnchantPress()) .. ":" .. clicks   -- true:3, left alone
  db.settings.autoReplaceEnchant = true
  -- Another kind of popup is never clicked.
  StaticPopup1.which = "DELETE_ITEM"
  ptf.Profession.CraftAll()
  out[#out + 1] = tostring(clicks)                               -- still 3
  out[#out + 1] = tostring(ptf.Profession.HandleReplaceEnchantPress())                    -- false
  db.settings.autoReplaceEnchant = false
  ptf.Profession.CraftQueued = savedCraft
  StaticPopup1:Hide(); StaticPopup1 = nil; StaticPopup1Button1 = nil

  db.queues, ptf.Queue.EvaluateCreator = savedQueues, savedEval
  return table.concat(out, ",")
end""")(PTF)
check("craft buttons: sub-craft first, then oldest; enchant box only by a press with the setting on, never another popup",
      craftall == "902,901,nil,0/0,0,1,2,true:3,true:3,3,false", craftall)

# Sub-crafts: the crafter's own materials come before an alt's stock
ownfirst = rt.eval("""function(ptf)
  local BRONZE, COPPER, TIN, ORE = 2841, 2840, 3576, 2770
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  local me = ptf.GetCharacter(ptf.playerKey)
  local alt = ptf.GetCharacter("Alt - Realm")
  ptf.db.craftables[BRONZE] = { [ptf.playerKey] = { recipeID = 2659, recipeName = "Smelt Bronze",
    professionName = "Mining", outputQty = 2, reagents = { { itemID = COPPER, perCraft = 1 }, { itemID = TIN, perCraft = 1 } } } }
  ptf.db.craftables[COPPER] = { [ptf.playerKey] = { recipeID = 2657, recipeName = "Smelt Copper",
    professionName = "Mining", outputQty = 1, reagents = { { itemID = ORE, perCraft = 1 } } } }
  -- The crafter needs 6 bronze and has none, but has copper ore in the
  -- bags and tin bars in the bank. The alt has 6 bronze in its bank.
  containers[0][1] = { itemID = ORE, stackCount = 2 }
  me.bank = { [TIN] = 5 }
  alt.bags = {}; alt.bank = { [BRONZE] = 6 }; alt.mail = {}
  ptf.db.queues[960] = { id = 960, creator = ptf.playerKey, recipeID = 2741, recipeName = "Bronze Mace",
    count = 1, crafted = 0, reagents = { { itemID = BRONZE, perCraft = 6 } }, created = 100, icon = 1, outputItemID = 2848 }
  ptf.Fire("PTF_QUEUES_CHANGED")
  local function sub(parent, itemID)
    for _, q in pairs(ptf.db.queues) do if q.parentID == parent and q.subItemID == itemID then return q end end
  end
  local out = {}
  -- 2 ore make 2 copper, with 2 tin: 2 smelts = 4 bronze from the
  -- crafter's own stock. The other 2 come from the alt.
  local bronze = sub(960, BRONZE)
  out[#out + 1] = tostring(bronze and (bronze.count - bronze.crafted))          -- 2 smelts
  local copper = bronze and sub(bronze.id, COPPER)
  out[#out + 1] = tostring(copper and (copper.count - copper.crafted))          -- 2 copper
  local status = ptf.Queue.EvaluateCreator(ptf.playerKey)
  local item = status[960].items[1]
  out[#out + 1] = item.covered .. "/" .. item.toGet                             -- 4 made, 2 to get
  -- An alt's mail panel asks only for the 2 the crafter can't make.
  local contribution = ptf.Queue.GetContribution(ptf.db.queues[960], status)
  out[#out + 1] = tostring(contribution[1] and contribution[1].missing)          -- 2
  -- No ore and no tin: the alt's bronze is mailed, nothing crafted.
  containers[0][1] = nil
  me.bank = {}
  ptf.Fire("PTF_INVENTORY_CHANGED")
  out[#out + 1] = tostring(sub(960, BRONZE) == nil)
  ptf.Queue.Remove(960)
  for id in pairs(ptf.db.queues) do ptf.db.queues[id] = nil end
  ptf.db.craftables[BRONZE] = nil; ptf.db.craftables[COPPER] = nil
  alt.bank = {}
  for b = 0, 7 do containers[b] = {} end
  for i = 1, 6 do RunTimers() end
  return table.concat(out, ",")
end""")(PTF)
check("sub-crafts: the crafter's own materials (and sub-crafts of them) come before an alt's stock",
      ownfirst == "2,2,4/2,2,true", ownfirst)

# Where to get it: floats when dragged out or at the auction house; Search via Auctionator or Blizzard
float = rt.eval("""function(ptf)
  local out = {}
  local db = ptf.db
  for id in pairs(db.queues) do db.queues[id] = nil end
  for b = 0, 7 do containers[b] = {} end
  local me = ptf.GetCharacter(ptf.playerKey)
  me.bank = {}; me.bags = {}; me.mail = {}
  db.queues[970] = { id = 970, creator = ptf.playerKey, recipeID = 7001, recipeName = "Silk Thing",
    count = 5, crafted = 0, reagents = { { itemID = 999101, perCraft = 2 }, { itemID = 999102, perCraft = 1 } },
    created = 100, icon = 1, outputItemID = 7002 }
  local win = ProfessionToolkitForeverQueueWindow
  if win and not win:IsShown() then ptf.ToggleQueueWindow() end
  ptf.Fire("PTF_QUEUES_CHANGED")
  local function floatShown()
    local f = ProfessionToolkitForeverSourcesWindow
    return tostring(f ~= nil and f:IsShown())
  end
  out[#out + 1] = floatShown()                                         -- false: attached
  -- Detached: floats. Re-attach puts it back.
  db.settings.sourcesDetached = true
  ptf.Fire("PTF_REFRESH")
  out[#out + 1] = floatShown()                                         -- true
  local f = ProfessionToolkitForeverSourcesWindow
  -- Goes with the queue window; Escape (or X) closes it until the queue
  -- window opens again.
  ptf.ToggleQueueWindow()
  local withQueueClosed = floatShown()                                 -- false
  ptf.ToggleQueueWindow()
  local withQueueOpen = floatShown()                                   -- true
  f:Hide()
  ptf.Fire("PTF_REFRESH")
  local afterEscape = floatShown()                                     -- false (stays closed)
  ptf.ToggleQueueWindow(); ptf.ToggleQueueWindow()
  out[#out + 1] = withQueueClosed .. "/" .. withQueueOpen .. "/" .. afterEscape .. "/" .. floatShown()   -- false/true/false/true
  f.reattach.scripts.OnClick(f.reattach)
  out[#out + 1] = floatShown() .. "/" .. tostring(db.settings.sourcesDetached)   -- false/false

  -- Dragged out by the title: floats and follows the mouse until the
  -- button is released anywhere (the card's own drag-stop never comes).
  local moving = false
  f.StartMoving = function() moving = true end
  f.StopMovingOrSizing = function() moving = false end
  local header = ptf.SourcesHeaderForTests()
  header.scripts.OnDragStart(header)
  local during = moving
  FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
  out[#out + 1] = floatShown() .. "/" .. tostring(during) .. "/" .. tostring(moving)   -- true/true/false
  f.reattach.scripts.OnClick(f.reattach)

  -- At the auction house it floats even when attached, with Search
  -- buttons, Auctionator prices and Search all.
  local searched
  Auctionator = { API = { v1 = {
    MultiSearchExact = function(caller, names) searched = caller .. ":" .. table.concat(names, "+") end,
    GetAuctionPriceByItemID = function(caller, id) if id == 999101 then return 12000 end end,
  } } }
  AuctionHouseFrame = CreateFrame("Frame"); AuctionHouseFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  out[#out + 1] = floatShown()                                         -- true
  out[#out + 1] = tostring(TextShown("each") and TextShown("About ") and TextShown("(no price yet for 1)"))
  local all = findButton("Search all")
  all.scripts.OnClick(all)
  out[#out + 1] = tostring(searched)                                   -- both names, exact
  local one = findButton("Search")
  one.scripts.OnClick(one)
  out[#out + 1] = tostring(searched and searched:find("^Profession Toolkit Forever:Item99910%d$") ~= nil)
  -- Without Auctionator: Blizzard's search box, first item.
  Auctionator = nil
  local typed, started
  AuctionHouseFrame.SearchBar = { SearchBox = { SetText = function(_, t) typed = t end },
    StartSearch = function() started = true end }
  all.scripts.OnClick(all)
  out[#out + 1] = tostring(typed) .. "/" .. tostring(started)          -- Item999101/true
  -- Closing the auction house puts it back.
  AuctionHouseFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  out[#out + 1] = floatShown()                                         -- false
  AuctionHouseFrame = nil

  for id in pairs(db.queues) do db.queues[id] = nil end
  for i = 1, 6 do RunTimers() end
  if win and win:IsShown() then ptf.ToggleQueueWindow() end
  return table.concat(out, ",")
end""")(PTF)
check("where to get it: floats when dragged out or at the AH, Re-attach, AH search with Auctionator or Blizzard, prices",
      float == "false,true,false/true/false/true,false/false,true/true/false,true,true,Profession Toolkit Forever:Item999101+Item999102,true,Item999101/true,false", float)

# Detached, then a reload: the floating window fills before the queue window exists
detached_reload = rt.eval("""function(ptf)
  local db = ptf.db
  for id in pairs(db.queues) do db.queues[id] = nil end
  db.queues[980] = { id = 980, creator = ptf.playerKey, recipeID = 7101, recipeName = "Needs Stuff",
    count = 1, crafted = 0, reagents = { { itemID = 999201, perCraft = 3 } }, created = 100, icon = 1, outputItemID = 7102 }
  db.settings.sourcesDetached = true
  local savedCards = ptf.SourcesCardsForTests()
  local ok, problem = pcall(ptf.UpdateSourcesForTests, true)
  db.settings.sourcesDetached = false
  ptf.SourcesCardsForTests(savedCards)
  db.queues[980] = nil
  if ProfessionToolkitForeverSourcesWindow then ProfessionToolkitForeverSourcesWindow:Hide() end
  return tostring(ok) .. (ok and "" or (":" .. tostring(problem)))
end""")(PTF)
check("where to get it: detached before the queue window is built (after a reload) gives no error", detached_reload == "true", detached_reload)

# Bank-it advanced mode: a material button opens a pick list; All buttons unchanged
advanced = rt.eval("""function(bif)
  local out = {}
  local db = bif.db
  for b = 0, 7 do containers[b] = {} end
  containers[0][1] = { itemID = 2589, stackCount = 20 }   -- Linen Cloth
  containers[0][2] = { itemID = 2592, stackCount = 5 }    -- Wool Cloth
  containers[0][3] = { itemID = 4306, stackCount = 3 }    -- Silk Cloth
  containers[0][4] = { itemID = 2770, stackCount = 7 }    -- Copper Ore (not cloth)
  local savedContext, savedStart = bif.context, bif.StartJob
  bif.context = "bank"
  local started
  bif.StartJob = function(jobMode, matcher, label)
    local ids = {}
    for _, id in ipairs({ 2589, 2592, 4306, 2770 }) do
      if matcher(id) then ids[#ids + 1] = id end
    end
    started = jobMode .. ":" .. table.concat(ids, "+")
  end
  -- A material button and an All button from the real panel.
  local cloth, all
  for _, button in ipairs(bif.MainButtons or {}) do
    if button.sub and not cloth and button.matcher(2589) and button.matcher(4306) and not button.matcher(2770) then cloth = button end
    if not button.sub and not all then all = button end
  end
  out[#out + 1] = tostring(cloth ~= nil and all ~= nil)
  -- Off: the material button moves everything, as before.
  db.advancedMode = nil
  cloth.scripts.OnClick(cloth, "LeftButton")
  out[#out + 1] = tostring(started)
  -- On: it opens the list instead, nothing ticked, button greyed.
  started = nil
  bif.SetAdvancedMode(true)
  cloth.scripts.OnClick(cloth, "LeftButton")
  local picker = BankItForeverPicker
  local rows, shown = bif.Picker.RowsForTests()
  out[#out + 1] = tostring(started) .. "/" .. tostring(picker:IsShown()) .. "/" .. #shown
  out[#out + 1] = tostring(rows[1].box:GetChecked()) .. "/" .. tostring(picker.action.enabled)
  -- Tick Wool only and put in: only Wool moves.
  for _, row in ipairs(rows) do
    if row.itemID == 2592 then row.box:SetChecked(true); row.box.scripts.OnClick(row.box) end
  end
  out[#out + 1] = tostring(picker.action.enabled)
  picker.action.scripts.OnClick(picker.action)
  out[#out + 1] = tostring(started)
  -- All ticks every listed item (and selects only; it doesn't move).
  started = nil
  picker.allBox:SetChecked(true); picker.allBox.scripts.OnClick(picker.allBox)
  out[#out + 1] = tostring(started)
  picker.action.scripts.OnClick(picker.action)
  out[#out + 1] = tostring(started)
  -- Right-click: the bank side; nothing there, so it says so.
  cloth.scripts.OnClick(cloth, "RightButton")
  rows, shown = bif.Picker.RowsForTests()
  out[#out + 1] = #shown .. "/" .. tostring(picker.empty:IsShown()) .. "/" .. tostring(picker.empty:GetText())
  -- Items that leave the bags drop off the list.
  cloth.scripts.OnClick(cloth, "LeftButton")
  containers[0][1] = nil
  bif.Picker.Refresh()
  rows, shown = bif.Picker.RowsForTests()
  out[#out + 1] = tostring(#shown)
  -- All buttons still move everything with advanced mode on.
  started = nil
  all.scripts.OnClick(all, "LeftButton")
  out[#out + 1] = tostring(started ~= nil and started:find("^deposit:") ~= nil)
  -- Closing the bank closes the list.
  bif.OnContextChanged(nil)
  out[#out + 1] = tostring(picker:IsShown())
  bif.SetAdvancedMode(false)
  bif.context, bif.StartJob = savedContext, savedStart
  for b = 0, 7 do containers[b] = {} end
  return table.concat(out, ",")
end""")(BIF)
check("bank-it advanced mode: pick list on material buttons, only ticked items move, All unchanged",
      advanced == "true,deposit:2589+2592+4306,nil/true/3,false/false,true,deposit:2592,nil,deposit:2589+2592+4306,0/true/No Tailoring: Cloth in the bank.,2,true,false", advanced)

printed = [m for m in rt.eval("printed").values() if "error" in m.lower()]
check("chat: no error messages printed", not printed, printed[:3])

failed = results.count(False)
print("\n%d checks, %d failed" % (len(results), failed))
sys.exit(1 if failed else 0)
