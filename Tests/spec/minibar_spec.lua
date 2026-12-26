-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The mini bar's states, clicks and saved place, on fake frames.

local base = require("Tests.wow_mock")
local UI = require("Tests.fake_ui")

local function world(db, fn)
    local w = { now = 1000, role = "swap", host = "on", left = 5, layer = "Layer A", mark = "A", calls = {} }
    UI.with({
        LayerWeaverDB = db or {},
        GetTime = function()
            return w.now
        end,
        IsShiftKeyDown = function()
            return w.shift == true
        end,
    }, function()
        local function call(name)
            return function()
                w.calls[#w.calls + 1] = name
            end
        end
        local NS = setmetatable({
            showTip = function() end,
            hideTip = function() end,
            layerStatusText = function()
                return w.layer, "layer", w.new == true, w.mark
            end,
            capStatus = function()
                return w.left
            end,
            hostState = function()
                return w.host, w.hostInfo
            end,
            requestRole = function()
                return w.role
            end,
            requestRoleText = function(r)
                return r
            end,
            requestShortNotice = function()
                return w.short
            end,
            requestLeaveCountdown = function()
                return w.leaveIn
            end,
            requestAction = call("action"),
            panelToggle = call("panel"),
            showQuickMenu = call("menu"),
            say = call("say"),
        }, { __index = base })
        for _, file in ipairs({ "Theme", "Widgets", "MiniBar" }) do
            assert(loadfile("UI/" .. file .. ".lua"))("MiniBar", NS)
        end
        NS.miniBarInit()
        fn(NS, w, LayerWeaverMiniBar, LayerWeaverMiniSwapBtn)
    end)
end

-- The mocked player belongs to the Horde.
local SWAP_ICON = "iconhorde64"

describe("mini bar", function()
    it("shows each state by icon and pulses only while asking", function()
        world(nil, function(NS, w, bar, btn)
            assert.are.equal("TooltipBackdropTemplate", bar._template)
            local cases = {
                { "swap", 5, SWAP_ICON, false },
                { "stop", 5, SWAP_ICON, true },
                { "joining", 5, SWAP_ICON, true },
                { "leave", 5, "iconleave64", false },
                { "stop", 0, SWAP_ICON, true },
                { "swap", 0, SWAP_ICON, false },
            }
            for _, c in ipairs(cases) do
                w.role, w.left = c[1], c[2]
                NS.miniBarRefresh()
                assert.are.equal(NS.MEDIA .. c[3], btn._icon._texture)
                assert.are.equal(c[4], btn._pulse:IsPlaying())
            end
            assert.is_nil(btn:GetScript("OnUpdate"))
        end)
    end)

    it("stops the pulse when hidden and starts it again when shown", function()
        world(nil, function(NS, w, bar, btn)
            w.role = "stop"
            NS.miniBarRefresh()
            btn._scripts.OnHide(btn)
            assert.is_false(btn._pulse:IsPlaying())
            NS.miniBarRefresh()
            assert.is_true(btn._pulse:IsPlaying())
        end)
    end)

    it("puts the most pressing state in words", function()
        world(nil, function(NS, w, bar)
            local function reads(text)
                NS.miniBarRefresh()
                assert.are.equal(text, bar._line:GetText())
            end
            reads("Hosting")
            assert.are.equal("A", bar._mark:GetText())
            assert.are.equal("5 / " .. NS.CAP_TOTAL .. " left", bar._cap:GetText())
            local warn = NS.themeColors.danger
            w.left = 0
            NS.miniBarRefresh()
            assert.are.same({ warn.r, warn.g, warn.b }, bar._cap._color)
            w.left = 5
            w.mark, w.layer = nil, "In flight"
            reads("In flight")
            assert.are.equal("?", bar._mark:GetText())
            w.mark = "A"
            w.host, w.hostInfo = "auto", "4:00"
            reads("Host 4:00")
            w.host = "paused"
            reads("Paused")
            w.host = "off"
            reads("Host OFF")
            w.short = "Asking 8..."
            reads("Asking 8...")
            w.leaveIn = 7
            reads("Leave 7s")
        end)
    end)

    it("marks a letter just swapped to, and keeps the host state without one", function()
        world(nil, function(NS, w, bar)
            local gold, ok = NS.themeColors.gold, NS.themeColors.ok
            w.new = true
            NS.miniBarRefresh()
            assert.are.same({ gold.r, gold.g, gold.b }, bar._mark._color)
            w.new = false
            NS.miniBarRefresh()
            assert.are.same({ ok.r, ok.g, ok.b }, bar._mark._color)
            w.mark, w.layer, w.host = nil, "In flight", "off"
            NS.miniBarRefresh()
            assert.are.equal("In flight", bar._line:GetText())
            assert.are.equal("Host OFF", bar._cap:GetText())
        end)
    end)

    it("waits with the pulse while the whole interface is hidden", function()
        world(nil, function(NS, w, _, btn)
            w.role = "stop"
            UIParent:Hide()
            btn._scripts.OnHide(btn)
            NS.miniBarRefresh()
            assert.is_false(btn._pulse:IsPlaying())
            UIParent:Show()
            NS.miniBarRefresh()
            assert.is_true(btn._pulse:IsPlaying())
        end)
    end)

    it("grows with a long line and writes nothing when nothing changed", function()
        world(nil, function(NS, w, bar)
            local width = bar:GetWidth()
            w.short = string.rep("x", 60)
            NS.miniBarRefresh()
            assert.is_true(bar:GetWidth() > width)
            local before = UI.writes
            NS.miniBarRefresh()
            assert.are.equal(before, UI.writes)
        end)
    end)

    it("grows to the left, so the swap button stays under the cursor", function()
        world(nil, function(_, _, bar)
            bar._right, bar._top = 1500, 700
            bar._scripts.OnDragStop(bar)
            assert.are.same({ "TOPRIGHT", UIParent, "TOPRIGHT", -420, -380 }, bar._points[1])
            assert.are.equal("TOPRIGHT", LayerWeaverDB.miniBar.point)
        end)
    end)

    it("opens the panel, the menu, or hides", function()
        world(nil, function(NS, w, bar, btn)
            UI.click(bar)
            UI.click(bar, "RightButton")
            UI.click(btn, "RightButton")
            UI.click(btn)
            assert.are.same({ "panel", "menu", "menu", "action" }, w.calls)
            w.shift = true
            UI.click(bar, "RightButton")
            assert.is_false(NS.miniBarShown())
            assert.is_true(LayerWeaverDB.miniBar.hidden)
            assert.are.equal("say", w.calls[5])
        end)
    end)

    it("ignores the click that ends a drag and one right after a role change", function()
        world(nil, function(NS, w, bar, btn)
            btn._scripts.OnDragStart(btn)
            btn._scripts.OnDragStop(btn)
            UI.click(btn)
            UI.click(bar)
            assert.are.equal(0, #w.calls)
            w.now = 1001
            w.role = "leave"
            NS.miniBarRefresh()
            UI.click(btn)
            assert.are.equal(0, #w.calls)
            w.now = 1002
            UI.click(btn)
            assert.are.same({ "action" }, w.calls)
        end)
    end)

    it("returns to its saved place and stays hidden when it was", function()
        world({ miniBar = { point = "BOTTOMLEFT", x = 12, y = 34, hidden = true } }, function(NS, _, bar)
            assert.is_false(bar:IsShown())
            local p = bar._points[1]
            assert.are.equal("BOTTOMLEFT", p[1])
            assert.are.equal(12, p[4])
            NS.miniBarToggle()
            assert.are.same({ point = "BOTTOMLEFT", x = 12, y = 34, hidden = false }, LayerWeaverDB.miniBar)
        end)
    end)

    it("lets a skin draw the states and stops its own pulse", function()
        world(nil, function(NS, w, _, btn)
            w.role = "stop"
            NS.miniBarRefresh()
            assert.is_true(btn._pulse._playing)
            local drawn = {}
            NS.miniBarDrawWith(function(button, state)
                assert.are.equal(btn, button)
                drawn[#drawn + 1] = state
            end)
            assert.is_false(btn._pulse._playing)
            NS.miniBarRefresh()
            w.role = "leave"
            NS.miniBarRefresh()
            assert.are.same({ "asking", "leave" }, drawn)
        end)
    end)
end)
