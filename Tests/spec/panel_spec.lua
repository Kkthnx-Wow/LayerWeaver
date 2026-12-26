-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The main window and its Options tab, on fake frames.

local base = require("Tests.wow_mock")
local UI = require("Tests.fake_ui")

local function world(globals, fn)
    UI.with(globals, function()
        local w = { role = "swap", host = "on", left = 6, layers = {}, rev = 1, calls = {}, timers = {} }
        local function call(name)
            return function(...)
                w.calls[#w.calls + 1] = { name, ... }
            end
        end
        local NS = setmetatable({
            VERSION = "9.9",
            showTip = function() end,
            hideTip = function() end,
            layerStatusText = function(empty)
                if not w.current then return empty, "none", false end
                return "Layer " .. w.current, "layer", w.new == true
            end,
            layerCurrent = function()
                return w.current
            end,
            layerSame = function(a, b)
                return a == b
            end,
            layerList = function()
                local out = {}
                for i, l in ipairs(w.layers) do
                    out[i] = l
                end
                return out
            end,
            layerRevision = function()
                return w.rev
            end,
            layerIsPrivate = function()
                return w.private == true
            end,
            layerEvictLeft = function()
                return nil
            end,
            playerZoneName = function()
                return "Durotar"
            end,
            hostState = function()
                return w.host, w.hostInfo
            end,
            hostPauseReason = function() end,
            hostIsHosting = function()
                return w.host ~= "off"
            end,
            hostSetHosting = call("host"),
            hostKick = call("kick"),
            hostStats = function()
                return { requests = 1, askers = 2, invites = 3, joined = 4 }
            end,
            capStatus = function()
                return w.left, w.resetIn
            end,
            requestRole = function()
                return w.role
            end,
            requestRoleText = function(r)
                return r
            end,
            requestBlockedText = function()
                return w.blocked
            end,
            requestAction = call("action"),
            requestSwap = call("swap"),
            requestSwapGuild = call("guild"),
            requestSetNotice = call("notice"),
            requestNotice = function()
                return w.notice
            end,
            requestLeaveCountdown = function()
                return w.leaveIn
            end,
            requestHeardSummary = function()
                return w.heard
            end,
            noticeCanMute = function()
                return w.canMute ~= false
            end,
            noticeSyncSounds = call("mute"),
            requestGuildRoster = call("roster"),
            miniBarShown = function()
                return true
            end,
            miniBarToggle = call("mini"),
            minimapShown = function()
                return true
            end,
            minimapToggle = call("minimap"),
            anarchyOn = function()
                return w.anarchy ~= false
            end,
            anarchySync = call("anarchy"),
            say = call("say"),
        }, { __index = base })
        for _, file in ipairs({ "Theme", "Widgets", "Options", "Panel" }) do
            assert(loadfile("UI/" .. file .. ".lua"))("Panel", NS)
        end
        function w.open()
            NS.panelToggle()
            w.panel = LayerWeaverPanel
            return w.panel
        end
        fn(NS, w)
    end)
end

local function layer(i, zone)
    return { id = "id" .. i, n = i, letter = string.char(64 + i), zone = zone or "Durotar" }
end

describe("main window", function()
    it("is one of the game's portrait windows, closed by Escape", function()
        world(nil, function(NS, w)
            local p = w.open()
            assert.are.equal("PortraitFrameTemplate", p._template)
            assert.are.equal("LayerWeaver", p._title)
            assert.are.equal("LayerWeaverPanel", UISpecialFrames[1])
            NS.panelToggle()
            assert.is_false(p:IsShown())
            assert.are.equal(1, #UISpecialFrames)
        end)
    end)

    it("writes the hosting state out in words", function()
        world(nil, function(NS, w)
            local p = w.open()
            local cases = {
                { "on", nil, "Hosting", "Host: ON" },
                { "off", nil, "Host OFF", "Host: OFF" },
                { "paused", "in combat", "Paused: in combat", "Host: ON" },
                { "auto", "4:00", "Host 4:00, after your swap", "Host: ON" },
            }
            for _, c in ipairs(cases) do
                w.host, w.hostInfo = c[1], c[2]
                NS.onTickRefresh()
                assert.are.equal(c[3], p._hostText:GetText())
                assert.are.equal(c[4], p._hostBtn.Text:GetText())
            end
        end)
    end)

    it("names what the swap button does now", function()
        world(nil, function(NS, w)
            local p = w.open()
            for role, text in pairs({ swap = "Swap Layer", stop = "Stop Asking", joining = "Joining...", leave = "Leave Group" }) do
                w.role = role
                NS.onTickRefresh()
                assert.are.equal(text, p._swapBtn.Text:GetText())
            end
            UI.click(p._swapBtn)
            UI.click(p._guildBtn)
            UI.click(p._kickBtn)
            UI.click(p._hostBtn)
            assert.are.equal("action", w.calls[1][1])
            assert.are.equal("guild", w.calls[2][1])
            assert.are.equal("kick", w.calls[3][1])
            assert.are.same({ "host", false }, w.calls[4])
        end)
    end)

    it("shows the swaps left and when an empty cap frees up", function()
        world(nil, function(NS, w)
            local p = w.open()
            assert.are.equal(6, p._capBar.left)
            assert.are.equal("Zone swaps: 6 / " .. NS.CAP_TOTAL .. " left", p._capBar.Text:GetText())
            w.left, w.resetIn = 0, 65
            NS.onTickRefresh()
            assert.are.equal(0, p._capBar.left)
            assert.are.equal("Cap resets in 1:05", p._capBar.Text:GetText())
        end)
    end)

    it("lists layers of this zone first and says so when there are none", function()
        world(nil, function(NS, w)
            local p = w.open()
            assert.is_true(p._layers._empty:IsShown())
            for i = 1, 30 do
                w.layers[i] = layer(i, i % 2 == 0 and "Durotar" or "Ashenvale")
            end
            w.rev, w.current = 2, "id4"
            NS.onTickRefresh()
            local rows = p._layers._cards
            assert.are.equal(30, #rows)
            assert.is_false(p._layers._empty:IsShown())
            assert.are.equal("B", rows[2]._letter:GetText())
            assert.are.equal("You are here", rows[1]._tag:GetText())
            assert.are.equal("Seen just now", rows[2]._tag:GetText())
            assert.is_true(rows[2]._icon:IsShown())
            assert.is_false(rows[1]._icon:IsShown())
            assert.is_false(rows[30]._icon:IsShown())
            assert.are.equal("Ashenvale", rows[30]._zone:GetText())
            w.layers, w.rev = { layer(1) }, 3
            NS.onTickRefresh()
            assert.is_true(rows[1]:IsShown())
            assert.is_false(rows[2]:IsShown())
        end)
    end)

    it("puts your own layer first, then the ones seen last", function()
        world({
            time = function()
                return 5000
            end,
        }, function(NS, w)
            w.layers = { layer(1), layer(2), layer(3), layer(4, "Elwynn") }
            for i, last in ipairs({ 4000, 4500, 4800, 4900 }) do
                w.layers[i].last = last
            end
            w.current = "id1"
            local cards = w.open()._layers._cards
            local function order()
                return cards[1]._entry.letter .. cards[2]._entry.letter .. cards[3]._entry.letter .. cards[4]._entry.letter
            end
            assert.are.equal("ACBD", order())
            -- A move to a known layer changes no list, only which one is yours.
            w.current = "id2"
            NS.onTickRefresh()
            assert.are.equal("BCAD", order())
        end)
    end)

    it("makes room for the scroll bar only when it is needed", function()
        world(nil, function(NS, w)
            for i = 1, 5 do
                w.layers[i] = layer(i)
            end
            local page = w.open()._layers
            local wide = page._child:GetWidth()
            w.layers[6] = layer(6)
            w.rev = w.rev + 1
            NS.onTickRefresh()
            assert.is_true(page._child:GetWidth() <= wide - 17)
        end)
    end)

    it("says how long ago each layer was seen, and what a click does", function()
        local now = 5000
        world({
            time = function()
                return now
            end,
        }, function(NS, w)
            local tip
            NS.showTip = function(_, _, text)
                tip = text
            end
            w.layers = { layer(1), layer(2), layer(3) }
            w.layers[1].last, w.layers[2].last, w.layers[3].last = now - 59, now - 60, now - 1800
            local cards = w.open()._layers._cards
            assert.are.equal("Seen just now", cards[1]._tag:GetText())
            assert.are.equal("Seen 1 min ago", cards[2]._tag:GetText())
            assert.are.equal("Seen 30 min ago", cards[3]._tag:GetText())
            now = now + 60
            NS.onTickRefresh()
            assert.are.equal("Seen 2 min ago", cards[2]._tag:GetText())
            cards[1]._scripts.OnEnter(cards[1])
            assert.are.equal("Click to ask", tip)
            w.private = true
            cards[1]._scripts.OnEnter(cards[1])
            assert.are.equal("Click to swap", tip)
        end)
    end)

    it("never leaves a host group through a card, and skips other zones", function()
        world(nil, function(NS, w)
            w.layers = { layer(1), layer(2, "Elwynn") }
            local cards = w.open()._layers._cards
            for _, role in ipairs({ "leave", "joining" }) do
                w.role = role
                UI.click(cards[1])
                assert.are.equal(0, #w.calls, role)
            end
            w.role = "swap"
            assert.is_true(cards[1]._mouse)
            assert.is_false(cards[2]._mouse)
        end)
    end)

    it("says why a swap cannot work before calling it ready", function()
        world(nil, function(NS, w)
            local p = w.open()
            local function line()
                NS.onTickRefresh()
                return p._notice:GetText()
            end
            assert.are.equal("Ready. Press Swap Layer to switch.", line())
            w.blocked = "Instances have no layers."
            assert.are.equal("Instances have no layers.", line())
            w.role = "leave"
            assert.are.equal("Leave the host group you joined.", line())
            w.notice = "Asked in General..."
            assert.are.equal("Asked in General...", line())
        end)
    end)

    it("shows every option without scrolling", function()
        world(nil, function(_, w)
            local p = w.open()
            UI.click(p._tabOptions)
            local child = p._options.controls[1]:GetParent()
            assert.is_true(p:GetHeight() - 74 - 30 >= child:GetHeight())
        end)
    end)

    it("asks for the clicked layer, or any layer on a private build", function()
        world(nil, function(NS, w)
            w.layers, w.current = { layer(1), layer(2) }, "id1"
            local rows = w.open()._layers._cards
            UI.click(rows[1])
            assert.are.equal("notice", w.calls[1][1])
            UI.click(rows[2])
            assert.are.same({ "swap", "id2" }, w.calls[2])
            w.private = true
            UI.click(rows[2])
            assert.are.same({ "swap" }, w.calls[3])
        end)
    end)

    it("writes nothing when nothing changed, and nothing while closed", function()
        world(nil, function(NS, w)
            w.layers, w.current = { layer(1), layer(2) }, "id1"
            w.open()
            NS.onTickRefresh()
            local before = UI.writes
            NS.onTickRefresh()
            assert.are.equal(before, UI.writes)
            NS.panelToggle()
            w.role, w.host = "stop", "off"
            NS.onTickRefresh()
            assert.are.equal(before, UI.writes)
        end)
    end)

    it("is as tall as its cards, up to five", function()
        world(nil, function(NS, w)
            local p = w.open()
            local function tall(n)
                w.layers, w.rev = {}, w.rev + 1
                for i = 1, n do
                    w.layers[i] = layer(i)
                end
                NS.onTickRefresh()
                return p:GetHeight()
            end
            assert.are.equal(tall(0), tall(2))
            assert.is_true(tall(3) > tall(2))
            assert.are.equal(tall(5), tall(30))
        end)
    end)

    it("hangs from its top left corner, so buttons stay put as it grows", function()
        world(nil, function(_, w)
            local p = w.open()
            p._left, p._top = 100, 900
            p._scripts.OnDragStop(p)
            assert.are.same({ "TOPLEFT", UIParent, "TOPLEFT", 100, -180 }, p._points[1])
            assert.are.same({ point = "TOPLEFT", x = 100, y = -180 }, LayerWeaverDB.panelPoint)
        end)
    end)

    it("returns to its saved place and stays on the screen", function()
        world({ LayerWeaverDB = { panelPoint = { point = "TOPLEFT", x = 5000, y = -20 } } }, function(_, w)
            local p = w.open()
            assert.are.equal("TOPLEFT", p._points[1][1])
            assert.are.equal(5000, p._points[1][4])
            assert.is_true(p._clamped)
        end)
        world({ LayerWeaverDB = { panelPoint = { point = "NOWHERE" } } }, function(_, w)
            assert.are.equal("CENTER", w.open()._points[1][1])
        end)
    end)

    it("switches between the list and the options", function()
        world(nil, function(NS, w)
            local p = w.open()
            UI.click(p._tabOptions)
            assert.is_true(p._tabOptions.selected)
            assert.is_false(p._tabLayers.selected)
            assert.is_true(#p._tabOptions._points > 0 and #p._tabLayers._points > 0)
            assert.is_false(p._layers:IsShown())
            assert.is_true(p._options:IsShown())
            w.layers, w.rev = { layer(1) }, 2
            NS.onTickRefresh()
            assert.are.equal(0, #p._layers._cards)
            UI.click(p._tabLayers)
            assert.are.equal(1, #p._layers._cards)
        end)
    end)
end)

describe("options tab", function()
    -- Every saved setting in its order, with what a new player gets.
    local ORDER = {
        { "tooltipLayer", true },
        { "quietChat", true },
        { "autoAccept", true },
        { "autoLeave", true },
        { "autoLeaveDelay" },
        { "guildLast", true },
        { "alertToast", false },
        { "alertSound", false },
        { "combatPause", true },
        { "hostGuildOnly", false },
        { "muteGroupSounds", false },
        { "interopAnarchy", true },
        { "skipNear", false, "forever" },
        { "skipNearYards", nil, "forever" },
    }

    local function byKey(p)
        local list, map = {}, {}
        for _, c in ipairs(p._options.controls) do
            if c.key then
                list[#list + 1] = c.key
                map[c.key] = c
            end
        end
        return list, map
    end

    it("keeps every setting, its order and its default", function()
        world(nil, function(NS, w)
            local p = w.open()
            UI.click(p._tabOptions)
            local want = {}
            local got, map = byKey(p)
            for _, o in ipairs(ORDER) do
                if not o[3] or NS.FOREVER then
                    want[#want + 1] = o[1]
                    if o[2] ~= nil then assert.are.equal(o[2], map[o[1]]:GetChecked(), o[1]) end
                end
            end
            assert.are.same(want, got)
            assert.are.same({}, LayerWeaverDB)
        end)
    end)

    it("saves a click and undoes it with the next", function()
        world(nil, function(_, w)
            local p = w.open()
            UI.click(p._tabOptions)
            local _, map = byKey(p)
            for _, o in ipairs(ORDER) do
                if o[2] ~= nil and map[o[1]] then
                    UI.click(map[o[1]])
                    assert.are.equal(not o[2], LayerWeaverDB[o[1]], o[1])
                    UI.click(map[o[1]])
                    assert.are.equal(o[2], LayerWeaverDB[o[1]], o[1])
                end
            end
        end)
    end)

    it("steps through the delays and the radius", function()
        world(nil, function(NS, w)
            local p = w.open()
            UI.click(p._tabOptions)
            local _, map = byKey(p)
            local delay = map.autoLeaveDelay
            for _ = 1, #NS.LEAVE_DELAYS do
                UI.click(delay)
                assert.are.equal(NS.autoLeaveDelay() .. " s", delay.Text:GetText())
            end
            if not NS.FOREVER then return end
            local seen = {}
            for i = 1, 4 do
                UI.click(map.skipNearYards)
                seen[i] = LayerWeaverDB.skipNearYards
                assert.are.equal(seen[i] .. " yd", map.skipNearYards.Text:GetText())
            end
            assert.are.same({ 200, 50, 100, 150 }, seen)
        end)
    end)

    it("switches a step off along with the option it belongs to", function()
        world(nil, function(NS, w)
            local p = w.open()
            UI.click(p._tabOptions)
            local _, map = byKey(p)
            assert.is_true(map.autoLeaveDelay:IsEnabled())
            UI.click(map.autoLeave)
            assert.is_false(map.autoLeaveDelay:IsEnabled())
            if NS.FOREVER then assert.is_false(map.skipNearYards:IsEnabled()) end
        end)
    end)

    it("has no mute row where the client cannot mute", function()
        world(nil, function(_, w)
            w.canMute = false
            local _, map = byKey(w.open())
            assert.is_nil(map.muteGroupSounds)
        end)
    end)

    it("stays off and says why while LayerAnarchy is loaded", function()
        world(nil, function(_, w)
            w.anarchy = false
            local p = w.open()
            UI.click(p._tabOptions)
            local _, map = byKey(p)
            UI.click(map.interopAnarchy)
            assert.is_false(map.interopAnarchy:GetChecked())
            local said = false
            for _, c in ipairs(w.calls) do
                if c[1] == "say" then said = true end
            end
            assert.is_true(said)
        end)
    end)
end)
