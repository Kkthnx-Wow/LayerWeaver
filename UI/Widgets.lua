-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The parts every LayerWeaver window is made of, all on Blizzard's templates
-- and font objects, so they follow the client's own art and language.

local _, NS = ...

NS.SIDE_TAB_W = 55

local BUTTON_H = 22 -- the height UIPanelButtonTemplate is drawn for
local BIG_BUTTON_H = 30
local CHECK_SIZE = 24
local FILL_SHADE = 0.6 -- keeps white text readable on a filled bar
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local COL, setColor, skinPart = NS.themeColors, NS.setColor, NS.skinPart

function NS.newText(parent, fontObject, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", fontObject)
    if justify then fs:SetJustifyH(justify) end
    fs:SetWordWrap(false)
    -- The colors these fonts have anyway, as palette colors a skin can change.
    setColor(fs, fontObject:find("Highlight", 1, true) and COL.text or COL.gold)
    skinPart("text", fs)
    return fs
end

-- SetText lays out even identical text again, so only a change is assigned.
local function setText(fs, text)
    if fs._text ~= text then
        fs._text = text
        fs:SetText(text)
    end
end
NS.setText = setText

-- kit is a SOUNDKIT name. An older client may lack one.
function NS.playUI(kit)
    local id = type(SOUNDKIT) == "table" and SOUNDKIT[kit]
    if id and type(PlaySound) == "function" then PlaySound(id) end
end

-- tipFn returns the tooltip text, or nil for none. The template has scripts of
-- its own, so these are hooks.
local function addTip(frame, anchor, tipFn)
    frame:HookScript("OnEnter", function(self)
        local tip = tipFn()
        if tip then NS.showTip(self, anchor, tip) end
    end)
    frame:HookScript("OnLeave", NS.hideTip)
end

-- big is for the one action a window is about.
function NS.newButton(parent, text, width, tipFn, big)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, big and BIG_BUTTON_H or BUTTON_H)
    if not big then
        btn:SetNormalFontObject("GameFontNormalSmall")
        btn:SetHighlightFontObject("GameFontHighlightSmall")
        btn:SetDisabledFontObject("GameFontDisableSmall")
    end
    -- A long translation is cut inside the button and never runs over its edge.
    btn.Text:SetWidth(width - 8)
    btn.Text:SetWordWrap(false)
    setText(btn.Text, text)
    if tipFn then addTip(btn, "ANCHOR_TOP", tipFn) end
    skinPart(big and "main" or "button", btn)
    return btn
end

-- Puts the first art this client has on a texture. Forever's own art comes
-- first in every list, then what Classic and TBC ship. Returns whether any was
-- found.
local function setArt(tex, ...)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return false end
    for i = 1, select("#", ...) do
        local atlas = select(i, ...)
        if C_Texture.GetAtlasInfo(atlas) then
            tex:SetAtlas(atlas)
            return true
        end
    end
    return false
end
NS.setArt = setArt

-- The game's options draw a light wash across the row under the cursor.
local ROW_WASH = 0.1

-- get reads the setting, set writes it. The box always shows what get says.
function NS.newCheck(parent, text, get, set, tip)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(CHECK_SIZE, CHECK_SIZE)
    -- The square box and yellow tick of the game's own Options window.
    setArt(box:GetNormalTexture(), "checkbox-minimal")
    setArt(box:GetPushedTexture(), "checkbox-minimal")
    setArt(box:GetCheckedTexture(), "checkmark-minimal")
    box.Text:SetFontObject("GameFontNormalSmall")
    box.Text:SetWordWrap(false)
    setColor(box.Text, COL.gold)
    setText(box.Text, text)

    function box:Refresh()
        local on = get() and true or false
        if self:GetChecked() ~= on then self:SetChecked(on) end
    end

    -- Puts the label on the left of a row this wide and the box on its right,
    -- and makes the whole row clickable.
    function box:SetRowWidth(width)
        local reach = width - CHECK_SIZE
        self.Text:ClearAllPoints()
        self.Text:SetPoint("RIGHT", self, "LEFT", -6, 0)
        self.Text:SetWidth(reach - 12)
        self.Text:SetJustifyH("LEFT")
        self:SetHitRectInsets(-reach, 0, 0, 0)
        local wash = self:CreateTexture(nil, "HIGHLIGHT")
        wash:SetColorTexture(1, 1, 1, ROW_WASH)
        wash:SetPoint("TOPLEFT", -reach, 0)
        wash:SetPoint("BOTTOMRIGHT")
        self.wash = wash
        skinPart("row", self)
    end

    box:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
        NS.playUI(self:GetChecked() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
    end)
    if tip then addTip(box, "ANCHOR_RIGHT", function()
        return tip
    end) end
    box:Refresh()
    skinPart("check", box)
    return box
end

-- The bar hides itself while everything fits.
function NS.newScroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:EnableMouseWheel(true)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)

    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 5, -2)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 5, 2)
    ScrollUtil.InitScrollFrameWithScrollBar(scroll, bar)
    bar:SetHideIfUnscrollable(true)
    scroll.ScrollBar = bar
    skinPart("scroll", scroll)
    return scroll, child
end

