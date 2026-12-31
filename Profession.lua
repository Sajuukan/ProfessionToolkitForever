local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Profession window
-- Queue button and count box on the profession window, the
-- profession list per character, and Craft-it.
-- The profession UI loads on demand, so everything here waits
-- until ProfessionsFrame exists.
-- ============================================================

ns.Profession = {}

local Profession = ns.Profession
local controlsBuilt = false

-- ============================================================
-- Selected recipe
-- ============================================================

local function GetSchematicForm()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    return page and page.SchematicForm
end

function Profession.GetSelectedRecipeID()
    local form = GetSchematicForm()
    if not form or not form.GetRecipeInfo then
        return nil
    end
    local ok, info = pcall(form.GetRecipeInfo, form)
    if ok and type(info) == "table" then
        return info.recipeID
    end
    return nil
end

function Profession.IsOpen()
    return ProfessionsFrame ~= nil and ProfessionsFrame:IsShown()
end

-- ============================================================
-- Profession list per character
-- ============================================================

local function RecordProfession()
    if not C_TradeSkillUI.GetBaseProfessionInfo then
        return
    end
    local info = C_TradeSkillUI.GetBaseProfessionInfo()
    local professionID = type(info) == "table" and ns.SafeNumber(info.professionID)
    if professionID and professionID > 0 and info.professionName then
        local record = ns.GetCharacter(ns.playerKey)
        record.professions[professionID] = info.professionName
    end
end

-- ============================================================
-- Queue controls
-- ============================================================

local function BuildControls()
    if controlsBuilt or not ProfessionsFrame then
        return
    end
    local page = ProfessionsFrame.CraftingPage
    if not page then
        return
    end
    controlsBuilt = true

    -- Reads like a sentence: [Create queue of] [ 5 ] or [Add to queue] [ 5 ].
    local countBox = ns.UI.CreateNumberBox(page, 34, 1)

    local queueButton = ns.UI.CreateStyledButton(
        page,
        L["Create queue of"],
        110,
        22,
        function()
            local recipeID = Profession.GetSelectedRecipeID()
            if not recipeID then
                ns.Print(L["select a recipe first."])
                return
            end
            ns.Queue.Add(recipeID, Profession.countBox:GetCount())
            Profession.ResetQueueCount()
            Profession.UpdateQueueButton()
        end
    )

    -- The box sits beside Track Recipe; the button to its left.
    local form = page.SchematicForm
    local trackBox = form and (form.TrackRecipeCheckbox or form.TrackRecipeCheckBox)
    if trackBox then
        countBox:SetPoint("RIGHT", trackBox, "LEFT", -12, 0)
    elseif form then
        countBox:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 180, 10)
    else
        countBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -200, 40)
    end
    queueButton:SetPoint("RIGHT", countBox, "LEFT", -8, 0)

    queueButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Profession Toolkit")
        local recipeID = Profession.GetSelectedRecipeID()
        local existing = recipeID and ns.Queue.FindOwn(recipeID)
        if existing then
            GameTooltip:AddLine(string.format(L["Adds the number in the box to your %s queue (now x%d)."], existing.recipeName, existing.count - existing.crafted), 1, 1, 1, true)
        else
            GameTooltip:AddLine(L["Starts a queue to craft this recipe the number of times in the box."], 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    queueButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    Profession.queueButton = queueButton
    Profession.countBox = countBox

    -- Showing another recipe puts the box back to 1, so a number
    -- typed for one recipe doesn't carry over to the next.
    if form and hooksecurefunc and type(form.Init) == "function" then
        hooksecurefunc(form, "Init", function()
            Profession.CheckRecipeChanged()
        end)
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected", function()
            Profession.CheckRecipeChanged()
        end, Profession)
    end
    Profession.lastRecipeID = Profession.GetSelectedRecipeID()
    Profession.UpdateQueueButton()
end

-- "Create queue of" for a recipe you haven't queued, "Add to queue"
-- when you have; the button fits its text so the box stays beside it.
function Profession.UpdateQueueButton()
    local button = Profession.queueButton
    if not button then
        return
    end
    local recipeID = Profession.GetSelectedRecipeID()
    local label = (recipeID and ns.Queue.FindOwn(recipeID)) and L["Add to queue"] or L["Create queue of"]
    button:SetText(label)
    local fontString = button:GetFontString()
    local textWidth = fontString and fontString:GetStringWidth() or 90
    button:SetWidth(math.max(90, math.ceil(textWidth) + 28))
end

ns.OnMessage("PTF_QUEUES_CHANGED", function()
    Profession.UpdateQueueButton()
end)

