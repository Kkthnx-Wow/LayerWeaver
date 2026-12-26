-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- A small movable bar with the layer's letter, one state line, the zone swaps
-- left in words and the swap button.
-- Left-click opens the panel, right-click the menu, shift right-click hides it.

local _, NS = ...

local L = NS.L
local COL = NS.themeColors
local setText, setColor = NS.setText, NS.setColor

local CLICK_GUARD = 0.35 -- ignore a second click right as the button swaps role
local MIN_W, HEIGHT = 150, 42
local MARK_W = 34 -- the letter, or a two digit NWB number
local PAD, ICON, ICON_INSET = 6, 32, 5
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
    swap = { tint = WHITE },
    dry = { tint = COL.danger, grey = true },
    asking = { tint = COL.warn, grey = true, pulse = true },
    leave = { texture = "iconleave64", tint = WHITE },
}

-- A skin's own way to show a state, in place of the icons above.
local drawState

-- The refresh calls this only when the state changes.
local function applyState(btn, state)
    btn._state = state
    if drawState then return drawState(btn, state) end
    local s = STATE_ART[state] or STATE_ART.swap
    local texture = s.texture and (NS.MEDIA .. s.texture) or NS.swapIcon()
    btn._icon:SetTexture(texture)
    btn._glow:SetTexture(texture)
    -- Grey first, or the colors of the icon would swallow the tint.
    btn._icon:SetDesaturated(s.grey == true)
    btn._icon:SetVertexColor(s.tint.r, s.tint.g, s.tint.b)
    if s.pulse then
        btn._pulse:Play()
    else
        btn._pulse:Stop()
    end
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

-- Holds the bar by its top right corner. It grows to the left with a long
-- line, so the swap button never moves from under the cursor.
local function pinRight()
    local right, top = bar:GetRight(), bar:GetTop()
    local screenRight, screenTop = UIParent:GetRight(), UIParent:GetTop()
    if not (right and top and screenRight and screenTop) then return end
    bar:ClearAllPoints()
    bar:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", right - screenRight, top - screenTop)
end

local function dragStart()
    bar:StartMoving()
end

-- A drag ends in a click on the same frame, which must not count.
local dragEnd
local function dragStop()
    bar:StopMovingOrSizing()
    pinRight()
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

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ICON, ICON)
    icon:SetPoint("CENTER")
    btn._icon = icon
    -- The icon itself lights up, since a square glow would frame it.
    local glow = btn:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints(icon)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.35)
    btn._glow = glow
    btn:SetScript("OnMouseDown", function()
        icon:SetPoint("CENTER", 1, -1)
    end)
    btn:SetScript("OnMouseUp", function()
        icon:SetPoint("CENTER", 0, 0)
    end)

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

    bar:SetSize(MIN_W, HEIGHT)
    pinRight()
    local mark = NS.newText(bar, "GameFontNormalHuge", "CENTER")
    mark:SetPoint("LEFT", PAD, 0)
    mark:SetWidth(MARK_W)
    bar._mark = mark
    local line = NS.newText(bar, "GameFontHighlight", "LEFT")
    line:SetPoint("TOPLEFT", PAD + MARK_W + 4, -7)
    line:SetPoint("TOPRIGHT", -(ICON + ICON_INSET + 4), -7)
    bar._line = line
    local cap = NS.newText(bar, "GameFontHighlightSmall", "LEFT")
    cap:SetPoint("BOTTOMLEFT", PAD + MARK_W + 4, 7)
    cap:SetPoint("BOTTOMRIGHT", -(ICON + ICON_INSET + 4), 7)
    bar._cap = cap

    bar._actBtn = buildSwapButton()
    bar:SetScript("OnDragStart", dragStart)
    bar:SetScript("OnDragStop", dragStop)
    bar:SetScript("OnClick", barClick)
    bar:SetScript("OnEnter", function(self)
        NS.showTip(self, "ANCHOR_BOTTOM", (NS.layerStatusText(L["Detecting..."])), L["Left-click: Toggle panel"] .. "\n" .. L["Right-click: Quick menu"])
    end)
    bar:SetScript("OnLeave", NS.hideTip)
    bar:Hide()
    NS.skinPart("minibar", bar)
    return bar
end

local function hostLine()
    local host, info = NS.hostState()
    if host == "off" then return L["Host OFF"], COL.dim end
    if host == "paused" then return L["Paused"], COL.warn end
    if host == "auto" then return string.format(L["Host %s"], info), COL.text end
    return L["Hosting"], COL.text
end

-- What matters most right now, in words, and its color. layerText stands in
-- while there is no letter to show.
local function stateLine(layerText)
    local leaveIn = NS.requestLeaveCountdown()
    if leaveIn then return string.format(L["Leave %ds"], leaveIn), COL.ok end
    local short = NS.requestShortNotice()
    if short then return short, COL.warn end
    if layerText then return layerText, COL.text end
    return hostLine()
end

function NS.miniBarRefresh()
    -- Not IsShown: a pulse started while the interface is hidden never plays.
    if not bar or not bar:IsVisible() then return end

    local layerText, _, isNew, mark = NS.layerStatusText(L["Detecting..."])
    local remaining, resetIn = NS.capStatus()
    setText(bar._mark, mark or "?")
    setColor(bar._mark, not mark and COL.dim or isNew and COL.gold or COL.ok) -- gold right after a swap
    local text, col = stateLine(not mark and layerText or nil)
    local capText, capCol = string.format(L["%d / %d left"], remaining, NS.CAP_TOTAL), NS.themeCapColor(remaining, COL.dim)
    if not mark then
        -- Swaps mean little with no layer to leave, so hosting takes the line.
        capText, capCol = hostLine()
    elseif remaining <= 0 and resetIn then
        capText = string.format(L["Resets in %d min."], math.ceil(resetIn / 60))
    end
    local resized = bar._line._text ~= text or bar._cap._text ~= capText
    setText(bar._line, text)
    setColor(bar._line, col)
    setText(bar._cap, capText)
    setColor(bar._cap, capCol)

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
    local width = math.max(textWidth(bar._line), textWidth(bar._cap))
    bar:SetWidth(math.max(MIN_W, math.ceil(width) + PAD + MARK_W + ICON + ICON_INSET + 12))
end

-- fn(button, state) with the states swap, dry, asking and leave.
function NS.miniBarDrawWith(fn)
    drawState = fn
    if not bar then return end
    bar._actBtn._pulse:Stop()
    bar._actBtn._state = nil
    NS.miniBarRefresh()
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
