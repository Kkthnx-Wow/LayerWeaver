-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Floating status bar and the quick menu it shares with the minimap button.
-- Left-click opens the panel, right-click the menu, shift right-click hides it.
-- Sizes and paint come from Theme.lua.

local _, NS = ...

-- The asking pulse reads this every frame.
local sin = math.sin

local L = NS.L
local COL = NS.themeColors
local onOff = NS.themeOnOff

local CLICK_GUARD = 0.35 -- ignore rapid accidental click right as button swaps role
local MENU_MIN = 164 -- quick menu floor. The longest row sets the rest
local MENU_WIDE = 260 -- first open before a label is laid out. No row clips here
local LB, LM = NS.themeLayout.bar, NS.themeLayout.menu
-- Both side insets, 12 px label padding and 4 px slack.
local MENU_PAD = LM.inset * 2 + 16
local FONT = NS.FONT

local bar
local menuFrame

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

-- The quick menu, shared with the minimap button.
local function closeMenu()
    if menuFrame and menuFrame:IsShown() then menuFrame:Hide() end
end

local function buildMenuRows()
    local hosting = NS.hostIsHosting()
    local miniShown = NS.miniBarShown()
    local iconShown = NS.minimapShown and NS.minimapShown()
    local panelUp = _G.LayerWeaverPanel and _G.LayerWeaverPanel:IsShown()
    local quietOn = not (LayerWeaverDB and LayerWeaverDB.quietChat == false)
    local autoAccept = NS.requestAutoAccept()

    local swapText = NS.requestRoleText(NS.requestRole())

    return {
        {
            text = panelUp and L["Close Panel"] or L["Open Panel"],
            run = function()
                NS.panelToggle()
            end,
            close = true,
        },
        {
            text = swapText,
            run = function()
                NS.requestAction()
            end,
            close = true,
        },
        {
            text = L["Ask Guild"],
            run = function()
                NS.requestSwapGuild(nil)
            end,
            close = true,
        },
        {
            text = string.format(L["Auto Accept: %s"], onOff(autoAccept)),
            run = function()
                -- Read live state: a slash command or keybind may change it while the menu is open.
                NS.requestSetAutoAccept(not NS.requestAutoAccept())
            end,
            close = false,
        },
        {
            text = string.format(L["Host: %s"], onOff(hosting)),
            run = function()
                NS.hostSetHosting(not NS.hostIsHosting())
            end,
            close = false,
        },
        {
            text = string.format(L["Hide Swap Spam: %s"], onOff(quietOn)),
            run = function()
                LayerWeaverDB = LayerWeaverDB or {}
                LayerWeaverDB.quietChat = LayerWeaverDB.quietChat == false
            end,
            close = false,
        },
        {
            text = string.format(L["Mini Bar: %s"], onOff(miniShown)),
            run = function()
                NS.miniBarToggle()
            end,
            close = false,
        },
        {
            text = string.format(L["Minimap Button: %s"], onOff(iconShown)),
            run = function()
                if not NS.minimapToggle then return end
                -- Without the icon libraries the toggle changes nothing, so say nothing.
                if not NS.minimapToggle() then return end
                if not NS.minimapShown() then NS.say(L["Minimap button hidden. Type /lw minimap or open Options to restore it."]) end
            end,
            close = false,
        },
    }
end

local function menuWidthFor(labelWidth, noMeasure)
    local width = tonumber(labelWidth) or 0
    if width < 0 then width = 0 end
    width = math.max(MENU_MIN, math.ceil(width) + MENU_PAD)
    -- A hidden label can measure zero, so keep the wide first-open width.
    if noMeasure then width = math.max(width, MENU_WIDE) end
    return width
end
NS.menuWidthFor = menuWidthFor -- exposed for the tests

local function menuLabelWidth(label)
    if type(label) ~= "table" then return 0 end
    -- GetStringWidth reports the truncated width of a constrained label.
    if type(label.GetUnboundedStringWidth) == "function" then
        local width = label:GetUnboundedStringWidth()
        if type(width) == "number" and width > 0 then return width end
    end
    if type(label.GetStringWidth) == "function" then
        local width = label:GetStringWidth()
        if type(width) == "number" and width > 0 then return width end
    end
    return 0
end
NS.menuLabelWidth = menuLabelWidth -- exposed for the tests