-- ============================================================
-- Queue count box resets
-- Back to 1 after Queue is clicked and when another recipe is shown.
-- ============================================================

function Profession.ResetQueueCount()
    local box = Profession.countBox
    if box then
        box:ClearFocus()
        box:SetText("1")
    end
end

function Profession.CheckRecipeChanged()
    local recipeID = Profession.GetSelectedRecipeID()
    if recipeID and recipeID ~= Profession.lastRecipeID then
        Profession.lastRecipeID = recipeID
        Profession.ResetQueueCount()
        Profession.EndHoldIfOtherRecipe(recipeID)
        Profession.UpdateQueueButton()
        -- Craft-it reads "Craft N" on the card for the recipe showing.
        ns.Fire("PTF_REFRESH")
    end
end

-- True when the profession window is open on this recipe.
function Profession.IsShowingRecipe(recipeID)
    return Profession.IsOpen() and Profession.GetSelectedRecipeID() == recipeID
end

-- ============================================================
-- Craft count box
-- The game's "how many to craft" box beside Create. Craft-it fills
-- it with the number still queued, so Create makes that many.
-- The game's own SetupMultipleInputBox puts the box back to 1 each
-- time the page refreshes (every few seconds, in Forever and in
-- retail alike). While the number is held, the addon runs straight
-- after that function and puts the queued number back, so the box
-- doesn't flicker. The hold ends when you click Create or Create
-- All, change the box yourself, or pick another recipe.
-- ============================================================

local hold = nil          -- { queue = queue }
local applying = false
local hookedBox = nil
local hookedPage = nil

local function GetCraftCountBox()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    local box = type(page) == "table" and page.CreateMultipleInputBox
    if type(box) == "table" and (box.SetValue or box.SetText) then
        return box
    end
    return nil
end

local function EndHold(reason)
    if hold then
        ns.Debug.Log("  -> craft count hold ended: " .. reason)
    end
    hold = nil
end

function Profession.EndHoldIfOtherRecipe(recipeID)
    if hold and hold.queue.recipeID ~= recipeID then
        EndHold("another recipe")
    end
end

local function Remaining(queue)
    return math.max(1, math.floor(queue.count - queue.crafted))
end

local function BoxState(box)
    local value = box.GetValue and select(2, pcall(box.GetValue, box))
    return "value=" .. tostring(value)
        .. " min=" .. tostring(rawget(box, "min"))
        .. " max=" .. tostring(rawget(box, "max"))
end

-- Where a call came from, for the debug log.
local function Caller(lines)
    if type(debugstack) ~= "function" then
        return "?"
    end
    local ok, stack = pcall(debugstack, 4, lines or 3, 0)
    if not ok or type(stack) ~= "string" then
        return "?"
    end
    stack = stack:gsub("Interface/AddOns/", ""):gsub("\n", " | ")
    return stack:sub(1, 600)
end

function Profession.SetCraftCount(
    recipeID,
    count
)
    if not Profession.IsOpen() or Profession.GetSelectedRecipeID() ~= recipeID then
        return false
    end
    local box = GetCraftCountBox()
    if not box then
        ns.Debug.Log("  -> no craft count box on the crafting page")
        return false
    end
    count = math.max(1, math.floor(count or 1))
    applying = true
    if box.SetValue then
        pcall(box.SetValue, box, count)
    else
        pcall(box.SetText, box, tostring(count))
    end
    applying = false
    return true
end

-- Runs straight after the game's SetupMultipleInputBox.
local function AfterGameSetup()
    if not hold then
        return
    end
    local queue = hold.queue
    if Profession.GetSelectedRecipeID() ~= queue.recipeID then
        EndHold("another recipe")
        return
    end
    Profession.SetCraftCount(queue.recipeID, Remaining(queue))
    if ns.Debug.IsOn() then
        local box = GetCraftCountBox()
        ns.Debug.Log("  -> game reset the craft count; put back " .. Remaining(queue)
            .. (box and ("  [" .. BoxState(box) .. "]") or "")
            .. "  refresh from " .. Caller(8))
    end
end

local function HookUserControl(frame, reason)
    if type(frame) == "table" and frame.HookScript then
        pcall(frame.HookScript, frame, "OnMouseDown", function()
            EndHold(reason)
        end)
    end
end