-- The swap icon: an orc or a human stepping out of a portal, by faction.
function NS.swapIcon()
    local side = NS.safeStr(UnitFactionGroup, "player")
    return NS.MEDIA .. (side == "Horde" and "iconhorde64" or "iconalliance64")
end

-- The large name at the top of a page, over a glowing line.
function NS.newTitle(parent)
    local line = parent:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOM", parent, "TOP", 0, -64)
    if setArt(line, "UI-Character-Info-Honor-LevelBG") then
        line:SetSize(310, 55)
    else
        setArt(line, "ChallengeMode-RankLineDivider")
        line:SetSize(260, 9)
    end
    local title = NS.newText(parent, "GameFontNormalHuge", "CENTER")
    title:SetPoint("CENTER", parent, "TOP", 0, -45)
    title:SetWidth(212) -- clear of the portrait
    title.line = line
    skinPart("title", title)
    return title
end

-- A section heading in the frame of the character window's stat groups.
function NS.newHeading(parent, text)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(204, 34)
    local art = f:CreateTexture(nil, "BACKGROUND")
    art:SetAllPoints()
    setArt(art, "UI-Character-Info-Title")
    local fs = NS.newText(f, "GameFontHighlight", "CENTER")
    fs:SetPoint("CENTER", 0, 1)
    fs:SetWidth(176)
    setText(fs, text)
    f.art, f.Text = art, fs
    skinPart("heading", f)
    return f
end

-- A tab on the window's right edge. The art is wider than it looks, with
-- empty space on its right, so the icon sits left of the middle.
function NS.newSideTab(parent, icon, name, onClick)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(NS.SIDE_TAB_W, 55)
    local bg = tab:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("CENTER")
    bg:SetSize(NS.SIDE_TAB_W, 60)
    setArt(bg, "common-sidetab", "QuestLog-tab-side")
    local art = tab:CreateTexture(nil, "ARTWORK")
    art:SetPoint("CENTER", -3, 0)
    art:SetSize(34, 34)
    art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    art:SetTexture(icon)
    local selected = tab:CreateTexture(nil, "OVERLAY")
    selected:SetAllPoints(bg)
    setArt(selected, "common-sidetab-selected", "QuestLog-Tab-side-Glow-Select")
    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints(bg)
    setArt(hover, "common-sidetab-hover", "QuestLog-Tab-side-Glow-hover")

    function tab:SetSelected(on)
        selected:SetShown(on)
        self.selected = on
    end
    tab:SetScript("OnClick", function()
        NS.playUI("IG_CHARACTER_INFO_TAB")
        onClick()
    end)
    tab:SetScript("OnMouseDown", function()
        art:SetPoint("CENTER", -2, -1)
    end)
    tab:SetScript("OnMouseUp", function()
        art:SetPoint("CENTER", -3, 0)
    end)
    addTip(tab, "ANCHOR_RIGHT", function()
        return name
    end)
    tab.SelectedTexture, tab.HighlightTexture = selected, hover
    skinPart("tab", tab)
    return tab
end

-- The zone swaps left, drawn like a reputation bar with its text on top.
-- Forever has that bar as a template. The other clients get the classic
-- status bar in an inset frame of the same size.
function NS.newCapBar(parent)
    local total = NS.CAP_TOTAL
    if NS.FOREVER and type(ColoredProgressBarMixin) == "table" then
        local bar = CreateFrame("Frame", nil, parent, "ColoredProgressBarTemplate")
        bar.Text:SetFontObject("GameFontHighlightSmall")
        function bar:SetLeft(left)
            if self.left == left then return end
            self.left = left
            setColor(self.Text, left > 0 and COL.text or COL.danger)
            local kind, col = ColoredProgressBarMixin.ColorType, NS.themeCapColor(left)
            local green = col == COL.ok
            self:SetFillTextureByColorType(green and kind.Green or kind.White)
            local r, g, b = 1, 1, 1
            if not green then
                r, g, b = col.r * FILL_SHADE, col.g * FILL_SHADE, col.b * FILL_SHADE
            end
            self.Fill:SetVertexColor(r, g, b)
            self:SetFillPercent(left / total)
        end
        setColor(bar.Text, COL.text)
        skinPart("bar", bar)
        return bar
    end

    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(29)
    local box = CreateFrame("Frame", nil, bar, "InsetFrameTemplate")
    box:SetPoint("LEFT")
    box:SetPoint("RIGHT")
    box:SetHeight(20)
    local fill = CreateFrame("StatusBar", nil, box)
    fill:SetPoint("TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", -3, 3)
    fill:SetStatusBarTexture(BAR_TEXTURE)
    fill:SetMinMaxValues(0, total)
    bar.Text = NS.newText(fill, "GameFontHighlightSmall", "CENTER")
    bar.Text:SetPoint("LEFT")
    bar.Text:SetPoint("RIGHT")
    function bar:SetLeft(left)
        if self.left == left then return end
        self.left = left
        setColor(self.Text, left > 0 and COL.text or COL.danger)
        local col = NS.themeCapColor(left)
        fill:SetStatusBarColor(col.r * FILL_SHADE, col.g * FILL_SHADE, col.b * FILL_SHADE)
        fill:SetValue(left)
    end
    return bar
end