local function renderMenu()
    local list = buildMenuRows()
    local rowH, inset = LM.rowH, LM.inset
    -- The menu fits its longest row. A zero measurement is not cached and
    -- the first open renders once more after the show.
    local width = MENU_MIN
    local needsMeasure = false
    for i, r in ipairs(list) do
        local b = menuFrame.items[i]
        if not b then
            b = CreateFrame("Button", nil, menuFrame)
            b:SetHeight(rowH)
            b:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", inset, -inset - (i - 1) * rowH)
            b:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -inset, -inset - (i - 1) * rowH)

            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.08)

            local lbl = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetFont(FONT, 10, "")
            lbl:SetPoint("LEFT", 6, 0)
            lbl:SetJustifyH("LEFT")
            lbl:SetWordWrap(false)
            b._label = lbl

            b:SetScript("OnClick", function(self)
                local row = self._row
                if not row then return end
                if row.close then menuFrame:Hide() end
                row.run()
                if menuFrame:IsShown() then renderMenu() end
                if NS.onRefresh then NS.onRefresh() end
            end)
            menuFrame.items[i] = b
        end
        b._row = r
        -- Re-lay out and measure only a row whose text changed.
        if b._rowText ~= r.text then
            b._rowText = r.text
            b._label:SetText(r.text)
            b._textW = nil
        end
        local textW = b._textW
        if not textW or textW <= 0 then
            local measured = menuLabelWidth(b._label)
            if measured > 0 then
                b._textW = measured
                textW = measured
            end
        end
        if not textW or textW <= 0 then
            needsMeasure = true -- measure again after the menu is shown
        else
            width = math.max(width, menuWidthFor(textW))
        end
        b:Show()
    end
    for i = #list + 1, #menuFrame.items do
        menuFrame.items[i]:Hide()
    end
    if needsMeasure then width = menuWidthFor(nil, true) end
    menuFrame:SetWidth(width)
    menuFrame._accent:SetWidth(width - 2)
    menuFrame:SetHeight(#list * rowH + inset * 2)
    menuFrame._needsMeasure = needsMeasure
end

function NS.showQuickMenu(anchor)
    if menuFrame and menuFrame:IsShown() then
        menuFrame:Hide()
        return
    end
    if not menuFrame then
        menuFrame = CreateFrame("Frame", "LayerWeaverQuickMenu", UIParent)
        menuFrame:SetFrameStrata("TOOLTIP")
        menuFrame:SetClampedToScreen(true)
        menuFrame:SetWidth(MENU_MIN)
        NS.themeWindow(menuFrame, "menu")
        local accent = menuFrame:CreateTexture(nil, "OVERLAY")
        accent:SetSize(MENU_MIN - 2, 1)
        accent:SetPoint("TOPLEFT", 1, -1)
        accent:SetColorTexture(COL.accent.r, COL.accent.g, COL.accent.b, 0.85)
        menuFrame._accent = accent
        menuFrame.items = {}
        if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "LayerWeaverQuickMenu" end
    end
    menuFrame:ClearAllPoints()
    if type(anchor) == "table" and anchor.GetCenter then
        local _, cy = anchor:GetCenter()
        local uiH = UIParent:GetHeight() or 800
        if cy and cy > uiH * 0.5 then
            menuFrame:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
        else
            menuFrame:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 4)
        end
    else
        menuFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    renderMenu()
    menuFrame:Show()
    if menuFrame._needsMeasure then renderMenu() end
end

-- The asking glyph breathes and glows. Only the asking state installs it.
local function askPulse(self, elapsed)
    local phase = (self._phase or 0) + (elapsed or 0)
    self._phase = phase
    local k = 0.5 + 0.5 * sin(phase * 5)
    self._icon:SetScale(0.88 + 0.16 * k)
    self._icon:SetAlpha(0.60 + 0.40 * k)
    self._icon:SetRotation(0.10 * sin(phase * 2.5)) -- a slow search wobble
    self._aura:SetScale(1.05 + 0.45 * k)
    self._aura:SetAlpha(0.08 + 0.22 * k)
    self._backing:SetBackdropBorderColor(COL.warn.r, COL.warn.g, COL.warn.b, 0.35 + 0.55 * k)
end

-- Icon, tint, backdrop, aura and pulse for each state.
local STATE_ART = {
    swap = { texture = "iconswap64", tint = { 1, 1, 1, 0.95 }, bg = { 0.07, 0.12, 0.16, 0.92 }, brd = COL.accent, brdA = 0.55 },
    dry = { texture = "iconswap64", tint = { COL.danger.r, COL.danger.g, COL.danger.b, 0.90 }, bg = { 0.14, 0.06, 0.06, 0.85 }, brd = COL.danger, brdA = 0.55 },
    asking = { texture = "iconswap64", tint = { COL.warn.r, COL.warn.g, COL.warn.b, 0.95 }, bg = { 0.16, 0.11, 0.05, 0.92 }, brd = COL.warn, brdA = 0.80, aura = true, pulse = true },
    leave = { texture = "iconleave64", tint = { 1, 1, 1, 0.95 }, bg = { 0.07, 0.14, 0.10, 0.92 }, brd = COL.ok, brdA = 0.65 },
}