-- Once per page and box: follow the game's resets, and stop holding
-- as soon as you click Create, Create All, the box or its arrows.
local function HookCraftCount(box)
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if not hooksecurefunc then
        return
    end
    if type(page) == "table" and hookedPage ~= page and type(page.SetupMultipleInputBox) == "function" then
        hookedPage = page
        hooksecurefunc(page, "SetupMultipleInputBox", AfterGameSetup)
        HookUserControl(page.CreateButton, "Create clicked")
        HookUserControl(page.CreateAllButton, "Create All clicked")
    end
    if hookedBox ~= box then
        hookedBox = box
        HookUserControl(box, "you clicked the box")
        HookUserControl(box.IncrementButton, "you clicked an arrow")
        HookUserControl(box.DecrementButton, "you clicked an arrow")
        if box.HookScript then
            pcall(box.HookScript, box, "OnEditFocusGained", function()
                EndHold("you typed in the box")
            end)
        end
    end
end

-- After Craft-it the recipe is selected a moment later, so keep
-- trying for a few seconds, then hold the number.
local function FillCraftCountWhenSelected(queue)
    if not (C_Timer and C_Timer.After) then
        return
    end
    EndHold("new Craft-it")
    local tries = 0
    local function Try()
        tries = tries + 1
        if Profession.SetCraftCount(queue.recipeID, Remaining(queue)) then
            local box = GetCraftCountBox()
            if box then
                HookCraftCount(box)
                ns.Debug.Log("  -> craft count set to " .. Remaining(queue) .. " and held  [" .. BoxState(box) .. "]")
            end
            hold = { queue = queue }
            return
        end
        if tries < 15 then
            C_Timer.After(0.2, Try)
        end
    end
    C_Timer.After(0.1, Try)
end

-- ============================================================
-- Craft-it
-- Window closed: OpenRecipe opens it on the recipe.
-- Window on this profession's recipe list: select it there.
-- Anything else (another profession's tab, the Overview tab, or the
-- recipe not selected after a moment): clear the loaded profession
-- and OpenRecipe in the same click; if that did not open it, ask
-- for a second click.
-- ============================================================

-- The debug log (build 71309) showed OpenRecipe works once no
-- profession is loaded, even with the window still open on its
-- Overview tab. If the recipe is not selected half a second later,
-- ask for a second click (by then nothing is loaded, so it works).
local function CloseThenOpen(
    queue,
    info
)
    local Log = ns.Debug.Log
    Log("  -> close the loaded profession, then OpenRecipe in the same click")
    Profession.keepQueueWindowOpen = true
    if C_TradeSkillUI.CloseTradeSkill then
        C_TradeSkillUI.CloseTradeSkill()
    end
    C_TradeSkillUI.OpenRecipe(queue.recipeID)

    if not (C_Timer and C_Timer.After) then
        return
    end
    C_Timer.After(0.5, function()
        Profession.keepQueueWindowOpen = nil
        if Profession.IsOpen() and Profession.GetSelectedRecipeID() == queue.recipeID then
            Log("  -> opened and selected in one click")
            ns.HideQueueNotice()
            return
        end
        Log("  -> not opened: ask for 2nd click  [" .. (ns.Debug.IsOn() and ns.Debug.Snapshot() or "") .. "]")
        local message = string.format(L["Click Craft-it again to open %s."], tostring(queue.professionName or L["the recipe"]))
        ns.Print(message)
        ns.ShowQueueNotice(message, 15)
    end)
end

function Profession.CraftIt(queue)
    if InCombatLockdown() then
        ns.Print(L["not available in combat."])
        return
    end

    local info = C_TradeSkillUI.GetBaseProfessionInfo()
    local Log = ns.Debug.Log
    if ns.Debug.IsOn() then
        Log("Craft-it " .. tostring(queue.recipeName) .. " (profession " .. tostring(queue.professionID) .. ")  [" .. ns.Debug.Snapshot() .. "]")
    end
    FillCraftCountWhenSelected(queue)

    -- The Professions book (first side tab) sits where the profession
    -- window was, while that profession stays open behind it, so
    -- OpenRecipe does nothing. Close the profession, then click again.
    -- After that close the client still reports a profession as ready,
    -- but with ID 0 and no name, so only a real profession counts.
    local book = ProfessionsBookFrame
    local openBehind = type(info) == "table" and ns.SafeNumber(info.professionID) or 0
    if type(book) == "table" and book.IsShown and book:IsShown() and openBehind > 0 then
        Log("  -> book shown with a profession behind it")
        CloseThenOpen(queue, info)
        return
    end

    if not Profession.IsOpen() then
        Log("  -> profession window closed: OpenRecipe")
        C_TradeSkillUI.OpenRecipe(queue.recipeID)
        return
    end

    -- Window open on its overview page (no profession loaded, as on
    -- the "Professions" tab): nothing to close, so open the recipe.
    if openBehind == 0 then
        Log("  -> window open with no profession loaded: OpenRecipe")
        C_TradeSkillUI.OpenRecipe(queue.recipeID)
        return
    end

    local openProfession = type(info) == "table" and info.professionID
    local page = ProfessionsFrame.CraftingPage
    local list = type(page) == "table" and page.RecipeList
    local onRecipeList = type(page) == "table" and page:IsShown() and type(list) == "table" and list.SelectRecipe ~= nil
    local recipeInfo = C_TradeSkillUI.GetRecipeInfo(queue.recipeID)

    if openProfession == queue.professionID and onRecipeList and recipeInfo then
        Log("  -> same profession, recipe list shown: SelectRecipe")
        list:SelectRecipe(recipeInfo, true)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.3, function()
                if Profession.IsOpen() and Profession.GetSelectedRecipeID() ~= queue.recipeID then
                    Log("  -> recipe not selected after 0.3s")
                    CloseThenOpen(queue, info)
                end
            end)
        end
        return
    end

    Log("  -> another profession, or a page other than the recipe list")
    CloseThenOpen(queue, info)
