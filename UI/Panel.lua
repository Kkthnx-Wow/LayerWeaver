-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Main panel with the settings drawer. Rows are pooled and the display
-- order is cached, so a refresh while open allocates no tables per tick.
-- Sizes and paint come from Theme.lua.

local _, NS = ...

local COL = NS.themeColors

local STYLE = {
    hostOff = { bg = { r = 0.08, g = 0.07, b = 0.06, a = 0.72 }, brd = COL.border, brdA = 0.16, txt = COL.dim },
    hostPause = { bg = { r = 0.14, g = 0.10, b = 0.05, a = 0.80 }, brd = COL.warn, brdA = 0.45, txt = COL.warn },
    hostOn = { bg = { r = 0.07, g = 0.12, b = 0.09, a = 0.80 }, brd = COL.ok, brdA = 0.40, txt = COL.ok },
    swapLeave = { bg = { r = 0.07, g = 0.14, b = 0.10, a = 0.90 }, brd = COL.ok, brdA = 0.55, txt = COL.ok },
    swapStop = { bg = { r = 0.18, g = 0.11, b = 0.05, a = 0.90 }, brd = COL.warn, brdA = 0.55, txt = COL.warn },
    swapIdle = { bg = { r = 0.07, g = 0.12, b = 0.16, a = 0.92 }, brd = COL.accent, brdA = 0.50, txt = COL.btnText },
}

local CAP_TOTAL = NS.CAP_TOTAL

local L = NS.L
local LAY = NS.themeLayout
local W, H, PAD = LAY.W, LAY.H, LAY.pad
local CW = W - PAD * 2
local FONT = NS.FONT

local panel
local refreshPanel
local refreshSettings

local function newLabel(parent, text, size, color, align)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetFont(FONT, size or 11, "")
    if align then fs:SetJustifyH(align) end
    if text then
        fs._text = text
        fs:SetText(text)
    end
    local c = color or COL.text
    fs:SetTextColor(c.r, c.g, c.b, c.a or 1)
    return fs
end

local function newLine(parent, w, col, a)
    local t = parent:CreateTexture(nil, "OVERLAY")
    local c = col or COL.accent
    t:SetColorTexture(c.r, c.g, c.b, a or c.a or 0.85)
    t:SetSize(w, 1)
    return t
end

-- SetText re-lays out even identical text, so only a change is assigned.
local function setText(fs, text)
    if fs._text ~= text then
        fs._text = text
        fs:SetText(text)
    end
end

-- The panel refreshes every second, so an unchanged color is skipped too.
local function setColor(fs, col, a)
    if fs._col ~= col or fs._colA ~= a then
        fs._col, fs._colA = col, a
        fs:SetTextColor(col.r, col.g, col.b, a)
    end
end

local function hideTip()
    NS.hideTip()
end

-- Hooks rather than scripts, so the theme's hover handlers stay in place.
local function newButton(parent, text, w, h, tipFn)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w or 100, h or 25)

    local label = newLabel(btn, text or "", 11, COL.btnText, "CENTER")
    label:SetPoint("LEFT", 4, 0)
    label:SetPoint("RIGHT", -4, 0)
    label:SetWordWrap(false)
    btn._label = label

    if tipFn then
        btn:HookScript("OnEnter", function(self)
            local tip = tipFn()
            if tip then NS.showTip(self, "ANCHOR_TOP", tip) end
        end)
        btn:HookScript("OnLeave", hideTip)
    end
    NS.themeButton(btn)
    return btn
end

local setBtnStyle = NS.themeButtonState

-- The row starts at the label's 10 px inset and ends at the count's.
local function newPipRow(parent, anchor, yOff)
    local pips = {}
    local gap = 3
    local span = CW - 20
    local pipW = math.floor((span - (CAP_TOTAL - 1) * gap) / CAP_TOTAL)
    -- The pixels rounding leaves over go one each to the last pips, so the
    -- row ends exactly at the count's inset.
    local spare = span - (CAP_TOTAL * pipW + (CAP_TOTAL - 1) * gap)
    local pipH = 6
    local x = 0
    for i = 1, CAP_TOTAL do
        local w = pipW + ((i > CAP_TOTAL - spare) and 1 or 0)
        local t = parent:CreateTexture(nil, "ARTWORK")
        t:SetSize(w, pipH)
        t:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, yOff)
        x = x + w + gap
        t:SetColorTexture(COL.pip_off.r, COL.pip_off.g, COL.pip_off.b, COL.pip_off.a)
        pips[i] = t
    end
    return pips
