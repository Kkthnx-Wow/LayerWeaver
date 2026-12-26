-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- LayerWeaver's one look. The palette, the window sizes and the flat paint
-- shared by the panel, the mini bar and the quick menu. Paint lives on a
-- backing frame one level under each widget, so the widget's own textures,
-- text and children always draw on top of it.

local _, NS = ...

-- Panel and MiniBar keep references to these tables.
local COL = {
    bg = { r = 0.055, g = 0.047, b = 0.039, a = 0.95 },
    barBg = { r = 0.055, g = 0.047, b = 0.039, a = 0.88 },
    menuBg = { r = 0.055, g = 0.047, b = 0.039, a = 0.96 },
    card = { r = 0.035, g = 0.029, b = 0.024, a = 0.82 },
    border = { r = 1, g = 1, b = 1, a = 0.08 },
    barBorder = { r = 1, g = 1, b = 1, a = 0.10 },
    menuBorder = { r = 1, g = 1, b = 1, a = 0.14 },
    accent = { r = 0.494, g = 0.812, b = 1.0, a = 1.0 },
    title = { r = 0.494, g = 0.812, b = 1.0, a = 1.0 },
    text = { r = 1, g = 1, b = 1, a = 0.95 },
    btnText = { r = 1, g = 1, b = 1, a = 0.95 },
    gold = { r = 1, g = 0.82, b = 0, a = 1.0 },
    dim = { r = 1, g = 1, b = 1, a = 0.52 },
    muted = { r = 1, g = 1, b = 1, a = 0.46 }, -- about 4.5:1 on bg
    ok = { r = 0.38, g = 0.84, b = 0.50, a = 1.0 },
    warn = { r = 1, g = 0.71, b = 0.28, a = 1.0 },
    danger = { r = 0.95, g = 0.38, b = 0.38, a = 1.0 },
    info = { r = 0.68, g = 0.78, b = 0.92, a = 1.0 },
    pip_off = { r = 1, g = 1, b = 1, a = 0.11 },
    off = { r = 0.565, g = 0.565, b = 0.565, a = 1.0 }, -- an OFF switch in chat markup
}
NS.themeColors = COL

-- Chat markup for a palette color, built once per color table.
local hexOf = {}
local function hex(col)
    local h = hexOf[col]
    if not h then
        h = string.format("|cff%02x%02x%02x", math.floor(col.r * 255 + 0.5), math.floor(col.g * 255 + 0.5), math.floor(col.b * 255 + 0.5))
        hexOf[col] = h
    end
    return h
end

function NS.themePaint(text, col)
    return hex(col) .. text .. "|r"
end

local ON_TEXT, OFF_TEXT
function NS.themeOnOff(on)
    if not ON_TEXT then
        ON_TEXT, OFF_TEXT = NS.themePaint(NS.L["ON"], COL.ok), NS.themePaint(NS.L["OFF"], COL.off)
    end
    return on and ON_TEXT or OFF_TEXT
end

-- The zone cap turns amber at three moves left and red at none. Above that
-- it takes the caller's color, or green.
local CAP_WARN = 3
function NS.themeCapColor(remaining, normal)
    if remaining <= 0 then return COL.danger end
    if remaining <= CAP_WARN then return COL.warn end
    return normal or COL.ok
end

-- Sizes and spacing, read once when each window is built.
NS.themeLayout = {
    W = 324,
    H = 478,
    pad = 12,
    headerY = -9,
    headerH = 20,
    cardTop = -36,
    statusH = 58,
    gap = 12,
    noticeH = 54,
    listH = 170,
    bodyH = 254,
    actionH = 26,
    btnGap = 6,
    footerY = 9,
    rowStep = 21,
    checkSize = 14,
    checkRow = 22,
    titleSize = 13,
    bar = { minW = 196, minH = 34, padY = 5, padX = 9, buttonH = 32, inset = 5 },
    menu = { rowH = 20, inset = 4 },
}

local BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local BUTTON_BG = { r = 0.095, g = 0.085, b = 0.075, a = 0.78 }
local BUTTON_EDGE = { r = 1, g = 1, b = 1, a = 0.20 }
local ICON_BG = { r = 0.07, g = 0.12, b = 0.16, a = 0.90 }
local CHECK_BG = { r = 0.11, g = 0.10, b = 0.09, a = 0.95 }
local CHECK_EDGE = { r = 1, g = 1, b = 1, a = 0.22 }

local function fill(f, bg, brd, brdA)
    f:SetBackdrop(BACKDROP)
    f:SetBackdropColor(bg.r, bg.g, bg.b, bg.a or 1)
    f:SetBackdropBorderColor(brd.r, brd.g, brd.b, brdA or brd.a or 1)
end

-- The backing frame sits one level under its owner.
local function backingFor(frame)
    if frame._backing then return frame._backing end
    if frame:GetFrameLevel() < 2 then frame:SetFrameLevel(2) end
    local host = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    host:SetAllPoints()
    host:SetFrameLevel(frame:GetFrameLevel() - 1)
    host:EnableMouse(false)
    frame._backing = host
    return host
