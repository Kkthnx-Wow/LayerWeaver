-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- A small movable bar with the layer, one state line and the swap button.
-- Left-click opens the panel, right-click the menu, shift right-click hides it.

local _, NS = ...

local L = NS.L
local COL = NS.themeColors
local setText, setColor = NS.setText, NS.setColor

local CLICK_GUARD = 0.35 -- ignore a second click right as the button swaps role
local MIN_W, MIN_H = 170, 36
local PAD_X, PAD_Y = 9, 7 -- text inset, clear of the tooltip border
local ICON, ICON_INSET = 26, 6
local PULSE = 0.6 -- seconds for one fade of the asking icon

local bar

local function saveBarState()
    if not bar or type(LayerWeaverDB) ~= "table" then return end
    local point, _, _, x, y = bar:GetPoint()
    LayerWeaverDB.miniBar = {
        point = point,
        x = x,
        y = y,
        hidden = not bar:IsShown(),
    }
end

-- Icon and tint for each state. The state line says the same in words.
local WHITE = { r = 1, g = 1, b = 1 }
local STATE_ART = {
    swap = { texture = "iconswap64", tint = WHITE },
    dry = { texture = "iconswap64", tint = COL.danger },
    asking = { texture = "iconswap64", tint = COL.warn, pulse = true },
    leave = { texture = "iconleave64", tint = WHITE },
}

-- The refresh calls this only when the state changes.
local function applyState(btn, state)
    local s = STATE_ART[state] or STATE_ART.swap
    btn._icon:SetTexture(NS.MEDIA .. s.texture)
    btn._icon:SetVertexColor(s.tint.r, s.tint.g, s.tint.b)
    if s.pulse then
        btn._pulse:Play()
    else
        btn._pulse:Stop()
    end
    btn._state = state
end

-- The group wins, then our own ask, then an empty cap.
local function stateFor(inGroup, asking, remaining)
    if inGroup then return "leave", "leave" end
    if asking then return "asking", "stop" end
    if remaining <= 0 then return "dry", "swap" end
    return "swap", "swap"
end
NS.miniBarStateFor = stateFor -- exposed for the tests

-- Both lines are anchored on both sides, so the unbounded width is the one
-- that shows a clipped line.
local function textWidth(fs)
    local width = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return type(width) == "number" and width or 0
end

local function dragStart()
    bar:StartMoving()
end

-- A drag ends in a click on the same frame, which must not count.
local dragEnd
local function dragStop()
    bar:StopMovingOrSizing()
    saveBarState()
    dragEnd = GetTime()
end

local function barClick(self, button)
    if dragEnd == GetTime() then return end
    if button ~= "RightButton" then
        NS.panelToggle()
    elseif IsShiftKeyDown() then
        NS.miniBarToggle()
        NS.say(L["Mini bar hidden. Type /lw mini or open Options to restore it."])
    else
        NS.showQuickMenu(self)
    end
end

local function swapClick(self, button)
    if dragEnd == GetTime() then return end
    if button == "RightButton" then
        NS.showQuickMenu(bar)
        return
    end
    if self._changedAt and GetTime() - self._changedAt < CLICK_GUARD then return end
    NS.requestAction()
    NS.miniBarRefresh()
end

local function buildSwapButton()
    local btn = CreateFrame("Button", "LayerWeaverMiniSwapBtn", bar)
    btn:SetSize(ICON, ICON)
    btn:SetPoint("RIGHT", -ICON_INSET, 0)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    btn:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    btn._icon = icon

    local pulse = icon:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.5)
    fade:SetDuration(PULSE)
    btn._pulse = pulse

    btn:SetScript("OnEnter", function(self)
        NS.showTip(self, "ANCHOR_TOP", NS.requestRoleText(NS.requestRole()), L["Right-click for more options"])
    end)
    btn:SetScript("OnLeave", NS.hideTip)
    btn:SetScript("OnDragStart", dragStart)
    btn:SetScript("OnDragStop", dragStop)
    btn:SetScript("OnClick", swapClick)
    -- Hiding ends the pulse, so the next refresh draws the state again.
    btn:SetScript("OnHide", function(self)
        self._pulse:Stop()
        self._state = nil
    end)
    return btn
