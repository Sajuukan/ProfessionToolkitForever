local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - UI helpers
-- Shared builders for panels, buttons, text, number boxes and
-- scroll areas, plus item name and color helpers.
-- ============================================================

ns.UI = {}

local COLOR_GOOD = "|cff40ff40"
local COLOR_WARN = "|cffffd200"
local COLOR_BAD = "|cffff4040"
local COLOR_DIM = "|cffbbbbbb"

ns.UI.COLOR_GOOD = COLOR_GOOD
ns.UI.COLOR_WARN = COLOR_WARN
ns.UI.COLOR_BAD = COLOR_BAD
ns.UI.COLOR_DIM = COLOR_DIM

-- ============================================================
-- Panel
-- ============================================================

function ns.UI.CreatePanel(
    frameName,
    parent,
    width,
    height,
    titleText
)
    local ok, frame = pcall(
        CreateFrame,
        "Frame",
        frameName,
        parent or UIParent,
        "BasicFrameTemplateWithInset"
    )
    if not ok or not frame then
        frame = CreateFrame(
            "Frame",
            frameName,
            parent or UIParent,
            "BackdropTemplate"
        )
        if frame.SetBackdrop then
            frame:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true,
                tileSize = 32,
                edgeSize = 32,
                insets = { left = 8, right = 8, top = 8, bottom = 8 },
            })
        end
        local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        closeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    end

    frame:SetSize(width, height)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", frame, "TOP", 0, -6)
    title:SetText(titleText or "")
    frame.titleLabel = title

    return frame
end

function ns.UI.MakeMovable(
    frame,
    onStopped
)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if onStopped then
            onStopped(self)
        end
    end)
end

-- ============================================================
-- Buttons, text and number box
-- ============================================================

function ns.UI.CreateButton(
    parent,
    labelText,
    width,
    onClick
)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(labelText)
    button:SetScript("OnClick", function(self)
        if InCombatLockdown() then
            ns.Print(L["not available in combat."])
            return
        end
        onClick(self)
    end)
    return button
end

function ns.UI.CreateText(
    parent,
    fontTemplate,
    width
)
    fontTemplate = fontTemplate or "GameFontHighlightSmall"
    local label = parent:CreateFontString(nil, "OVERLAY", fontTemplate)
    label:SetJustifyH("LEFT")
    -- Follows the skin: gold "Normal" fonts as titles, "Disable"
    -- as greyed text, the rest as body text.
    local colors = ns.UI.COLORS
    if fontTemplate:find("Disable") then
        ns.UI.SetTextRole(label, colors.DISABLED)
    elseif fontTemplate:find("Normal") then
        ns.UI.SetTextRole(label, colors.TITLE)
    else
        ns.UI.SetTextRole(label, colors.TEXT)
    end
    if width then
        label:SetWidth(width)
        label:SetWordWrap(true)
    end
    return label
end

function ns.UI.CreateNumberBox(
    parent,
    width,
    defaultValue
)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(3)
    box:SetJustifyH("CENTER")
    box:SetText(tostring(defaultValue or 1))
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    function box:GetCount()
        local value = tonumber(self:GetText())
        if not value or value < 1 then
            value = 1
            self:SetText("1")
        end
        return math.floor(value)
    end

    return box
end

-- ============================================================
-- Scroll area (content height is set by the caller)
-- ============================================================

function ns.UI.CreateScrollArea(
    parent,
    width,
    height
)
    -- The modern thin scrollbar (as on the Options pages) when the
    -- client has it, the classic one otherwise.
    local ok, scrollFrame = pcall(CreateFrame, "ScrollFrame", nil, parent, "ScrollFrameTemplate")
    if not ok or not scrollFrame then
        scrollFrame = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    end
    scrollFrame:SetSize(width, height)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(width, 1)
    scrollFrame:SetScrollChild(content)

    return scrollFrame, content
end

-- Shows the scrollbar only when the content is taller than the area.
function ns.UI.UpdateScrollBar(
    scrollFrame,
    contentHeight
)
    local bar = scrollFrame.ScrollBar
    if type(bar) ~= "table" or not bar.Show then
        return
    end
    if contentHeight > scrollFrame:GetHeight() + 1 then
        bar:Show()
    else
        scrollFrame:SetVerticalScroll(0)
        bar:Hide()
    end
end

-- ============================================================
-- Row pool: reusable row frames inside a scroll content frame
-- ============================================================

function ns.UI.CreateRowPool(
    content,
    buildRow
)
    local pool = {
        rows = {},
        used = 0,
    }

    function pool:Reset()
        for index = 1, #self.rows do
            self.rows[index]:Hide()
        end
        self.used = 0
    end

    function pool:Acquire()
        self.used = self.used + 1
        local row = self.rows[self.used]
        if not row then
            row = buildRow(content)
            self.rows[self.used] = row
        end
        row:Show()
        return row
    end

    return pool
end

-- ============================================================
-- Items
-- ============================================================

function ns.UI.ItemName(itemID)
    local name
    if C_Item.GetItemNameByID then
        name = C_Item.GetItemNameByID(itemID)
    end
    if not name and C_Item.GetItemInfo then
        name = C_Item.GetItemInfo(itemID)
    end
    if not name then
        if C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(itemID)
        end
        return string.format(L["item %s"], tostring(itemID))
    end
    return name
end