end

-- Recolouring an unchanged pip still costs, and pips change only on a swap.
local function setPipColor(pip, col, a)
    if pip._fill ~= col or pip._fillA ~= a then
        pip._fill, pip._fillA = col, a
        pip:SetColorTexture(col.r, col.g, col.b, a)
    end
end

local function updatePips(pips, used, remaining)
    local fill = NS.themeCapColor(remaining, COL.accent)
    for i = 1, CAP_TOTAL do
        if i <= used then
            setPipColor(pips[i], fill, 0.92)
        else
            setPipColor(pips[i], COL.pip_off, COL.pip_off.a)
        end
    end
end

-- The template keeps the range, wheel, step and visibility. Theme paints it.
local function setupScrollBar(scrollFrame)
    local sb = scrollFrame and scrollFrame.ScrollBar
    if not sb then return end

    -- At range 0 the template hides the whole bar, not just the knob.
    scrollFrame.scrollBarHideable = true
    scrollFrame:EnableMouseWheel(true)
    sb.scrollStep = 28
    NS.themeScroll(scrollFrame)

    sb:Hide()
    if sb.ScrollUpButton then sb.ScrollUpButton:Hide() end
    if sb.ScrollDownButton then sb.ScrollDownButton:Hide() end
    local thumb = sb.ThumbTexture or (sb.GetThumbTexture and sb:GetThumbTexture())
    if thumb then thumb:Hide() end
end

-- The settings drawer takes the place of the list and notice while open.
-- Its rows scroll, grouped under a header per role.
local settingRows = {}

-- Rows sit ROW_X into the scroll child, boxes BOX_X into the row and labels
-- LABEL_GAP past the box. Control labels start at the same x as row labels.
local ROW_X, BOX_X, LABEL_GAP = 4, 2, 8
local ROW_LABEL_X = ROW_X + BOX_X + LAY.checkSize + LABEL_GAP
local SECTION_H = 20