end

local function buildBar()
    bar = CreateFrame("Button", "LayerWeaverMiniBar", UIParent, "TooltipBackdropTemplate")
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:RegisterForDrag("LeftButton")
    bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local point, x, y = NS.savedAnchor(LayerWeaverDB and LayerWeaverDB.miniBar)
    if point then
        bar:SetPoint(point, UIParent, point, x, y)
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end

    local textRight = -(ICON + ICON_INSET + 5)
    local layerFS = NS.newText(bar, "GameFontNormalSmall", "LEFT")
    layerFS:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
    layerFS:SetPoint("RIGHT", textRight, 0)
    bar._layerFS = layerFS
    local subFS = NS.newText(bar, "GameFontHighlightSmall", "LEFT")
    subFS:SetPoint("BOTTOMLEFT", PAD_X, PAD_Y)
    subFS:SetPoint("RIGHT", textRight, 0)
    bar._subFS = subFS

    -- The height comes from the font, so a larger text size grows the bar.
    layerFS:SetText("Ag")
    local lineH = math.ceil(layerFS:GetStringHeight() or 0)
    bar:SetSize(MIN_W, math.max(MIN_H, 2 * lineH + 2 * PAD_Y + 2))

    bar._actBtn = buildSwapButton()
    bar:SetScript("OnDragStart", dragStart)
    bar:SetScript("OnDragStop", dragStop)
    bar:SetScript("OnClick", barClick)
    bar:Hide()
    return bar
end

-- What matters most right now, in words, and its color.
local function stateLine()
    local leaveIn = NS.requestLeaveCountdown()
    if leaveIn then return string.format(L["Leave %ds"], leaveIn), COL.ok end
    local short = NS.requestShortNotice()
    if short then return short, COL.warn end
    local host, info = NS.hostState()
    if host == "off" then return L["Host OFF"], COL.dim end
    if host == "paused" then return L["Paused"], COL.warn end
    if host == "auto" then return string.format(L["Host %s"], info), COL.text end
    return L["Hosting"], COL.text
end

function NS.miniBarRefresh()
    if not bar or not bar:IsShown() then return end

    local layerText = NS.layerStatusText(L["Detecting..."])
    local remaining = NS.capStatus()
    local lead, col = stateLine()
    local subText = string.format("%s (%d/%d)", lead, remaining, NS.CAP_TOTAL)
    local resized = bar._layerFS._text ~= layerText or bar._subFS._text ~= subText
    setText(bar._layerFS, layerText)
    setText(bar._subFS, subText)
    setColor(bar._subFS, col)

    -- Redraw only on a change. The click guard follows the role, not the state.
    local btn = bar._actBtn
    local swapRole = NS.requestRole()
    local state, role = stateFor(swapRole == "leave", swapRole ~= "swap", remaining)
    if btn._role ~= role then
        -- The first refresh after the build is not a role change.
        if btn._role then btn._changedAt = GetTime() end
        btn._role = role
    end
    if btn._state ~= state then applyState(btn, state) end

    if not resized then return end
    local width = math.max(textWidth(bar._layerFS), textWidth(bar._subFS))
    bar:SetWidth(math.max(MIN_W, math.ceil(width) + PAD_X + ICON + ICON_INSET + 6))
end

function NS.miniBarShown()
    if bar then return bar:IsShown() == true end
    local cfg = LayerWeaverDB and LayerWeaverDB.miniBar
    return not (type(cfg) == "table" and cfg.hidden == true)
end

function NS.miniBarToggle()
    if not bar then bar = buildBar() end
    if bar:IsShown() then
        bar:Hide()
    else
        bar:Show()
        NS.miniBarRefresh()
    end
    saveBarState()
    if NS.onRefresh then NS.onRefresh() end
end

function NS.miniBarInit()
    bar = bar or buildBar()
    local cfg = LayerWeaverDB and LayerWeaverDB.miniBar
    if type(cfg) == "table" and cfg.hidden == true then
        bar:Hide()
    else
        bar:Show()
        NS.miniBarRefresh()
    end
end
