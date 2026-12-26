-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Fake frames for the window specs. A frame remembers its template, scripts,
-- shown state and text, and counts every setter call. A method it does not
-- know does nothing, so the specs test behavior and not looks.

local UI = { writes = 0, frames = {} }

local Frame = {}

-- Parts a Blizzard template adds, by template name.
local PARTS = {
    PortraitFrameTemplate = { "CloseButton" },
    ColoredProgressBarTemplate = { "Fill", "Text" },
    UIPanelButtonTemplate = { "Text" },
    UICheckButtonTemplate = { "Text" },
}

local function make(kind, name, parent, template)
    local f = { _kind = kind, _name = name, _parent = parent, _template = template, _shown = true, _scripts = {}, _points = {}, _w = 0, _h = 0 }
    UI.frames[#UI.frames + 1] = f
    setmetatable(f, {
        __index = function(_, key)
            local m = Frame[key]
            if m then return m end
            -- Only a name that reads like a method answers, so a missing
            -- field stays nil.
            if type(key) == "string" and string.find(key, "^%u%l+%u") then
                return function() end
            end
            return nil
        end,
    })
    for _, part in ipairs(PARTS[template] or {}) do
        f[part] = make(part == "Text" and "FontString" or "Frame", nil, f)
    end
    if name then _G[name] = f end
    return f
end

local function write(self)
    UI.writes = UI.writes + 1
    return self
end

function Frame:CreateFontString(_, _, font)
    local fs = make("FontString", nil, self)
    fs._font = font
    return fs
end
function Frame:CreateTexture()
    return make("Texture", nil, self)
end
function Frame:CreateAnimationGroup()
    local g = make("AnimationGroup", nil, self)
    g._playing = false
    return g
end
function Frame:CreateAnimation()
    return make("Animation", nil, self)
end
function Frame:Play()
    self._playing = true
end
function Frame:Stop()
    self._playing = false
end
function Frame:IsPlaying()
    return self._playing
end
function Frame:GetParent()
    return self._parent
end
function Frame:SetScript(name, fn)
    self._scripts[name] = fn
end
function Frame:HookScript(name, fn)
    local old = self._scripts[name]
    self._scripts[name] = old and function(...)
        old(...)
        fn(...)
    end or fn
end
function Frame:GetScript(name)
    return self._scripts[name]
end
function Frame:Show()
    self._shown = true
end
function Frame:Hide()
    local was = self._shown
    self._shown = false
    if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Frame:SetShown(on)
    if on then
        self:Show()
    else
        self:Hide()
    end
end
function Frame:IsShown()
    return self._shown
end
-- Shown, and so is every parent.
function Frame:IsVisible()
    local f = self
    while f do
        if not f._shown then return false end
        f = f._parent
    end
    return true
end
function Frame:SetText(text)
    write(self)._text = text
end
function Frame:GetText()
    return self._text
end
function Frame:GetStringWidth()
    return #(self._text or "") * 6
end
function Frame:GetStringHeight()
    return 12
end
function Frame:IsMouseOver()
    return false
end
function Frame:SetTextColor(r, g, b)
    write(self)._color = { r, g, b }
end
function Frame:SetStatusBarColor(r, g, b)
    write(self)._color = { r, g, b }
end
function Frame:SetValue(v)
    write(self)._value = v
end
function Frame:SetMinMaxValues(lo, hi)
    self._min, self._max = lo, hi
end
function Frame:EnableMouse(on)
    self._mouse = on
end
function Frame:SetTexture(path)
    write(self)._texture = path
end
function Frame:SetVertexColor(r, g, b)
    write(self)._tint = { r, g, b }
end
function Frame:SetSize(w, h)
    write(self)
    self._w, self._h = w, h
end
function Frame:SetWidth(w)
    write(self)._w = w
end
function Frame:SetHeight(h)
    write(self)._h = h
end
function Frame:GetWidth()
    return self._w
end
function Frame:GetHeight()
    return self._h
end
function Frame:SetPoint(...)
    write(self)
    self._points[#self._points + 1] = { ... }
end
function Frame:ClearAllPoints()
    self._points = {}
end
function Frame:SetAtlas(name)
    write(self)._atlas = name
end
function Frame:SetFontObject(font)
    write(self)._font = font
end
function Frame:SetFillPercent(p)
    write(self)._value = p
end
function Frame:SetEnabled(on)
    self._enabled = on
end
function Frame:IsEnabled()
    return self._enabled ~= false
end
-- Where a test puts a frame on a 1920 by 1080 screen.
function Frame:GetLeft()
    return self._left
end
function Frame:GetRight()
    return self._right
end
function Frame:GetTop()
    return self._top
end
function Frame:GetPoint()
    local p = self._points[1] or {}
    return p[1], p[2], p[3], p[4], p[5]
end
function Frame:SetClampedToScreen(on)
    self._clamped = on
end
-- The textures a button template brings.
local function part(key)
    return function(self)
        self[key] = self[key] or make("Texture", nil, self)
        return self[key]
    end
end
Frame.GetNormalTexture = part("_normal")
Frame.GetPushedTexture = part("_pushed")
Frame.GetCheckedTexture = part("_check")
function Frame:SetChecked(on)
    write(self)._checked = on
end
function Frame:GetChecked()
    return self._checked == true
end
function Frame:SetID(id)
    self._id = id
end
function Frame:GetID()
    return self._id
end
function Frame:SetTitle(text)
    self._title = text
end

-- A click as the game delivers it: a check button toggles before its script.
function UI.click(f, button)
    if f._kind == "CheckButton" then f._checked = not f._checked end
    f._scripts.OnClick(f, button or "LeftButton")
end

-- Runs fn with the fake client in place and puts the real globals back.
function UI.with(extra, fn)
    local fakes = {
        CreateFrame = function(kind, name, parent, template)
            return make(kind, name, parent, template)
        end,
        UIParent = false,
        UISpecialFrames = {},
        time = function()
            return 0
        end,
        GameTooltip = make("GameTooltip"),
        ScrollUtil = { InitScrollFrameWithScrollBar = function() end },
        -- Every client has the art it is asked for.
        C_Texture = {
            GetAtlasInfo = function(name)
                return { name = name }
            end,
        },
        ColoredProgressBarMixin = { ColorType = { Red = 1, Green = 2, Blue = 3, White = 4 } },
        LayerWeaverDB = {},
        LayerWeaverPanel = false,
        LayerWeaverMiniBar = false,
        LayerWeaverMiniSwapBtn = false,
    }
    for k, v in pairs(extra or {}) do
        fakes[k] = v
    end
    local saved = {}
    for k in pairs(fakes) do
        saved[k] = rawget(_G, k)
    end
    for k, v in pairs(fakes) do
        _G[k] = v or nil
    end
    UIParent = make("Frame")
    UIParent._top, UIParent._right = 1080, 1920
    UI.writes, UI.frames = 0, {}
    local ok, err = pcall(fn)
    for k in pairs(fakes) do
        _G[k] = saved[k]
    end
    assert(ok, err)
end

return UI