local function newCheckRow(parent, y, labelText, getFn, setFn, tipText)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(LAY.checkRow)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", ROW_X, -y)
    row:SetPoint("RIGHT", parent, "RIGHT", -ROW_X, 0)

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)

    local box = CreateFrame("Frame", nil, row)
    box:SetSize(LAY.checkSize, LAY.checkSize)
    box:SetPoint("LEFT", BOX_X, 0)
    NS.themeCheck(box, LAY.checkSize)

    local lbl = newLabel(row, labelText, 11, COL.text, "LEFT")
    lbl:SetPoint("LEFT", box, "RIGHT", LABEL_GAP, 0)
    lbl:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    lbl:SetWordWrap(false)

    row._box = box
    row._get = getFn

    row:SetScript("OnClick", function()
        setFn(not getFn())
        refreshSettings()
        refreshPanel()
    end)
    if tipText then
        row:SetScript("OnEnter", function(self)
            NS.showTip(self, "ANCHOR_RIGHT", tipText)
        end)
        row:SetScript("OnLeave", hideTip)
    end
    settingRows[#settingRows + 1] = row
    return row
end

-- The drawer's button rows end at the child's right inset, so a long label
-- never runs under a button.
local CONTROL_R, CONTROL_H, CONTROL_W = -ROW_X, 20, 64

-- A label and a button that steps a value. text() gives the button text.
local function newStepRow(parent, y, labelText, text, onClick, tipText)
    local btn = newButton(parent, text(), CONTROL_W, CONTROL_H, tipText and function()
        return tipText
    end)
    btn:SetPoint("TOPRIGHT", CONTROL_R, -y)
    local lbl = newLabel(parent, labelText, 10, COL.dim, "LEFT")
    lbl:SetPoint("LEFT", parent, "TOPLEFT", ROW_LABEL_X, -(y + CONTROL_H / 2))
    lbl:SetPoint("RIGHT", btn, "LEFT", -4, 0)
    lbl:SetWordWrap(false)
    btn:SetScript("OnClick", function()
        onClick()
        refreshSettings()
    end)
    btn._text = text
    return btn
end

local function sectionHeader(parent, y, text)
    local hdr = newLabel(parent, text, 9, COL.dim, "LEFT")
    hdr:SetPoint("TOPLEFT", parent, "TOPLEFT", ROW_X + BOX_X, -(y + 8))
    return hdr
end

local function settingsDB()
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    return LayerWeaverDB
end

-- A row for a saved flag. defaultOn reads a missing value as on.
local function flagRow(parent, y, key, defaultOn, labelText, tipText, after)
    return newCheckRow(parent, y, labelText, function()
        if defaultOn then return settingsDB()[key] ~= false end
        return settingsDB()[key] == true
    end, function(v)
        settingsDB()[key] = v
        if after then after(v) end
    end, tipText)
end

local function yardsText()
    return string.format(L["%d yd"], tonumber(settingsDB().skipNearYards) or 150)
end

local function delayText()
    return string.format(L["%d s"], NS.autoLeaveDelay())
end

local function buildSettingsPane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetPoint("TOPLEFT", parent._capAnchor, "BOTTOMLEFT", -10, -10)
    pane:SetSize(CW, LAY.bodyH)
    NS.themeCard(pane)
    pane:Hide()

    local scroll = CreateFrame("ScrollFrame", nil, pane, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    setupScrollBar(scroll)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(CW - 28, 1)
    scroll:SetScrollChild(child)

    local step = LAY.checkRow
    local y = 0
    local function header(text)
        sectionHeader(child, y, text)
        y = y + SECTION_H
    end
    local function nextY()
        local at = y
        y = y + step
        return at
    end

    header(L["GENERAL"])
    newCheckRow(child, nextY(), L["Show mini bar"], function()
        return NS.miniBarShown and NS.miniBarShown() or false
    end, function()
        if NS.miniBarToggle then NS.miniBarToggle() end
    end, L["A small movable bar with your layer and a swap button."])
    newCheckRow(child, nextY(), L["Show minimap button"], function()
        return NS.minimapShown and NS.minimapShown() or false
    end, function()
        if NS.minimapToggle then NS.minimapToggle() end
    end, L["Show the LayerWeaver button on the minimap."])
    flagRow(child, nextY(), "tooltipLayer", true, L["Layer on unit tooltips"], L["Add the layer to the tooltip of any creature you point at."])
    flagRow(child, nextY(), "quietChat", true, L["Hide swap spam in chat"], L["Hide the invite, join, leave and loot lines that layer swaps cause. Friends and guild are never hidden."])

    header(L["WHEN YOU SWAP"])
    flagRow(child, nextY(), "autoLeave", true, L["Auto-leave host group"], L["Leave a LayerWeaver host group once the swap is done. The wait is set below."])
    pane._delayBtn = newStepRow(child, nextY(), L["Leave after:"], delayText, function()
        NS.autoLeaveDelayNext()
    end, L["Seconds after joining the host group. A host who has not moved you yet gets at least 4 seconds."])
    flagRow(child, nextY(), "guildLast", true, L["Ask own guild last"], L["Prefer asking non-guild players in your zone before guildmates."])
    flagRow(child, nextY(), "alertToast", false, L["Show a message on layer change"], L["Flash the new layer in the middle of the screen when it changes inside a zone."])
    flagRow(child, nextY(), "alertSound", false, L["Play a sound on layer change"], L["Play a short sound when your layer changes inside a zone."])

    header(L["WHEN YOU HOST"])
    flagRow(child, nextY(), "combatPause", true, L["Pause hosting in combat"], L["Do not invite guests during combat or for 2s after it."])
    flagRow(child, nextY(), "hostGuildOnly", false, L["Host guild members only"], L["Invite only players in your guild. Everyone else is told no host is free."], function(v)
        if v then NS.requestGuildRoster() end
    end)
    -- A client without the mute call gets no row rather than a dead one.
    if NS.noticeCanMute and NS.noticeCanMute() then
        flagRow(
            child,
            nextY(),
            "muteGroupSounds",
            false,
            L["Mute group sounds"],
            L["While you host, silence the invite chime and the voice lines for a full party or a player already in a group."],
            function()
                NS.noticeSyncSounds()
            end
        )
    end
    newCheckRow(child, nextY(), L["Host for LayerAnarchy"], function()
        if NS.anarchyOn and not NS.anarchyOn() then return false end
        return settingsDB().interopAnarchy ~= false
    end, function(v)
        settingsDB().interopAnarchy = v
        if NS.anarchySync then NS.anarchySync() end
        -- A loaded LayerAnarchy keeps the row off, so the click says why.
        if v and NS.anarchyOn and not NS.anarchyOn() then NS.say(L["LayerAnarchy is loaded, so it does the talking for now."]) end
    end, L["Host for LayerAnarchy users on its Forever Layer Hop, VoidNet and AutoLayer networks, and join their layer channels so they can find you. Turns off while LayerAnarchy is loaded."])

    -- Only Forever asks carry a position, so the nearby rows are Forever only.
    if NS.FOREVER then
        flagRow(child, nextY(), "skipNear", false, L["Skip askers near me"], L["Do not invite players standing near you."])
        pane._distBtn = newStepRow(child, nextY(), L["Nearby radius:"], yardsText, function()
            local cur = tonumber(settingsDB().skipNearYards) or 150
            settingsDB().skipNearYards = (cur < 100 and 100) or (cur < 150 and 150) or (cur < 200 and 200) or 50
        end)
    end

    child:SetHeight(y + 4)
    return pane
end

-- A step button's text is rebuilt only when it changes.
local function refreshStep(btn)
    if btn then setText(btn._label, btn._text()) end
end

refreshSettings = function()
    if not (panel and panel._settings) then return end
    for _, row in ipairs(settingRows) do
        local on = row._get()
        -- The drawer refreshes every tick, so an unchanged row is left alone.
        if row._checkOn ~= on then
            row._checkOn = on
            NS.themeCheckState(row._box, on)
        end
    end
    local pane = panel._settings
    refreshStep(pane._delayBtn)
    refreshStep(pane._distBtn)
end

local function getOrCreateRow(child, idx, rows)
    if rows[idx] then return rows[idx] end
    local row = CreateFrame("Button", nil, child)
    row:SetSize(CW - 28, 20)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0)
    row._bg = bg

    local stripe = row:CreateTexture(nil, "ARTWORK")
    stripe:SetSize(2, 14)
    stripe:SetPoint("LEFT", 2, 0)
    stripe:SetColorTexture(COL.accent.r, COL.accent.g, COL.accent.b, 0.95)
    stripe:Hide()
    row._stripe = stripe

    local letter = newLabel(row, "", 11, COL.accent, "LEFT")
    letter:SetPoint("LEFT", 10, 0)
    letter:SetWidth(24)
    row._letter = letter

    local zone = newLabel(row, "", 10, COL.dim, "LEFT")
    zone:SetPoint("LEFT", letter, "RIGHT", 4, 0)
    zone:SetWidth(155)
    zone:SetWordWrap(false)
    row._zone = zone

    local tag = newLabel(row, "", 9, COL.ok, "RIGHT")
    tag:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row._tag = tag

    row:SetScript("OnEnter", function(self)
        self._bg:SetColorTexture(1, 1, 1, 0.08)
    end)
    row:SetScript("OnLeave", function(self)
        local alpha = self._isHere and 0.04 or 0
        self._bg:SetColorTexture(1, 1, 1, alpha)
    end)
    row:SetScript("OnClick", function(self)
        if not self._entry then return end
        if self._isHere then
            NS.requestSetNotice(L["You are already on that layer."], 10)
            return
        end
        if NS.layerIsPrivate() then
            NS.requestSwap(nil)
        else
            NS.requestSwap(self._entry.id)
        end
    end)

    rows[idx] = row
    return row
end

local function savePanelPos()
    if not panel then return end
    local point, _, _, x, y = panel:GetPoint()
    if type(LayerWeaverDB) == "table" and point and x and y then LayerWeaverDB.panelPoint = { point = point, x = x, y = y } end
end

local function buildPanel()
    panel = CreateFrame("Frame", "LayerWeaverPanel", UIParent)
    panel:SetSize(W, H)

    local saved = LayerWeaverDB and LayerWeaverDB.panelPoint
    local point, x, y = NS.savedAnchor(saved)
    if point then
        panel:SetPoint(point, UIParent, point, x, y)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePanelPos()
    end)
    panel:SetClampedToScreen(true)
    panel:SetFrameStrata("DIALOG")
    NS.themeWindow(panel)
    panel:Hide()
    if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "LayerWeaverPanel" end

    local topAccent = newLine(panel, W - 2, COL.accent, 0.85)
    topAccent:SetPoint("TOPLEFT", 1, -1)

    local headerIcon = panel:CreateTexture(nil, "ARTWORK")
    headerIcon:SetTexture(NS.MEDIA .. "logo32")
    headerIcon:SetSize(18, 18)
    headerIcon:SetPoint("TOPLEFT", PAD, LAY.headerY - (LAY.headerH - 18) / 2)
    panel._headerIcon = headerIcon

    local title = newLabel(panel, "LayerWeaver", LAY.titleSize, COL.title, "LEFT")
    title:SetPoint("LEFT", headerIcon, "RIGHT", 8, 0)

    local closeBtn = newButton(panel, "X", LAY.headerH + 4, LAY.headerH, function()
        return L["Close (/lw)"]
    end)
    closeBtn:SetPoint("TOPRIGHT", -PAD, LAY.headerY)
    closeBtn:SetScript("OnClick", function()
        panel:Hide()
    end)

    local cfgBtn = newButton(panel, L["Options"], 58, LAY.headerH, function()
        return L["Toggle settings"]
    end)
    cfgBtn:SetPoint("RIGHT", closeBtn, "LEFT", -LAY.btnGap, 0)
    panel._cfgBtn = cfgBtn

    -- The /lw guild route as a button.
    local guildBtn = newButton(panel, L["Guild"], 52, LAY.headerH, function()
        return L["Ask only your guild in guild chat (/lw guild)."]
    end)
    guildBtn:SetPoint("RIGHT", cfgBtn, "LEFT", -LAY.btnGap, 0)
    guildBtn:SetScript("OnClick", function()
        NS.requestSwapGuild(nil)
        refreshPanel()
    end)
    panel._guildBtn = guildBtn

    local statusCard = CreateFrame("Frame", nil, panel)
    statusCard:SetSize(CW, LAY.statusH)
    statusCard:SetPoint("TOPLEFT", PAD, LAY.cardTop)
    NS.themeCard(statusCard)

    local layerEye = newLabel(statusCard, L["CURRENT LAYER"], 9, COL.dim, "LEFT")
    layerEye:SetPoint("TOPLEFT", 10, -8)

    local layerText = newLabel(statusCard, L["Detecting..."], 15, COL.text, "LEFT")
    layerText:SetPoint("TOPLEFT", layerEye, "BOTTOMLEFT", 0, -2)
    layerText:SetWidth(170) -- clear of the host status on the right
    layerText:SetWordWrap(false)
    panel._layerText = layerText

    local zoneLabel = newLabel(statusCard, "", 10, COL.dim, "LEFT")
    zoneLabel:SetPoint("TOPLEFT", layerText, "BOTTOMLEFT", 0, -2)
    zoneLabel:SetWidth(170)
    zoneLabel:SetWordWrap(false)
    panel._zoneLabel = zoneLabel

    local hostBadge = newLabel(statusCard, L["HOST: ON"], 10, COL.ok, "RIGHT")
    hostBadge:SetPoint("TOPRIGHT", -10, -9)
    panel._hostBadge = hostBadge

    local hostSub = newLabel(statusCard, "", 9, COL.dim, "RIGHT")
    hostSub:SetPoint("TOPRIGHT", hostBadge, "BOTTOMRIGHT", 0, -4)
    hostSub:SetWidth(110)
    hostSub:SetWordWrap(false)
    panel._hostSub = hostSub

    local capLbl = newLabel(panel, L["ZONE SWAPS"], 9, COL.dim, "LEFT")
    capLbl:SetPoint("TOPLEFT", statusCard, "BOTTOMLEFT", 10, -LAY.gap)

    local capCount = newLabel(panel, string.format(L["%d / %d left"], CAP_TOTAL, CAP_TOTAL), 10, COL.ok, "RIGHT")
    capCount:SetPoint("TOPRIGHT", statusCard, "BOTTOMRIGHT", -10, -(LAY.gap - 1))
    panel._capCount = capCount

    local pips = newPipRow(panel, capLbl, -6)
    panel._pips = pips

    local capReset = newLabel(panel, "", 9, COL.warn, "LEFT")
    capReset:SetPoint("TOPLEFT", capLbl, "BOTTOMLEFT", 0, -16)
    panel._capReset = capReset
    panel._capAnchor = capReset

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", capReset, "BOTTOMLEFT", -10, -10)
    body:SetSize(CW, LAY.bodyH)
    panel._body = body

    local noticeCard = CreateFrame("Frame", nil, body)
    noticeCard:SetSize(CW, LAY.noticeH)
    noticeCard:SetPoint("TOPLEFT", 0, 0)
    NS.themeCard(noticeCard)

    local noticeText = newLabel(noticeCard, L["Ready. Press Swap Layer to switch."], 10, COL.dim, "LEFT")
    noticeText:SetPoint("TOPLEFT", 9, -8)
    noticeText:SetPoint("BOTTOMRIGHT", -9, 8)
    noticeText:SetJustifyV("MIDDLE")
    noticeText:SetWordWrap(true)
    panel._noticeText = noticeText

    local listHdr = newLabel(body, L["KNOWN LAYERS"], 9, COL.dim, "LEFT")
    listHdr:SetPoint("TOPLEFT", noticeCard, "BOTTOMLEFT", 0, -LAY.gap)

    local listHint = newLabel(body, L["Click a layer to ask for it"], 9, COL.muted, "RIGHT")
    listHint:SetPoint("TOPRIGHT", noticeCard, "BOTTOMRIGHT", 0, -LAY.gap)
    panel._listHint = listHint

    local listBox = CreateFrame("Frame", nil, body)
    listBox:SetPoint("TOPLEFT", listHdr, "BOTTOMLEFT", 0, -5)
    listBox:SetSize(CW, LAY.listH)
    NS.themeCard(listBox)

    local listFrame = CreateFrame("ScrollFrame", nil, listBox, "UIPanelScrollFrameTemplate")
    listFrame:SetPoint("TOPLEFT", 4, -4)
    listFrame:SetPoint("BOTTOMRIGHT", -24, 4)
    setupScrollBar(listFrame)

    local listChild = CreateFrame("Frame", nil, listFrame)
    listChild:SetSize(CW - 26, 1)
    listFrame:SetScrollChild(listChild)
    panel._listChild = listChild
    panel._listFrame = listFrame
    panel._rows = {}

    panel._settings = buildSettingsPane(panel)
    cfgBtn:SetScript("OnClick", function()
        local showCfg = not panel._settings:IsShown()
        panel._settings:SetShown(showCfg)
        panel._body:SetShown(not showCfg)
        setText(cfgBtn._label, showCfg and L["Back"] or L["Options"])
        -- The layer list skips work while hidden, so Back redraws it.
        if showCfg then
            refreshSettings()
        else
            refreshPanel()
        end
    end)

    -- The three actions share the content width.
    local hostW, kickW = 96, 50
    local swapW = CW - hostW - kickW - LAY.btnGap * 2
    local swapBtn = newButton(panel, L["Swap Layer"], swapW, LAY.actionH, function()
        local role = NS.requestRole()
        if role == "leave" then return L["Leave the host group you joined."] end
        if role == "joining" then return NS.requestRoleText(role) end
        if role ~= "swap" then return L["Stop the current request."] end
        return L["Ask your zone for a different layer. /lw guild asks only your guild."]
    end)
    swapBtn:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -LAY.gap)
    swapBtn:SetScript("OnClick", function()
        NS.requestAction()
    end)
    panel._swapBtn = swapBtn

    local hostBtn = newButton(panel, L["Host: ON"], hostW, LAY.actionH, function()
        return NS.hostPauseReason() or L["Toggle hosting swaps for other players (/lw host)"]
    end)
    hostBtn:SetPoint("LEFT", swapBtn, "RIGHT", LAY.btnGap, 0)
    hostBtn:SetScript("OnClick", function()
        NS.hostSetHosting(not NS.hostIsHosting())
        refreshPanel()
    end)
    panel._hostBtn = hostBtn

    local kickBtn = newButton(panel, L["Kick"], kickW, LAY.actionH, function()
        return L["Remove guests LayerWeaver invited (/lw kick)"]
    end)
    kickBtn:SetPoint("LEFT", hostBtn, "RIGHT", LAY.btnGap, 0)
    kickBtn:SetScript("OnClick", function()
        NS.hostKick()
    end)
    panel._kickBtn = kickBtn

    local ver = newLabel(panel, "v" .. NS.VERSION, 9, COL.muted, "RIGHT")
    ver:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PAD, LAY.footerY)

    local statsLabel = newLabel(panel, "", 9, COL.dim, "LEFT")
    statsLabel:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PAD, LAY.footerY)
    statsLabel:SetPoint("RIGHT", ver, "LEFT", -6, 0)
    panel._statsLabel = statsLabel

    return panel
