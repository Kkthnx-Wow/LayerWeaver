-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The single look covers backing frames, button states and hover, and check boxes.
-- A small fake frame records the paint calls.

local NS = require("Tests.wow_mock")

local function fakeFrame()
    local f = { level = 1, hooks = {}, calls = {} }
    function f:GetFrameLevel()
        return self.level
    end
    function f:SetFrameLevel(n)
        self.level = n
    end
    function f:SetAllPoints() end
    function f:EnableMouse() end
    function f:SetBackdrop(b)
        self.calls.backdrop = b
    end
    function f:SetBackdropColor(r, g, b, a)
        self.calls.bg = { r, g, b, a }
    end
    function f:SetBackdropBorderColor(r, g, b, a)
        self.calls.edge = { r, g, b, a }
    end
    function f:HookScript(script, fn)
        self.hooks[script] = fn
    end
    function f:CreateTexture()
        local t = { shown = nil }
        function t:SetSize() end
        function t:SetPoint() end
        function t:SetColorTexture() end
        function t:SetShown(on)
            self.shown = on
        end
        return t
    end
    return f
end

local function fakeLabel()
    local l = {}
    function l:SetTextColor(r, g, b, a)
        self.color = { r, g, b, a }
    end
    return l
end

describe("theme", function()
    local savedCreate
    before_each(function()
        savedCreate = _G.CreateFrame
        _G.CreateFrame = function()
            return fakeFrame()
        end
        assert(loadfile("UI/Theme.lua"))("LayerWeaver", NS)
    end)
    after_each(function()
        _G.CreateFrame = savedCreate
    end)

    it("paints a backing frame one level under its owner", function()
        local panel = fakeFrame()
        NS.themeWindow(panel)
        local host = panel._backing
        assert.is_truthy(host)
        assert.are.equal(2, panel.level)
        assert.are.equal(1, host.level)
        assert.are.same({ 0.055, 0.047, 0.039, 0.95 }, host.calls.bg)
        -- A second call reuses the same backing frame.
        NS.themeCard(panel)
        assert.are.equal(host, panel._backing)
    end)

    it("uses the bar and menu fills for those windows", function()
        local bar, menu = fakeFrame(), fakeFrame()
        NS.themeWindow(bar, "bar")
        NS.themeWindow(menu, "menu")
        assert.are.equal(0.88, bar._backing.calls.bg[4])
        assert.are.equal(0.96, menu._backing.calls.bg[4])
    end)

    it("restores a button's state colors after hover", function()
        local btn = fakeFrame()
        btn._label = fakeLabel()
        NS.themeButton(btn)
        local warn = NS.themeColors.warn
        NS.themeButtonState(btn, { bg = { r = 0.1, g = 0.1, b = 0.1, a = 0.9 }, brd = warn, brdA = 0.45, txt = warn })
        assert.are.same({ warn.r, warn.g, warn.b, 0.45 }, btn._backing.calls.edge)

        btn.hooks.OnEnter(btn)
        assert.are.same({ 1, 1, 1, 1 }, btn._label.color)
        btn.hooks.OnLeave(btn)
        assert.are.same({ warn.r, warn.g, warn.b, 0.45 }, btn._backing.calls.edge)
        assert.are.same({ warn.r, warn.g, warn.b, 1 }, btn._label.color)
    end)

    it("shows the check mark and accent edge only when on", function()
        local box = fakeFrame()
        NS.themeCheck(box, 14)
        NS.themeCheckState(box, true)
        assert.is_true(box._check.shown)
        assert.are.equal(0.65, box._backing.calls.edge[4])
        NS.themeCheckState(box, false)
        assert.is_false(box._check.shown)
        assert.are.equal(0.22, box._backing.calls.edge[4])
    end)

    it("exposes one fixed layout", function()
        assert.are.equal(324, NS.themeLayout.W)
        assert.are.equal(5, NS.themeLayout.bar.inset)
        assert.are.equal(4, NS.themeLayout.menu.inset)
    end)
end)
