-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The parts every LayerWeaver window is made of, all on Blizzard's templates
-- and font objects, so they follow the client's own art and language.

local _, NS = ...

local BUTTON_H = 22 -- the height UIPanelButtonTemplate is drawn for
local CHECK_SIZE = 24
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

function NS.newText(parent, fontObject, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", fontObject)
    if justify then fs:SetJustifyH(justify) end
    fs:SetWordWrap(false)
    return fs
end

-- SetText lays out even identical text again, so only a change is assigned.
function NS.setText(fs, text)
    if fs._text ~= text then
        fs._text = text
        fs:SetText(text)
    end
end

function NS.setColor(fs, col)
    if fs._col ~= col then
        fs._col = col
        fs:SetTextColor(col.r, col.g, col.b)
    end
end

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

function NS.newButton(parent, text, width, tipFn)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, BUTTON_H)
    btn:SetNormalFontObject("GameFontNormalSmall")
    btn:SetHighlightFontObject("GameFontHighlightSmall")
    btn:SetDisabledFontObject("GameFontDisableSmall")
    -- A long translation is cut inside the button and never runs over its edge.
    btn.Text:SetWidth(width - 12)
    btn.Text:SetWordWrap(false)
    NS.setText(btn.Text, text)
    if tipFn then addTip(btn, "ANCHOR_TOP", tipFn) end
    return btn
end

-- get reads the setting, set writes it. The box always shows what get says.
function NS.newCheck(parent, text, get, set, tip)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(CHECK_SIZE, CHECK_SIZE)
    box.Text:SetFontObject("GameFontHighlightSmall")
    box.Text:SetWordWrap(false)
    NS.setText(box.Text, text)

    function box:Refresh()
        local on = get() and true or false
        if self:GetChecked() ~= on then self:SetChecked(on) end
    end

    -- Bounds the label and makes it clickable along with the box.
    function box:SetLabelWidth(width)
        self.Text:SetWidth(width)
        self.Text:SetJustifyH("LEFT")
        self:SetHitRectInsets(0, -width, 0, 0)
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
    return scroll, child
end

function NS.newStatusBar(parent)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture(BAR_TEXTURE)
    return bar
end