-- The refresh calls this only when the state changes.
local function applyState(btn, state)
    local s = STATE_ART[state] or STATE_ART.swap
    btn._phase = 0
    btn._icon:SetScale(1)
    btn._icon:SetAlpha(1)
    btn._icon:SetRotation(0)
    btn._aura:SetScale(1)
    btn._aura:SetAlpha(0)
    if s.aura then
        btn._aura:Show()
    else
        btn._aura:Hide()
    end
    if s.pulse then
        btn:SetScript("OnUpdate", askPulse)
    else
        btn:SetScript("OnUpdate", nil)
    end
    btn._icon:SetTexture(NS.MEDIA .. s.texture)
    btn._icon:SetVertexColor(s.tint[1], s.tint[2], s.tint[3], s.tint[4])
    btn._icon:Show()
    btn._backing:SetBackdropColor(s.bg[1], s.bg[2], s.bg[3], s.bg[4])
    btn._backing:SetBackdropBorderColor(s.brd.r, s.brd.g, s.brd.b, s.brdA)
    btn._state = state
end
NS.miniBarApplyState = applyState -- exposed for the tests

-- The group wins, then our own ask, then an empty cap.
local function stateFor(inGroup, asking, remaining)
    if inGroup then return "leave", "leave" end
    if asking then return "asking", "stop" end
    if remaining <= 0 then return "dry", "swap" end
    return "swap", "swap"
end
NS.miniBarStateFor = stateFor -- exposed for the tests

local function buildBar()
    bar = CreateFrame("Button", "LayerWeaverMiniBar", UIParent)
    bar:SetSize(LB.minW, LB.minH)
    bar:SetFrameStrata("MEDIUM")
    NS.themeWindow(bar, "bar")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:RegisterForDrag("LeftButton")
    bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local pos = LayerWeaverDB and LayerWeaverDB.miniBar
    local point, x, y = NS.savedAnchor(pos)
    if point then
        bar:SetPoint(point, UIParent, point, x, y)
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -110)
    end

    local stripe = bar:CreateTexture(nil, "OVERLAY")
    stripe:SetWidth(2)
    stripe:SetPoint("TOPLEFT", 0, -1)
    stripe:SetPoint("BOTTOMLEFT", 0, 1)
    stripe:SetColorTexture(COL.accent.r, COL.accent.g, COL.accent.b, 0.90)
    bar._stripe = stripe

    -- Both lines stop before the action button.
    local layerFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    layerFS:SetFont(FONT, 10, "")
    layerFS:SetJustifyH("LEFT")
    layerFS:SetWordWrap(false)
    bar._layerFS = layerFS

    local subFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetFont(FONT, 9, "")
    subFS:SetJustifyH("LEFT")
    subFS:SetWordWrap(false)
    bar._subFS = subFS

    -- Height comes from the fonts, so a larger font scale grows the bar.
    local function lineHeight(fs)
        fs:SetText("Ag") -- ascender and descender, the full line box
        local h = fs:GetStringHeight()
        fs:SetText("")
        if type(h) ~= "number" or h <= 0 then -- older clients, or not laid out yet
            local size = select(2, fs:GetFont())
            h = ((type(size) == "number" and size) or 10) * 1.4
        end
        return math.floor(h + 0.5)
    end

    local layerH, subH = lineHeight(layerFS), lineHeight(subFS)
    local padY, buttonH = LB.padY, LB.buttonH
    bar:SetHeight(math.max(LB.minH, buttonH + 2 * (LB.inset - 4), padY + layerH + 1 + subH + padY))

    local textRight = -(buttonH + LB.inset + 5)
    layerFS:SetPoint("TOPLEFT", LB.padX, -padY)
    layerFS:SetPoint("RIGHT", bar, "RIGHT", textRight, 0)
    subFS:SetPoint("BOTTOMLEFT", LB.padX, padY)
    subFS:SetPoint("RIGHT", bar, "RIGHT", textRight, 0)

    -- Square, so the glyph fills it inside the border.
    local actBtn = CreateFrame("Button", "LayerWeaverMiniSwapBtn", bar)
    actBtn:SetSize(buttonH, buttonH)
    actBtn:SetPoint("RIGHT", -LB.inset, 0)
    actBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    actBtn:RegisterForDrag("LeftButton")
    NS.themeIconButton(actBtn)

    -- A larger glyph glows behind it while asking.
    local actAura = actBtn:CreateTexture(nil, "ARTWORK")
    actAura:SetTexture(NS.MEDIA .. "iconswap64")
    actAura:SetSize(buttonH - 2, buttonH - 2)
    actAura:SetPoint("CENTER")
    actAura:SetVertexColor(COL.warn.r, COL.warn.g, COL.warn.b, 1)
    actAura:SetAlpha(0)
    actAura:Hide()
    actBtn._aura = actAura

    local actIcon = actBtn:CreateTexture(nil, "ARTWORK")
    actIcon:SetTexture(NS.MEDIA .. "iconswap64") -- 64 px art stays sharp at high UI scale
    actIcon:SetSize(buttonH - 2, buttonH - 2) -- 1px inside the button border
    actIcon:SetPoint("CENTER")
    actIcon:Hide()
    actBtn._icon = actIcon
    bar._actBtn = actBtn

    actBtn:SetScript("OnEnter", function(self)
        self._backing:SetBackdropBorderColor(1, 1, 1, 0.75)
        if not GameTooltip then return end
        NS.showTip(self, "ANCHOR_TOP", NS.requestRoleText(NS.requestRole()), L["Right-click for more options"])
    end)
    actBtn:SetScript("OnLeave", function()
        -- Clear the state so the refresh removes the hover border.
        actBtn._state = nil
        NS.miniBarRefresh()
        NS.hideTip()
    end)
    actBtn:SetScript("OnDragStart", function()
        bar:StartMoving()
    end)
    actBtn:SetScript("OnDragStop", function(self)
        bar:StopMovingOrSizing()
        saveBarState()
        self._dragEnd = GetTime()
    end)
    actBtn:SetScript("OnClick", function(self, btn)
        if self._dragEnd == GetTime() then return end
        if btn == "RightButton" then
            NS.showQuickMenu(bar)
            return
        end
        closeMenu()
        if self._changedAt and GetTime() - self._changedAt < CLICK_GUARD then return end
        NS.requestAction()
        NS.miniBarRefresh()
    end)

    bar:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        saveBarState()
        self._dragEnd = GetTime()
    end)
    bar:SetScript("OnClick", function(self, btn)
        if self._dragEnd == GetTime() then return end
        if btn == "RightButton" then
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                NS.miniBarToggle()
                NS.say(L["Mini bar hidden. Type /lw mini or open Options to restore it."])
                return
            end
            NS.showQuickMenu(self)
            return
        end
        closeMenu()
        NS.panelToggle()
    end)

    bar:SetScript("OnHide", closeMenu)
    bar:Hide()
    return bar
