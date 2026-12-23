local addonName, ns = ...

local L = ns.L

-- ============================================================
-- Profession Toolkit Forever - Minimap button
-- Left-click: show or hide the queue window. Right-click: open
-- settings. Drag: move it around the minimap edge. OnUpdate runs
-- only while dragging, because no event reports cursor movement.
-- ============================================================

local ICON = "Interface\\AddOns\\ProfessionToolkitForever\\Media\\Icon"
local RADIUS = 80

local button

-- ============================================================
-- Position
-- ============================================================

local function Place()
    local angle = math.rad(ns.db.settings.minimapAngle or 200)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * RADIUS, math.sin(angle) * RADIUS)
end

local function FollowCursor()
    local centerX, centerY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cursorX = cursorX / scale
    cursorY = cursorY / scale
    ns.db.settings.minimapAngle = math.deg(math.atan2(cursorY - centerY, cursorX - centerX))
    Place()
end

-- ============================================================
-- Build
-- ============================================================

local function BuildButton()
    if button or not Minimap then
        return
    end
    button = CreateFrame("Button", "ProfessionToolkitForeverMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            ns.OpenOptions()
        else
            ns.ToggleQueueWindow()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", FollowCursor)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Profession Toolkit")
        GameTooltip:AddLine(L["Left-click: show or hide queues"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: settings"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag: move this button"], 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

local function UpdateButton()
    if not ns.db.settings.showMinimapButton then
        if button then
            button:Hide()
        end
        return
    end
    BuildButton()
    if button then
        Place()
        button:Show()
    end
end

-- ============================================================
-- Events
-- ============================================================

ns.On("PLAYER_LOGIN", UpdateButton)
ns.OnMessage("PTF_SETTINGS_CHANGED", UpdateButton)