-- Money as gold/silver/copper with coin icons. The global
-- GetCoinTextureString is missing on Forever (build 71309); the
-- modern one lives in C_CurrencyInfo.
function ns.UI.FormatMoney(copper)
    copper = math.floor(copper or 0)
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        local ok, text = pcall(C_CurrencyInfo.GetCoinTextureString, copper)
        if ok and text then
            return text
        end
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local rest = copper % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = "|cffffd700" .. gold .. "g|r"
    end
    if silver > 0 then
        parts[#parts + 1] = "|cffc7c7cf" .. silver .. "s|r"
    end
    if rest > 0 or #parts == 0 then
        parts[#parts + 1] = "|cffeda55f" .. rest .. "c|r"
    end
    return table.concat(parts, " ")
end

-- Refresh any open UI once item names arrive from the server.
ns.On("ITEM_DATA_LOAD_RESULT", function()
    ns.Fire("PTF_REFRESH")
end)

-- ============================================================
-- Styled look (approved mockup): dark panels, bronze borders,
-- gold headers, red buttons with gold text.
-- ============================================================

local WHITE = "Interface\\Buttons\\WHITE8x8"
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

ns.UI.COLORS = {
    WINDOW = { 0.078, 0.067, 0.051, 0.97 },
    BORDER = { 0.353, 0.290, 0.196, 1 },
    STRIP = { 0.133, 0.106, 0.075, 1 },
    CARD = { 0.110, 0.094, 0.075, 1 },
    CARD_BORDER = { 0.290, 0.235, 0.157, 1 },
    CARD_STRIP = { 0.165, 0.129, 0.094, 1 },
    BUTTON = { 0.431, 0.059, 0.059, 1 },
    BUTTON_BORDER = { 0.780, 0.612, 0.227, 1 },
    BUTTON_OFF = { 0.227, 0.227, 0.227, 1 },
    BUTTON_OFF_BORDER = { 0.361, 0.361, 0.361, 1 },
    ICON_BORDER = { 0.541, 0.439, 0.267, 1 },
    BAR_BACK = { 0, 0, 0, 1 },
    GOLD = { 1, 0.82, 0 },
    GREEN = { 0.3, 1, 0.3 },
    ORANGE = { 1, 0.72, 0.3 },
    RED = { 1, 0.42, 0.42 },
    GRAY = { 0.73, 0.73, 0.73 },
    -- Text roles (Default = the game's own font colours).
    TEXT = { 1, 1, 1 },
    TITLE = { 1, 0.82, 0 },
    RECIPE = { 1, 0.82, 0 },   -- recipe names on the cards
    SECTION = { 1, 0.82, 0 },
    DISABLED = { 0.5, 0.5, 0.5 },
}

local C = ns.UI.COLORS

-- ============================================================
-- Skinned parts
-- Every part drawn from a colour above is remembered here, so a
-- skin change (Skin.lua) can recolour it in place. The colour
-- tables themselves are updated by Skin.lua, so anything that
-- reads C at refresh time picks the skin up on its own.
-- ============================================================

local weak = { __mode = "k" }
local painted = {
    backdrops = setmetatable({}, weak),
    texts = setmetatable({}, weak),
    textures = setmetatable({}, weak),
    buttons = setmetatable({}, weak),
    closes = setmetatable({}, weak),
}

-- "|cffRRGGBB" for a colour role, for coloured words inside text.
function ns.UI.Code(
    color
)
    return string.format("|cff%02x%02x%02x", math.floor(color[1] * 255 + 0.5), math.floor(color[2] * 255 + 0.5), math.floor(color[3] * 255 + 0.5))
end

-- Text shadow follows the skin (off on light skins such as
-- Parchment); Default puts back the font's own shadow.
local function ApplyShadow(
    fontString
)
    if SkinItForever and SkinItForever.PaintText then
        SkinItForever:PaintText(fontString, nil, ns.Skin and ns.Skin.current)
    end
end

function ns.UI.SetTextRole(
    fontString,
    color
)
    painted.texts[fontString] = color
    fontString:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    ApplyShadow(fontString)
end

-- mode: "color" (SetColorTexture) or "vertex" (SetVertexColor).
function ns.UI.SetTextureRole(
    texture,
    color,
    mode
)
    painted.textures[texture] = { color = color, mode = mode }
    if mode == "vertex" then
        texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    else
        texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    end
end

-- A button inside one of our windows. kind: "primary" or "normal".
-- Buttons placed on the game's own windows are left alone.
function ns.UI.SkinnableButton(
    button,
    kind
)
    painted.buttons[button] = kind or "normal"
    if SkinItForever and ns.Skin then
        SkinItForever:SkinButton(button, ns.Skin.current, kind, addonName)
    end
    return button
end

-- Recolours everything remembered above with the current colours.
function ns.UI.Repaint()
    for frame, roles in pairs(painted.backdrops) do
        frame:SetBackdropColor(unpack(roles[1]))
        if roles[2] then
            frame:SetBackdropBorderColor(unpack(roles[2]))
        end
    end
    for fontString, color in pairs(painted.texts) do
        fontString:SetTextColor(color[1], color[2], color[3], color[4] or 1)
        ApplyShadow(fontString)
    end
    for texture, entry in pairs(painted.textures) do
        local color = entry.color
        if entry.mode == "vertex" then
            texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
        else
            texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
        end
    end
    if SkinItForever then
        local skin = ns.Skin and ns.Skin.current
        for button, kind in pairs(painted.buttons) do
            SkinItForever:SkinButton(button, skin, kind, addonName)
        end
        for button in pairs(painted.closes) do
            SkinItForever:SkinClose(button, skin)
        end
    end
end

function ns.UI.ApplyBackdrop(
    frame,
    background,
    border
)
    frame:SetBackdrop({
        bgFile = WHITE,
        edgeFile = border and WHITE or nil,
        edgeSize = border and 1 or nil,
    })
    frame:SetBackdropColor(unpack(background))
    if border then
        frame:SetBackdropBorderColor(unpack(border))
    end
    painted.backdrops[frame] = { background, border }
end

-- Standard Blizzard red button (UIPanelButtonTemplate).
function ns.UI.CreateStyledButton(
    parent,
    labelText,
    width,
    height,
    onClick
)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, height or 22)
    button:SetText(labelText or "")
    button:SetScript("OnClick", function(self)
        if InCombatLockdown() then
            ns.Print(L["not available in combat."])
            return
        end
        onClick(self)
    end)
    return button
end

-- Standard Blizzard close (X) button with our own click action.
function ns.UI.CreateCloseButton(
    parent,
    size,
    onClick
)
    local button = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    button:SetSize(size or 24, size or 24)
    button:SetScript("OnClick", function(self)
        onClick(self)
    end)
    painted.closes[button] = true
    if SkinItForever and ns.Skin then
        SkinItForever:SkinClose(button, ns.Skin.current)
    end
    return button
end

-- ============================================================
-- Step buttons (count arrows) drawn with the scrollbar's own
-- arrow art, turned to point left or right. The art is read
-- from a live scrollbar so it matches the client; known atlas
-- names and the classic arrow are fallbacks.
-- ============================================================

local STEP_ATLAS_CANDIDATES = {
    "minimal-scrollbar-arrow-top",
    "minimal-scrollbar-small-arrow-top",
}

local function AtlasExists(name)
    return type(name) == "string" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local stepAtlas

local function FindStepAtlas(scrollFrame)
    if stepAtlas ~= nil then
        return stepAtlas or nil
    end
    local bar = scrollFrame and scrollFrame.ScrollBar
    local back = type(bar) == "table" and bar.Back
    if type(back) == "table" and back.GetRegions then
        for _, region in ipairs({ back:GetRegions() }) do
            local atlas = region.GetAtlas and region:GetAtlas()
            if type(atlas) == "string" and atlas ~= "" then
                atlas = atlas:gsub("%-over$", ""):gsub("%-down$", ""):gsub("%-disabled$", "")
                if AtlasExists(atlas) then
                    stepAtlas = atlas
                    return atlas
                end
            end
        end
    end
    for _, name in ipairs(STEP_ATLAS_CANDIDATES) do
        if AtlasExists(name) then
            stepAtlas = name
            return name
        end
    end
    stepAtlas = false
    return nil
end

function ns.UI.CreateStepButton(
    parent,
    direction,
    scrollFrame,
    onClick
)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(18, 18)
    local texture = button:CreateTexture(nil, "ARTWORK")
    texture:SetPoint("CENTER")

    local atlas = FindStepAtlas(scrollFrame)
    local function Show(state)
        if atlas then
            local name = atlas
            if state and AtlasExists(atlas .. "-" .. state) then
                name = atlas .. "-" .. state
            end
            texture:SetAtlas(name, true)
        else
            texture:SetTexture(state == "down" and "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Down" or "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-Up")
            texture:SetSize(18, 18)
        end
        -- The art points up: turn it a quarter left or right.
        texture:SetRotation(direction == "left" and (math.pi / 2) or (-math.pi / 2))
    end
    Show(nil)

    button:SetScript("OnEnter", function()
        Show("over")
    end)
    button:SetScript("OnLeave", function()
        Show(nil)
    end)
    button:SetScript("OnMouseDown", function()
        Show("down")
    end)
    button:SetScript("OnMouseUp", function()
        Show("over")
    end)
    button:SetScript("OnClick", function(self)
        onClick(self)
    end)
    return button
end

-- A gold arrow texture; direction "left", "right" or "down".
function ns.UI.CreateArrow(
    parent,
    size,
    direction
)
    local arrow = parent:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(ARROW)
    arrow:SetSize(size, size)
    ns.UI.SetTextureRole(arrow, C.GOLD, "vertex")
    function arrow:PointTo(where)
        if where == "left" then
            self:SetRotation(math.pi)
        elseif where == "down" then
            self:SetRotation(-math.pi / 2)
        else
            self:SetRotation(0)
        end
    end
    arrow:PointTo(direction)
    return arrow
end

function ns.UI.CreateIcon(
    parent,
    size
)
    local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    holder:SetSize(size, size)
    ns.UI.ApplyBackdrop(holder, C.BAR_BACK, C.ICON_BORDER)
    local texture = holder:CreateTexture(nil, "ARTWORK")
    texture:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
    texture:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
    texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    holder.texture = texture
    return holder
end

function ns.UI.ItemIcon(itemID)
    local icon = itemID and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Window with a title strip and a red close button.
function ns.UI.CreateStyledWindow(
    frameName,
    parent,
    width,
    height,
    titleText
)
    local frame = CreateFrame("Frame", frameName, parent or UIParent, "BackdropTemplate")
    frame:SetSize(width, height)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    -- Same layer as Blizzard's windows (bank, mailbox, professions),
    -- and brought to the front when clicked, so windows stack the way
    -- you last touched them instead of this one always being on top.
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    ns.UI.ApplyBackdrop(frame, C.WINDOW, C.BORDER)

    local strip = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    strip:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    strip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    strip:SetHeight(30)
    ns.UI.ApplyBackdrop(strip, C.STRIP)

    local title = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", strip, "LEFT", 12, 0)
    title:SetText(titleText or "")
    ns.UI.SetTextRole(title, C.TITLE)
    frame.titleLabel = title

    local close = ns.UI.CreateCloseButton(strip, 26, function()
        frame:Hide()
    end)
    close:SetPoint("RIGHT", strip, "RIGHT", -2, 0)
    frame.closeButton = close
    return frame
end

-- Gold strip across the top of a card, with a title.
function ns.UI.CreateCardHeader(
    card,
    clickable
)
    local header = CreateFrame(clickable and "Button" or "Frame", nil, card, "BackdropTemplate")
    header:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
    header:SetHeight(26)
    ns.UI.ApplyBackdrop(header, C.CARD_STRIP)
    local text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ns.UI.SetTextRole(text, C.SECTION)
    header.text = text
    return header
end

-- Item tooltip on hover, for icons and reagent rows.
function ns.UI.SetItemTooltip(
    frame,
    getItemID
)
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function(self)
        local itemID = getItemID(self)
        if not itemID then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(itemID)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- ============================================================
-- Slider (same as Bank-it Forever's and Mailbox Forever's):
-- the game's Options slider when the client has it, the older
-- slider bar otherwise.
-- ============================================================

local function HasTemplate(
    template
)

    return C_XMLUtil and
           C_XMLUtil.GetTemplateInfo and
           C_XMLUtil.GetTemplateInfo(template) ~= nil

end

local SLIDER_BACKDROP = {

    bgFile   = "Interface\\Buttons\\UI-SliderBar-Background",
    edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
    tile     = true,
    tileSize = 8,
    edgeSize = 8,
    insets   = { left = 3, right = 3, top = 6, bottom = 6 },

}

-- ----------------------------------------------------------------------------
-- Game Slider
-- ----------------------------------------------------------------------------
--
-- The game's Options slider (thin bar, diamond handle, arrows at each end)
-- from its MinimalSliderWithSteppersTemplate. Returns nil if this client
-- lacks it or it does not set up as expected; the caller then builds the
-- older slider.
--
-- ----------------------------------------------------------------------------

local function CreateGameSlider(
    parent,
    title,
    width,
    options
)

    if not HasTemplate("MinimalSliderWithSteppersTemplate") or
       not MinimalSliderWithSteppersMixin or
       not MinimalSliderWithSteppersMixin.Event or
       not MinimalSliderWithSteppersMixin.Label then

        return nil

    end

    local valueFormat =
        options.format or "%.2f"

    local holder =
        CreateFrame(
            "Frame",
            nil,
            parent,
            "MinimalSliderWithSteppersTemplate"
        )

    holder:SetWidth(
        width
    )

    local steps =
        math.floor(
            (options.maxValue - options.minValue) / options.step + 0.5
        )

    local formatters = {

        [MinimalSliderWithSteppersMixin.Label.Right] = function(value)

            return string.format(
                valueFormat,
                value
            )

        end,

    }

    local ok =
        pcall(
            holder.Init,
            holder,
            options.minValue,
            options.minValue,
            options.maxValue,
            steps,
            formatters
        )

    if not ok or
       not holder.SetValue then

        holder:Hide()

        return nil

    end

    holder:RegisterCallback(
        MinimalSliderWithSteppersMixin.Event.OnValueChanged,
        function(_, value)

            if not holder.isUpdating and
               options.onChange then

                options.onChange(
                    math.floor(value / options.step + 0.5) * options.step
                )

            end

        end,
        holder
    )

    holder.Title =
        holder:CreateFontString(
            nil,
            "OVERLAY",
            "GameFontNormal"
        )

    holder.Title:SetPoint(
        "BOTTOMLEFT",
        holder,
        "TOPLEFT",
        0,
        4
    )

    holder.Title:SetText(
        title or ""
    )

    -- Sets the value without calling onChange (for refreshing the page).

    function holder:SetDisplayValue(
        value
    )

        self.isUpdating = true

        self:SetValue(
            value
        )

        self.isUpdating = false

    end

    return holder

end

function ns.UI:CreateSlider(
    parent,
    title,
    width,
    options
)

    local gameSlider =
        CreateGameSlider(
            parent,
            title,
            width,
            options
        )

    if gameSlider then
        return gameSlider
    end

    local slider =
        CreateFrame(
            "Slider",
            nil,
            parent,
            BackdropTemplateMixin and "BackdropTemplate" or nil
        )

    slider:SetOrientation(
        "HORIZONTAL"
    )

    slider:SetWidth(
        width
    )

    slider:SetHeight(
        17
    )

    if slider.SetBackdrop then

        slider:SetBackdrop(
            SLIDER_BACKDROP
        )

    end

    slider:SetThumbTexture(
        "Interface\\Buttons\\UI-SliderBar-Button-Horizontal"
    )

    slider:SetMinMaxValues(
        options.minValue,
        options.maxValue
    )

    slider:SetValueStep(
        options.step
    )

    if slider.SetObeyStepOnDrag then

        slider:SetObeyStepOnDrag(
            true
        )

    end

    slider.Title =
        slider:CreateFontString(
            nil,
            "OVERLAY",
            "GameFontNormal"
        )

    slider.Title:SetPoint(
        "BOTTOMLEFT",
        slider,
        "TOPLEFT",
        0,
        4
    )

    slider.Title:SetText(
        title or ""
    )

    slider.ValueText =
        slider:CreateFontString(
            nil,
            "OVERLAY",
            "GameFontHighlightSmall"
        )

    slider.ValueText:SetPoint(
        "LEFT",
        slider,
        "RIGHT",
        8,
        0
    )

    local valueFormat =
        options.format or "%.2f"

    slider:SetScript(
        "OnValueChanged",
        function(self, value)

            -- Snap to the step (older clients ignore SetObeyStepOnDrag).

            value =
                math.floor(value / options.step + 0.5) * options.step

            self.ValueText:SetText(
                string.format(
                    valueFormat,
                    value
                )
            )

            if not self.isUpdating and
               options.onChange then

                options.onChange(
                    value
                )

            end

        end
    )

    -- Sets the value without calling onChange (for refreshing the page).

    function slider:SetDisplayValue(
        value
    )

        self.isUpdating = true

        self:SetValue(
            value
        )

        self.isUpdating = false

    end

    return slider

end

-- ============================================================
-- Dropdown (same control as Mailbox Forever's settings pages:
-- the game's Options dropdown box with gold arrows each side).
-- Kept in its own block so its names don't clash with ours.
-- ============================================================

do

-- ============================================================================
-- Dropdown
-- ============================================================================
--
-- Lightweight dropdown that does not depend on Blizzard's dropdown menu
-- system, styled like the game's Options dropdowns. A box shows the current
-- value; clicking it opens a list. Gold arrows on each side step to the
-- previous / next option (greyed out at either end). One shared list frame
-- is reused, so only one dropdown is open at a time.
--
-- `width` covers the whole control, arrows included.
--
--   getOptions()               returns { { value = ..., text = "..." }, ... }
--                              (value = nil means "nothing selected")
--   onSelect(dropdown, value)  optional, called after a pick
--   emptyText                  shown when nothing is selected (default "None")
--
--   dropdown:SetSelectedValue(value [, text])
--   dropdown:GetSelectedValue()
--   dropdown:PickValue(value)   select and call onSelect (list / arrows)
--
-- ============================================================================

local DROPDOWN_ROW_HEIGHT = 20

-- Look of the game's own Options dropdowns: the game's box and arrow art
-- where the client has it (checked at run time), otherwise a drawn,
-- bevelled box and arrows in the same style.

-- Sizes measured from the game's own Options dropdown (box 220 x 25,
-- arrows 26 x 25).

local DROPDOWN_HEIGHT = 25
local STEP_WIDTH      = 26

-- The game's atlas art has transparent padding round it (the box art is
-- 150 x 38, the arrows 38 x 38), so it is drawn larger than its frame,
-- as the game does: the visible box and arrows then match the game while
-- the frames (what you click, and the row layout) keep the sizes above.

local ART_HEIGHT     = 38
local STEP_ART_WIDTH = 38
local BOX_ART_OUTSET = 9   -- extra art width on each side of the box
local DROPDOWN_GAP    = 6

local DROPDOWN_BORDER       = { 0.55, 0.55, 0.55, 1 }
local DROPDOWN_BORDER_HOVER = { 1.00, 0.82, 0.00, 1 }

local BOX_LOOK = {

    top    = 0.32,
    bottom = 0.13,
    alpha  = 1,
    border = DROPDOWN_BORDER,

}

local STEP_LOOK = {

    top    = 0.20,
    bottom = 0.06,
    alpha  = 1,
    border = { 0.70, 0.55, 0.15, 1 },

}

local LIST_LOOK = {

    top    = 0.10,
    bottom = 0.03,
    alpha  = 0.97,
    border = { 0.60, 0.50, 0.25, 1 },

}

local SELECTED_TEXT = { 1.00, 0.82, 0.00 }

local WHITE_TEXTURE =
    "Interface\\Buttons\\WHITE8X8"

-- Arrow art. The character-creation arrows match the Options window; they
-- are atlases, so check the client has them (C_Texture.GetAtlasInfo) and
-- otherwise draw a bevelled square holding the gold chevron from the
-- spellbook page arrows, which every client has.

local STEP_ATLAS = {

    back = "charactercreate-customize-backbutton",
    next = "charactercreate-customize-nextbutton",

}

-- The box's own art (normal, hover, list open), from the same set. Checked
-- the same way; without it the box is drawn (DrawDropdownFrame).

local BOX_ATLAS = {

    normal = "charactercreate-customize-dropdownbox",
    hover  = "charactercreate-customize-dropdownbox-hover",
    open   = "charactercreate-customize-dropdownbox-open",

}

local STEP_TEXTURE = {

    back = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage",
    next = "Interface\\Buttons\\UI-SpellbookIcon-NextPage",

}

local function HasAtlas(
    atlas
)

    return C_Texture and
           C_Texture.GetAtlasInfo and
           C_Texture.GetAtlasInfo(atlas) ~= nil

end

-- ----------------------------------------------------------------------------
-- Drawn Frame (box, arrows and list)
-- ----------------------------------------------------------------------------
--
-- A bevelled panel like the Options window's: a dark outer line, a coloured
-- inner line, a fill that runs from lighter at the top to darker at the
-- bottom, and a faint highlight along the top edge. Returns the inner line's
-- textures so the caller can recolour them (hover).
--
--   look = { top = 0.30, bottom = 0.12, alpha = 1, border = { r, g, b, a } }
--
-- ----------------------------------------------------------------------------

local function SetDropdownBorderColor(
    border,
    color
)

    for _, edge in ipairs(
        border
    ) do

        edge:SetVertexColor(
            color[1],
            color[2],
            color[3],
            color[4]
        )

    end

end

-- Four 1-pixel lines just inside the frame's edge (inset pixels in).

local function DrawEdges(
    frame,
    inset,
    layer,
    color
)

    local edges = {

        { "TOPLEFT",    inset,  -inset, "TOPRIGHT",    -inset, -inset, "h" },
        { "BOTTOMLEFT", inset,  inset,  "BOTTOMRIGHT", -inset, inset,  "h" },
        { "TOPLEFT",    inset,  -inset, "BOTTOMLEFT",  inset,  inset,  "v" },
        { "TOPRIGHT",   -inset, -inset, "BOTTOMRIGHT", -inset, inset,  "v" },

    }

    local lines = {}

    for _, edge in ipairs(
        edges
    ) do

        local line =
            frame:CreateTexture(
                nil,
                layer
            )

        line:SetTexture(
            WHITE_TEXTURE
        )

        line:SetPoint(
            edge[1],
            frame,
            edge[1],
            edge[2],
            edge[3]
        )

        line:SetPoint(
            edge[4],
            frame,
            edge[4],
            edge[5],
            edge[6]
        )

        if edge[7] == "h" then

            line:SetHeight(1)

        else

            line:SetWidth(1)

        end

        table.insert(
            lines,
            line
        )

    end

    SetDropdownBorderColor(
        lines,
        color
    )

    return lines

end

-- Fill from `top` shade to `bottom` shade. Uses a smooth gradient where the
-- client's SetGradient takes colour objects; otherwise two bands.

local function DrawShadedFill(
    frame,
    look
)

    local fill =
        frame:CreateTexture(
            nil,
            "BACKGROUND"
        )

    fill:SetPoint(
        "TOPLEFT",
        frame,
        "TOPLEFT",
        2,
        -2
    )

    fill:SetPoint(
        "BOTTOMRIGHT",
        frame,
        "BOTTOMRIGHT",
        -2,
        2
    )

    fill:SetTexture(
        WHITE_TEXTURE
    )

    local smooth =
        CreateColor and
        pcall(
            fill.SetGradient,
            fill,
            "VERTICAL",
            CreateColor(
                look.bottom,
                look.bottom,
                look.bottom,
                look.alpha
            ),
            CreateColor(
                look.top,
                look.top,
                look.top,
                look.alpha
            )
        )

    if smooth then
        return
    end

    -- Two bands: the lower half darker.

    fill:SetVertexColor(
        look.top,
        look.top,
        look.top,
        look.alpha
    )

    local lower =
        frame:CreateTexture(
            nil,
            "BACKGROUND",
            nil,
            1
        )

    lower:SetTexture(
        WHITE_TEXTURE
    )

    lower:SetPoint(
        "TOPLEFT",
        frame,
        "LEFT",
        2,
        0
    )

    lower:SetPoint(
        "BOTTOMRIGHT",
        frame,
        "BOTTOMRIGHT",
        -2,
        2
    )

    lower:SetVertexColor(
        look.bottom,
        look.bottom,
        look.bottom,
        look.alpha
    )

end

local function DrawDropdownFrame(
    frame,
    look
)

    DrawShadedFill(
        frame,
        look
    )

    -- Dark outer line.

    DrawEdges(
        frame,
        0,
        "BORDER",
        { 0, 0, 0, 0.9 }
    )

    -- Faint highlight along the top, inside the coloured line.

    local shine =
        frame:CreateTexture(
            nil,
            "ARTWORK"
        )

    shine:SetTexture(
        WHITE_TEXTURE
    )

    shine:SetPoint(
        "TOPLEFT",
        frame,
        "TOPLEFT",
        2,
        -2
    )

    shine:SetPoint(
        "TOPRIGHT",
        frame,
        "TOPRIGHT",
        -2,
        -2
    )

    shine:SetHeight(1)

    shine:SetVertexColor(
        1,
        1,
        1,
        0.18
    )

    -- Coloured inner line.

    return DrawEdges(
        frame,
        1,
        "BORDER",
        look.border
    )

end

-- ----------------------------------------------------------------------------
-- Step Button (gold arrow, "back" or "next")
-- ----------------------------------------------------------------------------

local function CreateStepButton(
    parent,
    direction
)

    local button =
        CreateFrame(
            "Button",
            nil,
            parent
        )

    button:SetSize(
        STEP_WIDTH,
        DROPDOWN_HEIGHT
    )

    local atlas =
        STEP_ATLAS[direction]

    if HasAtlas(atlas) then

        button:SetNormalAtlas(
            atlas
        )

        if HasAtlas(atlas .. "-down") then

            button:SetPushedAtlas(
                atlas .. "-down"
            )

        end

        if HasAtlas(atlas .. "-disabled") then

            button:SetDisabledAtlas(
                atlas .. "-disabled"
            )

        end

        button:SetHighlightAtlas(
            atlas,
            "ADD"
        )

        -- Draw the art at its own size, centred on the smaller button.

        for _, art in ipairs({
            button:GetNormalTexture(),
            button:GetPushedTexture(),
            button:GetDisabledTexture(),
            button:GetHighlightTexture(),
        }) do

            if art then

                art:ClearAllPoints()

                art:SetPoint(
                    "CENTER",
                    button,
                    "CENTER",
                    0,
                    0
                )

                art:SetSize(
                    STEP_ART_WIDTH,
                    ART_HEIGHT
                )

            end

        end

    else

        -- Bevelled square with the page arrow's middle (its gold
        -- chevron) cut out of the spellbook button art.

        DrawDropdownFrame(
            button,
            STEP_LOOK
        )

        local path =
            STEP_TEXTURE[direction]

        button:SetNormalTexture(
            path .. "-Up"
        )

        button:SetPushedTexture(
            path .. "-Down"
        )

        for _, art in ipairs({
            button:GetNormalTexture(),
            button:GetPushedTexture(),
        }) do

            art:ClearAllPoints()

            art:SetPoint(
                "TOPLEFT",
                button,
                "TOPLEFT",
                2,
                -2
            )

            art:SetPoint(
                "BOTTOMRIGHT",
                button,
                "BOTTOMRIGHT",
                -2,
                2
            )

            art:SetTexCoord(
                0.22,
                0.78,
                0.22,
                0.78
            )

        end

        button:SetHighlightTexture(
            WHITE_TEXTURE,
            "ADD"
        )

        button:GetHighlightTexture():SetVertexColor(
            1,
            1,
            1,
            0.12
        )

    end

    -- Without disabled art, grey the arrow out when it can't step further.

    button:HookScript(
        "OnDisable",
        function(self)

            self:GetNormalTexture():SetDesaturated(
                true
            )

            self:GetNormalTexture():SetAlpha(
                0.5
            )

        end
    )

    button:HookScript(
        "OnEnable",
        function(self)

            self:GetNormalTexture():SetDesaturated(
                false
            )

            self:GetNormalTexture():SetAlpha(
                1
            )

        end
    )

    return button