end

function NS.miniBarRefresh()
    if not bar or not bar:IsShown() then return end

    local layerText = NS.layerStatusText(L["Detecting..."])
    local resized = false
    if bar._lastLayer ~= layerText then
        bar._lastLayer = layerText
        bar._layerFS:SetText(layerText)
        resized = true
    end

    local remaining = NS.capStatus()
    local hostState, hostInfo = NS.hostState()
    local short = NS.requestShortNotice and NS.requestShortNotice()
    local leaveIn = NS.requestLeaveCountdown and NS.requestLeaveCountdown()

    -- One state line, then the swaps left in this zone.
    local lead, stripeCol
    if leaveIn then
        lead, stripeCol = string.format(L["Leave %ds"], leaveIn), COL.ok
    elseif short then
        lead, stripeCol = short, COL.warn
    elseif hostState == "off" then
        lead, stripeCol = L["Host OFF"], COL.dim
    elseif hostState == "paused" then
        lead, stripeCol = L["Paused"], COL.warn
    elseif hostState == "auto" then
        lead, stripeCol = string.format(L["Host %s"], hostInfo), COL.accent
    else
        lead, stripeCol = L["Hosting"], COL.accent
    end
    local subText = string.format("%s (%d/%d)", lead, remaining, NS.CAP_TOTAL)

    if bar._lastSub ~= subText then
        bar._lastSub = subText
        bar._subFS:SetText(subText)
        bar._subFS:SetTextColor(stripeCol.r, stripeCol.g, stripeCol.b, stripeCol == COL.dim and 0.55 or 0.90)
        bar._stripe:SetColorTexture(stripeCol.r, stripeCol.g, stripeCol.b, 0.95)
        resized = true
    end

    -- Restyle only on a change. The click guard follows the role, not the state.
    local btn = bar._actBtn
    local swapRole = NS.requestRole()
    local state, role = stateFor(swapRole == "leave", swapRole ~= "swap", remaining)

    if btn._role ~= role then
        -- The first refresh after the build is not a role change.
        if btn._role then btn._changedAt = GetTime() end
        btn._role = role
    end
    if btn._state ~= state then applyState(btn, state) end

    -- Fit the width only when a line changed. Both lines are anchored on
    -- both sides, so the unbounded width is the one that shows a clipped line.
    if not resized then return end
    local textW = math.max(menuLabelWidth(bar._layerFS), menuLabelWidth(bar._subFS))
    bar:SetWidth(math.max(LB.minW, math.ceil(textW) + LB.padX + LB.buttonH + LB.inset + 6))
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