end

-- The sorted list is kept until the layer set or zone changes, so a tick
-- allocates no list or sort closure.
local listDisplay, listDisplayRev, listDisplayZone
local function displayLayers(zone)
    local rev = (NS.layerRevision and NS.layerRevision()) or 0
    if not listDisplay or listDisplayRev ~= rev or listDisplayZone ~= zone then
        local list = NS.layerList()
        table.sort(list, function(a, b)
            local aHere = (a.zone == zone) and 1 or 0
            local bHere = (b.zone == zone) and 1 or 0
            if aHere ~= bHere then return aHere > bHere end
            return a.n < b.n
        end)
        listDisplay, listDisplayRev, listDisplayZone = list, rev, zone
    end
    return listDisplay
end

local function refreshLayerList()
    if not (panel and panel._body:IsShown()) then return end
    local child = panel._listChild
    local rows = panel._rows
    local zone = NS.playerZoneName()
    local list = displayLayers(zone)
    local cur = NS.layerCurrent()

    local y = 0
    for idx, entry in ipairs(list) do
        local row = getOrCreateRow(child, idx, rows)
        local isHere = cur ~= nil and NS.layerSame(entry.id, cur)
        row._entry = entry

        -- Touch a row's widgets only when a value changes.
        local letter = entry.letter or "?"
        if row._letterText ~= letter then
            row._letterText = letter
            row._letter:SetText(letter)
        end
        if row._isHere ~= isHere then
            row._isHere = isHere
            row._letter:SetTextColor(isHere and COL.ok.r or COL.accent.r, isHere and COL.ok.g or COL.accent.g, isHere and COL.ok.b or COL.accent.b, 1)
            row._stripe:SetShown(isHere)
        end

        local zoneText = entry.zone or "?"
        if row._zoneText ~= zoneText then
            row._zoneText = zoneText
            row._zone:SetText(zoneText)
        end
        -- Leave the row's hover highlight alone while the mouse is on it.
        if not row:IsMouseOver() and row._bgState ~= isHere then
            row._bgState = isHere
            row._bg:SetColorTexture(1, 1, 1, isHere and 0.04 or 0)
        end

        local tagText, tagCol, tagA
        if isHere then
            tagText, tagCol, tagA = L["HERE"], COL.ok, 1
        elseif not NS.FOREVER and entry.nwb then
            tagText, tagCol, tagA = string.format(L["Layer %s"], entry.nwb), COL.dim, 0.7
        else
            tagText, tagCol, tagA = (entry.zone == zone and L["swap"] or ""), COL.dim, 0.5
        end
        if row._tagText ~= tagText or row._tagA ~= tagA then
            row._tagText, row._tagA = tagText, tagA
            row._tag:SetText(tagText)
            row._tag:SetTextColor(tagCol.r, tagCol.g, tagCol.b, tagA)
        end

        if row._y ~= y then
            row._y = y
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        end
        row:Show()
        y = y + LAY.rowStep
    end

    for idx = #list + 1, #rows do
        rows[idx]:Hide()
    end
    local h = math.max(1, y)
    if child._h ~= h then
        child._h = h
        child:SetHeight(h)
    end
    setText(panel._listHint, NS.layerIsPrivate() and L["Click a layer to swap"] or L["Click a layer to ask for it"])