end

-- kind is nil for the panel, "bar" or "menu".
function NS.themeWindow(frame, kind)
    local host = backingFor(frame)
    if kind == "bar" then
        fill(host, COL.barBg, COL.barBorder)
    elseif kind == "menu" then
        fill(host, COL.menuBg, COL.menuBorder)
    else
        fill(host, COL.bg, COL.border)
    end
end

function NS.themeCard(frame)
    fill(backingFor(frame), COL.card, COL.border)
end

-- Hover lights the edge and the label. Leaving restores the state colors the
-- last themeButtonState call set.
local function buttonEnter(self)
    self._backing:SetBackdropBorderColor(COL.accent.r, COL.accent.g, COL.accent.b, 0.70)
    self._label:SetTextColor(1, 1, 1, 1)
end

local function buttonLeave(self)
    local c = self._brdCol or BUTTON_EDGE
    self._backing:SetBackdropBorderColor(c.r, c.g, c.b, self._brdA or BUTTON_EDGE.a)
    local tc = self._txtCol or COL.text
    self._label:SetTextColor(tc.r, tc.g, tc.b, tc.a or 1)
end

-- Hooks rather than scripts, so a caller's own OnEnter and OnLeave survive.
-- A button is themed once, right after it is built.
function NS.themeButton(btn)
    fill(backingFor(btn), BUTTON_BG, BUTTON_EDGE)
    btn:HookScript("OnEnter", buttonEnter)
    btn:HookScript("OnLeave", buttonLeave)
end

-- A style is { bg, brd, brdA, txt }. An unchanged style is skipped on the 1 s
-- refresh, and a hovered button keeps its highlight until buttonLeave.
function NS.themeButtonState(btn, style)
    if btn._style == style then return end
    btn._style = style
    local bg, brd, txt = style.bg, style.brd, style.txt
    btn._brdCol, btn._brdA, btn._txtCol = brd, style.brdA, txt
    btn._backing:SetBackdropColor(bg.r, bg.g, bg.b, bg.a or 0.82)
    if btn.IsMouseOver and btn:IsMouseOver() then return end
    btn._backing:SetBackdropBorderColor(brd.r, brd.g, brd.b, style.brdA)
    btn._label:SetTextColor(txt.r, txt.g, txt.b, txt.a or 1)
end

function NS.themeIconButton(btn)
    fill(backingFor(btn), ICON_BG, COL.accent, 0.50)
end

function NS.themeCheck(box, size)
    fill(backingFor(box), CHECK_BG, CHECK_EDGE)
    local check = box:CreateTexture(nil, "OVERLAY")
    check:SetSize(size - 6, size - 6)
    check:SetPoint("CENTER")
    check:SetColorTexture(COL.accent.r, COL.accent.g, COL.accent.b, 1)
    box._check = check
end

function NS.themeCheckState(box, on)
    box._check:SetShown(on)
    local c = on and COL.accent or CHECK_EDGE
    box._backing:SetBackdropBorderColor(c.r, c.g, c.b, on and 0.65 or CHECK_EDGE.a)
end

local function tintArrow(tex, a)
    if not tex then return end
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetVertexColor(COL.dim.r, COL.dim.g, COL.dim.b, a)
end

local function paintArrow(btn, path)
    if not btn then return end
    btn:SetSize(18, 16)
    btn:SetNormalTexture(path)
    btn:SetPushedTexture(path)
    btn:SetDisabledTexture(path)
    btn:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = btn:GetHighlightTexture()
    if hl then hl:SetAlpha(0.08) end
    tintArrow(btn:GetNormalTexture(), 0.85)
    tintArrow(btn:GetPushedTexture(), 1)
    tintArrow(btn:GetDisabledTexture(), 0.30)
end

-- The template keeps range, wheel and visibility. Only its art changes.
function NS.themeScroll(scrollFrame)
    local sb = scrollFrame and scrollFrame.ScrollBar
    if not sb then return end
    local track = sb:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(1, 1, 1, 0.05)
    track:SetWidth(2)
    track:SetPoint("TOP", sb, "TOP", 0, 0)
    track:SetPoint("BOTTOM", sb, "BOTTOM", 0, 0)

    local thumb = sb.ThumbTexture or (sb.GetThumbTexture and sb:GetThumbTexture())
    if thumb then
        thumb:SetTexture(NS.MEDIA .. "scroll_thumb")
        thumb:SetTexCoord(0, 1, 0, 1)
        thumb:SetVertexColor(COL.accent.r, COL.accent.g, COL.accent.b, 0.55)
    end
    paintArrow(sb.ScrollUpButton, NS.MEDIA .. "scroll_up")
    paintArrow(sb.ScrollDownButton, NS.MEDIA .. "scroll_down")
end