end

local dropdownList = nil

-- Show the box as normal, hovered or open (list showing).

local function UpdateBoxLook(
    box
)

    local open =
        dropdownList and
        dropdownList:IsShown() and
        dropdownList.Owner == box.Owner

    if box.boxArt then

        local state =
            (open and "open") or
            (box.isHovered and "hover") or
            "normal"

        box.boxArt:SetAtlas(
            BOX_ATLAS[state]
        )

    else

        SetDropdownBorderColor(
            box.boxBorder,
            (open or box.isHovered) and
            DROPDOWN_BORDER_HOVER or
            DROPDOWN_BORDER
        )

    end

end

local function CloseDropdownList()

    if dropdownList then

        local owner =
            dropdownList.Owner

        dropdownList.Owner = nil

        dropdownList:Hide()

        if owner then

            UpdateBoxLook(
                owner.Box
            )

        end

    end

end

local function OnDropdownRowClick(
    row
)

    local dropdown =
        dropdownList.Owner

    CloseDropdownList()

    if not dropdown then
        return
    end

    dropdown:PickValue(
        row.value
    )

end

local function CreateDropdownRow(
    list,
    index
)

    local row =
        CreateFrame(
            "Button",
            nil,
            list
        )

    row:SetHeight(
        DROPDOWN_ROW_HEIGHT
    )

    row:SetPoint(
        "TOPLEFT",
        list,
        "TOPLEFT",
        4,
        -4 - ((index - 1) * DROPDOWN_ROW_HEIGHT)
    )

    row:SetPoint(
        "RIGHT",
        list,
        "RIGHT",
        -4,
        0
    )

    row:SetHighlightTexture(
        "Interface\\QuestFrame\\UI-QuestTitleHighlight",
        "ADD"
    )

    row.Label =
        row:CreateFontString(
            nil,
            "OVERLAY",
            "GameFontHighlight"
        )

    row.Label:SetPoint(
        "LEFT",
        row,
        "LEFT",
        6,
        0
    )

    row:SetScript(
        "OnClick",
        OnDropdownRowClick
    )

    return row