end

refreshPanel = function()
    if not panel or not panel:IsShown() then return end

    local layerStr, layerState, layerNew = NS.layerStatusText(L["Detecting..."])
    if layerState == "layer" and layerNew then
        setColor(panel._layerText, COL.ok, 1)
    elseif layerState == "layer" or layerState == "nwb" then
        setColor(panel._layerText, COL.text, 1)
    else
        setColor(panel._layerText, COL.dim, 1)
    end
    setText(panel._layerText, layerStr)
    setText(panel._zoneLabel, NS.playerZoneName() or "")

    local hostState, hostInfo = NS.hostState()

    if hostState == "off" then
        setText(panel._hostBadge, L["HOST: OFF"])
        setColor(panel._hostBadge, COL.muted, COL.muted.a)
        setText(panel._hostSub, "")
        setText(panel._hostBtn._label, L["Host: OFF"])
        setBtnStyle(panel._hostBtn, STYLE.hostOff)
    elseif hostState == "paused" then
        setText(panel._hostBadge, L["HOST: PAUSED"])
        setColor(panel._hostBadge, COL.warn, 1)
        setText(panel._hostSub, hostInfo)
        setText(panel._hostBtn._label, L["Paused"])
        setBtnStyle(panel._hostBtn, STYLE.hostPause)
    else
        local auto = hostState == "auto"
        setText(panel._hostBadge, auto and string.format(L["HOST: %s"], hostInfo) or L["HOST: ON"])
        setColor(panel._hostBadge, COL.ok, 1)
        setText(panel._hostSub, auto and L["after your swap"] or L["ready"])
        setText(panel._hostBtn._label, L["Host: ON"])
        setBtnStyle(panel._hostBtn, STYLE.hostOn)
    end

    local remaining, resetIn = NS.capStatus()
    local used = CAP_TOTAL - remaining
    updatePips(panel._pips, used, remaining)
    setText(panel._capCount, string.format(L["%d / %d left"], remaining, CAP_TOTAL))
    setColor(panel._capCount, NS.themeCapColor(remaining), 1)
    -- The reset line anchors the body, so a space holds its height.
    if resetIn and remaining <= 0 then
        setText(panel._capReset, string.format(L["Cap resets in %s"], NS.formatClock(resetIn)))
    else
        setText(panel._capReset, " ")
    end

    local evict = NS.layerEvictLeft and NS.layerEvictLeft()
    local leaveIn = NS.requestLeaveCountdown and NS.requestLeaveCountdown()
    local heard = NS.requestHeardSummary and NS.requestHeardSummary()
    local nText = NS.requestNotice()

    if evict and evict > 0 then
        setText(panel._noticeText, string.format(L["Known layers clear in %s"], NS.formatClock(evict)))
        setColor(panel._noticeText, COL.warn, 1)
    elseif leaveIn then
        setText(panel._noticeText, string.format(L["Swapped. Leaving the host group in %ds."], leaveIn))
        setColor(panel._noticeText, COL.ok, 1)
    elseif heard then
        setText(panel._noticeText, (nText and (nText .. "\n") or "") .. heard)
        setColor(panel._noticeText, COL.info, 1)
    elseif nText then
        setText(panel._noticeText, nText)
        setColor(panel._noticeText, COL.info, 1)
    else
        setText(panel._noticeText, L["Ready. Press Swap Layer to switch."])
        setColor(panel._noticeText, COL.dim, 1)
    end

    -- The button is narrow, so it keeps short labels for the shared roles.
    local role = NS.requestRole()
    if role == "leave" then
        setText(panel._swapBtn._label, L["Leave Group"])
        setBtnStyle(panel._swapBtn, STYLE.swapLeave)
    elseif role == "joining" then
        setText(panel._swapBtn._label, L["Joining..."])
        setBtnStyle(panel._swapBtn, STYLE.swapStop)
    elseif role == "stop" then
        setText(panel._swapBtn._label, L["Stop Asking"])
        setBtnStyle(panel._swapBtn, STYLE.swapStop)
    else
        setText(panel._swapBtn._label, L["Swap Layer"])
        setBtnStyle(panel._swapBtn, STYLE.swapIdle)
    end

    local st = NS.hostStats()
    setText(panel._statsLabel, string.format(L["Req: %d  Askers: %d  Inv: %d  Joined: %d"], st.requests, st.askers, st.invites, st.joined))

    if panel._settings:IsShown() then refreshSettings() end
    refreshLayerList()
end

function NS.panelToggle()
    if not panel then buildPanel() end
    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
        refreshPanel()
    end
end

-- A burst of events becomes one refresh 0.1 s later.
local refreshQueued = false
local function runRefresh()
    refreshQueued = false
    refreshPanel()
    if NS.miniBarRefresh then NS.miniBarRefresh() end
    if NS.minimapRefresh then NS.minimapRefresh() end
end

-- The ticker's refresh runs in the ticker's own frame, so an idle second
-- schedules no timer. A queued refresh is about to do the same work.
function NS.onTickRefresh()
    if not refreshQueued then runRefresh() end
end

function NS.onRefresh()
    if refreshQueued then return end
    refreshQueued = true
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        if pcall(C_Timer.After, 0.1, runRefresh) then return end
        -- A refused schedule must not wedge every later refresh.
        refreshQueued = false
    end
    runRefresh() -- no timer could be scheduled
end