end

-- ============================================================
-- Craft N (Craft-it's second click)
-- With the recipe showing, crafts what is left of the queue: puts
-- the number in the game's craft count box and clicks the game's own
-- Create button, so the game picks the reagents just as when you
-- click Create yourself. It must come from a click, which it does.
-- ============================================================

function Profession.CraftQueued(queue)
    if InCombatLockdown() then
        ns.Print(L["not available in combat."])
        return
    end
    local remaining = Remaining(queue)
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    local create = type(page) == "table" and page.CreateButton
    Profession.SetCraftCount(queue.recipeID, remaining)
    ns.Debug.Log("Craft " .. remaining .. " " .. tostring(queue.recipeName))
    if type(create) == "table" and create.Click then
        if create.IsEnabled and not create:IsEnabled() then
            ns.Print(string.format(L["can't craft %s right now. Check the recipe in the profession window."], tostring(queue.recipeName)))
            return
        end
        create:Click()
        return
    end
    if C_TradeSkillUI.CraftRecipe then
        C_TradeSkillUI.CraftRecipe(queue.recipeID, remaining)
    end
end

-- ============================================================
-- Craft All
-- One press does one step for this character's queues: accepts a
-- "Replace enchant?" box if one is showing (only with the setting
-- on), otherwise opens the next craftable recipe or, when it's
-- showing, crafts what's left of it.
-- Sub-queues come first (their crafts feed the queue above), then
-- oldest first. Every step comes from the player's press: the game
-- needs a real click to start each craft.
-- ============================================================

-- The game's "Replace enchant?" boxes: the profession window's own
-- (REPLACE_TRADESKILL_ENCHANT, seen on Forever 1.60.1) and the older
-- one for enchants applied outside it.
local REPLACE_ENCHANT_POPUPS = {
    REPLACE_TRADESKILL_ENCHANT = true,
    REPLACE_ENCHANT = true,
}

-- The game's "Replace enchant?" box, if showing.
function Profession.FindReplaceEnchantPopup()
    for index = 1, (STATICPOPUP_NUMDIALOGS or 4) do
        local popup = _G["StaticPopup" .. index]
        if type(popup) == "table" and popup.IsShown and popup:IsShown() and REPLACE_ENCHANT_POPUPS[popup.which] then
            local accept = _G["StaticPopup" .. index .. "Button1"] or popup.button1
            if type(accept) == "table" and accept.Click then
                return popup, accept
            end
        end
    end
    return nil
end

local function AcceptReplaceEnchant()
    local _, accept = Profession.FindReplaceEnchantPopup()
    if accept then
        ns.Debug.Log("Craft All: accept Replace enchant")
        accept:Click()
        return true
    end
    return false
end

-- True while a craft (or a batch of them) is under way.
local function IsCrafting()
    local tradeSkill = C_TradeSkillUI
    if tradeSkill.IsRecipeRepeating and tradeSkill.IsRecipeRepeating() then
        return true
    end
    if UnitCastingInfo then
        local name = UnitCastingInfo("player")
        if name ~= nil and not ns.IsSecret(name) then
            return true
        end
    end
    return false
end

-- The queue Craft All works on next, or nil: this character's queues
-- with everything in the bags, sub-queues first (deepest first),
-- then oldest first.
function Profession.NextCraftAllQueue()
    local status = ns.Queue.EvaluateCreator(ns.playerKey)
    local ready = {}
    for _, queue in ipairs(ns.Queue.ListOwn()) do
        local entry = status[queue.id]
        if entry and entry.state == "bags" and queue.count > queue.crafted then
            ready[#ready + 1] = queue
        end
    end
    table.sort(ready, function(a, b)
        local depthA = a.parentID and (a.depth or 1) or 0
        local depthB = b.parentID and (b.depth or 1) or 0
        if depthA ~= depthB then
            return depthA > depthB
        end
        if a.created ~= b.created then
            return a.created < b.created
        end
        return a.id < b.id
    end)
    return ready[1]
end

-- For a craft button press (Craft All or a queue's Craft-it / Craft N)
-- while a "Replace enchant?" box is showing: accepts it with the
-- setting on, otherwise leaves it for the player. Returns true when
-- the press was used for the box.
function Profession.HandleReplaceEnchantPress()
    if not Profession.FindReplaceEnchantPopup() then
        return false
    end
    if ns.db.settings.autoReplaceEnchant then
        AcceptReplaceEnchant()
    else
        ns.Print(L["answer the \"Replace enchant?\" box first, or turn on accepting it with the Craft buttons in the options."])
    end
    return true
end

function Profession.CraftAll()
    if InCombatLockdown() then
        ns.Print(L["not available in combat."])
        return
    end
    if Profession.HandleReplaceEnchantPress() then
        return
    end
    if IsCrafting() then
        ns.Print(L["still crafting. Press Craft All again when it finishes."])
        return
    end
    local queue = Profession.NextCraftAllQueue()
    if not queue then
        if #ns.Queue.ListOwn() > 0 then
            ns.Print(L["nothing is ready to craft yet. Gather the materials into your bags first."])
        else
            ns.Print(L["no queues to craft."])
        end
        return
    end
    if Profession.IsShowingRecipe(queue.recipeID) then
        ns.HideQueueNotice()
        Profession.CraftQueued(queue)
        return
    end
    Profession.CraftIt(queue)
    ns.ShowQueueNotice(string.format(L["Press Craft All again to craft %s."], tostring(queue.recipeName)), 10)
end

-- Text for the button's tooltip: what the next press does.
function Profession.CraftAllNextStep()
    if Profession.FindReplaceEnchantPopup() then
        if ns.db.settings.autoReplaceEnchant then
            return L["Accept the \"Replace enchant?\" box."]
        end
        return L["Answer the \"Replace enchant?\" box first."]
    end
    local queue = Profession.NextCraftAllQueue()
    if not queue then
        return nil
    end
    local remaining = queue.count - queue.crafted
    if Profession.IsShowingRecipe(queue.recipeID) then
        return string.format(L["Craft %d %s."], remaining, tostring(queue.recipeName))
    end
    return string.format(L["Open %s."], tostring(queue.recipeName))
end

-- The box doesn't come with a press, so it can't be accepted for the
-- player (the game blocks it: "Interface action failed because of an
-- AddOn"). Only refresh, so Craft All is ready to accept it.
local function OnReplaceEnchant()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            ns.Fire("PTF_QUEUES_CHANGED")
        end)
    else
        ns.Fire("PTF_QUEUES_CHANGED")
    end
end

-- ============================================================
-- Events
-- ============================================================

ns.On("ADDON_LOADED", function(loadedName)
    if loadedName == "Blizzard_Professions" then
        BuildControls()
    end
end)

ns.On("PLAYER_LOGIN", function()
    BuildControls()
end)

ns.On("TRADE_SKILL_SHOW", function()
    BuildControls()
    RecordProfession()
    ns.Fire("PTF_PROFESSION_SHOWN")
end)

ns.On("TRADE_SKILL_CLOSE", function()
    Profession.lastRecipeID = nil
    ns.Fire("PTF_PROFESSION_HIDDEN")
end)

ns.On("TRADE_SKILL_LIST_UPDATE", function()
    RecordProfession()
    Profession.CheckRecipeChanged()
end)

ns.On("REPLACE_ENCHANT", OnReplaceEnchant)
ns.On("REPLACE_TRADESKILL_ENCHANT", OnReplaceEnchant)

-- In case the event isn't sent: notice the box itself being shown,
-- so Craft All is ready to accept it. A post-hook runs after
-- Blizzard's code and changes nothing in it.
if hooksecurefunc and StaticPopup_Show then
    hooksecurefunc("StaticPopup_Show", function(which)
        if REPLACE_ENCHANT_POPUPS[which] then
            OnReplaceEnchant()
        end
    end)
end