end

local function GetDropdownList()

    if dropdownList then
        return dropdownList
    end

    local list =
        CreateFrame(
            "Frame",
            addonName .. "DropdownList",
            UIParent
        )

    list:SetFrameStrata(
        "FULLSCREEN_DIALOG"
    )

    list:EnableMouse(
        true
    )

    DrawDropdownFrame(
        list,
        LIST_LOOK
    )

    list.Rows = {}

    list:Hide()

    dropdownList = list

    return list

end

local function OpenDropdownList(
    dropdown
)

    local list =
        GetDropdownList()

    -- Clicking the same dropdown again closes it.

    if list:IsShown() and
       list.Owner == dropdown then

        CloseDropdownList()

        return

    end

    local options =
        dropdown.GetOptions() or {}

    for index, option in ipairs(
        options
    ) do

        local row =
            list.Rows[index]

        if not row then

            row =
                CreateDropdownRow(
                    list,
                    index
                )

            list.Rows[index] =
                row

        end

        row.value =
            option.value

        row.Label:SetText(
            option.text
        )

        -- The current choice in gold, the rest in white.

        if option.value == dropdown.selectedValue then

            row.Label:SetTextColor(
                SELECTED_TEXT[1],
                SELECTED_TEXT[2],
                SELECTED_TEXT[3]
            )

        else

            row.Label:SetTextColor(
                1,
                1,
                1
            )

        end

        row:Show()

    end

    for index = #options + 1, #list.Rows do

        list.Rows[index]:Hide()

    end

    list:SetWidth(
        dropdown.Box:GetWidth()
    )

    list:SetHeight(
        (#options * DROPDOWN_ROW_HEIGHT) + 8
    )

    list:ClearAllPoints()

    list:SetPoint(
        "TOPLEFT",
        dropdown.Box,
        "BOTTOMLEFT",
        0,
        -2
    )

    list.Owner =
        dropdown

    list:Show()

    UpdateBoxLook(
        dropdown.Box
    )

end

-- Forever dropdown version: 1.1 (keep the copies in Mailbox Forever,
-- Bank-it Forever and Profession Toolkit Forever identical; the offline
-- test checks this line).

function ns.UI:CreateDropdown(
    parent,
    width,
    getOptions,
    onSelect,
    emptyText
)

    -- The whole control (arrows included) fits in `width`.

    local holder =
        CreateFrame(
            "Frame",
            nil,
            parent
        )

    holder:SetWidth(
        width
    )

    holder:SetHeight(
        DROPDOWN_HEIGHT
    )

    local back =
        CreateStepButton(
            holder,
            "back"
        )

    back:SetPoint(
        "LEFT",
        holder,
        "LEFT",
        0,
        0
    )

    local nextButton =
        CreateStepButton(
            holder,
            "next"
        )

    nextButton:SetPoint(
        "RIGHT",
        holder,
        "RIGHT",
        0,
        0
    )

    -- -----------------------------------------------------------------------
    -- Box (click to open the list)
    -- -----------------------------------------------------------------------

    local dropdown =
        CreateFrame(
            "Button",
            nil,
            holder
        )

    dropdown:SetPoint(
        "TOPLEFT",
        back,
        "TOPRIGHT",
        DROPDOWN_GAP,
        0
    )

    dropdown:SetPoint(
        "BOTTOMRIGHT",
        nextButton,
        "BOTTOMLEFT",
        -DROPDOWN_GAP,
        0
    )

    -- The game's own box art where the client has it, else drawn.

    if HasAtlas(BOX_ATLAS.normal) and
       HasAtlas(BOX_ATLAS.hover) and
       HasAtlas(BOX_ATLAS.open) then

        dropdown.boxArt =
            dropdown:CreateTexture(
                nil,
                "BACKGROUND"
            )

        -- Larger than the box, as for the arrows (see ART_HEIGHT).

        local outsetY =
            (ART_HEIGHT - DROPDOWN_HEIGHT) / 2

        dropdown.boxArt:SetPoint(
            "TOPLEFT",
            dropdown,
            "TOPLEFT",
            -BOX_ART_OUTSET,
            outsetY
        )

        dropdown.boxArt:SetPoint(
            "BOTTOMRIGHT",
            dropdown,
            "BOTTOMRIGHT",
            BOX_ART_OUTSET,
            -outsetY
        )

        dropdown.boxArt:SetAtlas(
            BOX_ATLAS.normal
        )

    else

        dropdown.boxBorder =
            DrawDropdownFrame(
                dropdown,
                BOX_LOOK
            )

    end

    local label =
        dropdown:CreateFontString(
            nil,
            "OVERLAY",
            "GameFontHighlight"
        )

    label:SetPoint(
        "LEFT",
        dropdown,
        "LEFT",
        6,
        0
    )

    label:SetPoint(
        "RIGHT",
        dropdown,
        "RIGHT",
        -6,
        0
    )

    label:SetJustifyH(
        "CENTER"
    )

    label:SetTextColor(
        1.00,
        0.96,
        0.82
    )

    label:SetWordWrap(
        false
    )

    dropdown:SetFontString(
        label
    )

    dropdown:SetScript(
        "OnEnter",
        function(self)

            self.isHovered = true

            UpdateBoxLook(
                self
            )

        end
    )

    dropdown:SetScript(
        "OnLeave",
        function(self)

            self.isHovered = false

            UpdateBoxLook(
                self
            )

        end
    )

    -- -----------------------------------------------------------------------
    -- Public API (on the holder, which callers position)
    -- -----------------------------------------------------------------------

    holder.Box        = dropdown
    holder.BackButton = back
    holder.NextButton = nextButton
    holder.GetOptions = getOptions
    holder.OnSelect   = onSelect
    holder.EmptyText  = emptyText or "None"

    dropdown.Owner = holder

    -- Position of the current value in the option list (nil if not listed).

    local function FindSelectedIndex(
        options
    )

        for index, option in ipairs(
            options
        ) do

            if option.value == holder.selectedValue then

                return index

            end

        end

        return nil

    end

    local function UpdateStepButtons()

        local options =
            holder.GetOptions() or {}

        local index =
            FindSelectedIndex(
                options
            )

        back:SetEnabled(
            index ~= nil and
            index > 1
        )

        nextButton:SetEnabled(
            #options > 0 and
            (index == nil or index < #options)
        )

    end

    function holder:SetSelectedValue(
        value,
        text
    )

        if value == "" then
            value = nil
        end

        self.selectedValue =
            value

        if value == nil then

            dropdown:SetText(
                "|cff808080" ..
                self.EmptyText ..
                "|r"
            )

        else

            -- No text given: use the matching option's text, if any.

            if not text and
               self.GetOptions then

                for _, option in ipairs(
                    self.GetOptions() or {}
                ) do

                    if option.value == value then

                        text = option.text

                        break

                    end

                end

            end

            dropdown:SetText(
                text or
                tostring(value)
            )

        end

        UpdateStepButtons()

    end

    function holder:GetSelectedValue()

        return self.selectedValue

    end

    -- Pick a value the way a list click does (updates, then OnSelect).

    function holder:PickValue(
        value
    )

        self:SetSelectedValue(
            value
        )

        if self.OnSelect then

            self.OnSelect(
                self,
                value
            )

        end

    end

    -- -----------------------------------------------------------------------
    -- Arrows step through the options in list order
    -- -----------------------------------------------------------------------

    local function Step(
        direction
    )

        CloseDropdownList()

        local options =
            holder.GetOptions() or {}

        local index =
            FindSelectedIndex(
                options
            )

        if index then

            index = index + direction

        else

            index = 1

        end

        local option =
            options[index]

        if option then

            holder:PickValue(
                option.value
            )

        end

    end

    back:SetScript(
        "OnClick",
        function()

            Step(
                -1
            )

        end
    )

    nextButton:SetScript(
        "OnClick",
        function()

            Step(
                1
            )

        end
    )

    dropdown:SetScript(
        "OnClick",
        function()

            OpenDropdownList(
                holder
            )

        end
    )

    -- Never leave the list floating when the dropdown's window closes.

    holder:SetScript(
        "OnHide",
        function(self)

            if dropdownList and
               dropdownList.Owner == self then

                CloseDropdownList()

            end

        end
    )

    -- Starting state. Callers set the real value with SetSelectedValue
    -- (getOptions may not be ready to call until this returns).

    dropdown:SetText(
        "|cff808080" ..
        holder.EmptyText ..
        "|r"
    )

    back:SetEnabled(
        false
    )

    return holder

end


end
