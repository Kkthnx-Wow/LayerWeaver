-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.

local NS = require("Tests.wow_mock")

describe("name helpers", function()
    it("strips a realm suffix", function()
        assert.are.equal("Bram", NS.stripRealm("Bram-Area 52"))
        assert.are.equal("First Surname", NS.stripRealm("First Surname"))
    end)

    it("normalizes a bare name for the current client", function()
        if NS.FOREVER then
            assert.are.equal("Bram", NS.normalizeName("Bram-Area 52"))
        else
            assert.are.equal("Bram-Area 52", NS.normalizeName("Bram"))
        end
    end)

    it("builds the player's full name from UnitName", function()
        if NS.FOREVER then
            assert.are.equal("Bram", NS.fullName("player"))
        else
            assert.are.equal("Bram-Area 52", NS.fullName("player"))
        end
    end)

    it("caches and invalidates the player name", function()
        NS.setPlayerName("Bram")
        local first = NS.playerFullName()
        assert.are.equal(NS.fullName("player"), first)
        NS.setPlayerName("Alt")
        assert.are.equal(first, NS.playerFullName())
        NS.invalidatePlayerName()
        assert.are_not.equal(first, NS.playerFullName())
        NS.setPlayerName("Bram")
        NS.invalidatePlayerName()
    end)
end)

describe("safe calls", function()
    it("returns a non-secret value", function()
        local secret = {}
        NS.setSecret(secret)
        assert.is_nil(NS.safeCall(function()
            return secret
        end))
        assert.are.equal(
            5,
            NS.safeCall(function()
                return 5, 6
            end)
        )
        assert.is_nil(NS.safeCall(nil))
        NS.setSecret(nil)
    end)

    it("keeps type checks at the boundary", function()
        assert.is_nil(NS.safeNum(function()
            return "7"
        end))
        assert.is_nil(NS.safeStr(function()
            return ""
        end))
        assert.are.equal(
            "ok",
            NS.safeStr(function()
                return "ok"
            end)
        )
    end)
end)

describe("zone helpers", function()
    it("climbs an instance map to its zone", function()
        assert.are.equal(42, NS.zoneOfMap(99))
        assert.are.equal(42, NS.zoneOfMap(42))
    end)

    it("finds the player's zone and its name", function()
        NS.invalidateZoneCache()
        assert.are.equal(42, NS.playerZoneId())
        assert.are.equal("The Barrens", NS.zoneName(42))
        assert.are.equal("The Barrens", NS.playerZoneName())
    end)

    it("reads map dimensions", function()
        local w, h = NS.mapSize(42)
        assert.are.equal(1000, w)
        assert.are.equal(800, h)
    end)
end)

describe("position helpers", function()
    it("measures distance only within one map", function()
        local a = { kind = "pos", ref = "42", x = 0, y = 0 }
        local b = { kind = "pos", ref = "42", x = 3, y = 4 }
        local c = { kind = "pos", ref = "99", x = 3, y = 4 }
        assert.are.equal(5, NS.posDist(a, b))
        assert.is_nil(NS.posDist(a, c))
        assert.is_nil(NS.posDist(a, nil))
    end)
end)

describe("NWB parsing", function()
    it("sorts layer numbers and expands ranges", function()
        local list, invert = NS.parseNwbNumbers("layers 1-3, 7")
        assert.are.same({ 1, 2, 3, 7 }, list)
        assert.is_false(invert)
    end)

    it("detects inverted phrasing", function()
        local list, invert = NS.parseNwbNumbers("anything but 5 and 9")
        assert.are.same({ 5, 9 }, list)
        assert.is_true(invert)
    end)

    it("returns an empty list for non-strings", function()
        local list, invert = NS.parseNwbNumbers(nil)
        assert.are.same({}, list)
        assert.is_false(invert)
    end)
end)

describe("log ring buffer", function()
    -- busted gives each spec its own environment, so saved data goes through _G.
    it("holds the newest entries within its cap when it trims", function()
        local saved = _G.LayerWeaverDB
        _G.LayerWeaverDB = { log = {} }
        local max, cap = NS.LOG_MAX, NS.LOG_CAP
        for i = 1, cap do
            NS.log("probe", i)
        end
        local before = #_G.LayerWeaverDB.log
        NS.log("probe", cap + 1)
        local log = _G.LayerWeaverDB.log
        _G.LayerWeaverDB = saved
        assert.are.equal(cap, before)
        assert.are.equal(max, #log)
        assert.are.equal(cap - max + 2, log[1].a)
        assert.are.equal(cap, log[max - 1].a)
        assert.are.equal(cap + 1, log[#log].a)
    end)

    it("cuts a long log from an older version to its newest entries", function()
        local saved = _G.LayerWeaverDB
        _G.LayerWeaverDB = { log = {} }
        for i = 1, 1400 do
            _G.LayerWeaverDB.log[i] = { kind = "old", a = i }
        end
        NS.log("probe", "new")
        local log = _G.LayerWeaverDB.log
        _G.LayerWeaverDB = saved
        assert.are.equal(400, #log)
        assert.are.equal(1400, log[399].a)
        assert.are.equal("new", log[400].a)
    end)

    it("replaces a corrupted saved log", function()
        local saved = _G.LayerWeaverDB
        _G.LayerWeaverDB = { log = "not a table" }
        local ok = pcall(NS.log, "probe", 7)
        local log = _G.LayerWeaverDB.log
        _G.LayerWeaverDB = saved
        assert.is_true(ok)
        assert.are.equal("table", type(log))
        assert.are.equal(1, #log)
        assert.are.equal("probe", log[1].kind)
        assert.are.equal(7, log[1].a)
    end)

    it("keeps secrets, tables and NaN out of the saved log", function()
        local saved = _G.LayerWeaverDB
        _G.LayerWeaverDB = { log = {} }
        local secret = "hidden"
        NS.setSecret(secret)
        NS.log("probe", secret, {}, 0 / 0, "kept")
        NS.setSecret(nil)
        local entry = _G.LayerWeaverDB.log[1]
        _G.LayerWeaverDB = saved
        assert.is_nil(entry.a)
        assert.is_nil(entry.b)
        assert.is_nil(entry.c)
        assert.are.equal("kept", entry.d)
    end)

    it("lists the newest valid entries", function()
        local saved = _G.LayerWeaverDB
        _G.LayerWeaverDB = { log = {} }
        NS.log("probe", 1)
        NS.log("probe", 2)
        _G.LayerWeaverDB.log[3] = "junk"
        local recent, stored = NS.logRecent(5)
        _G.LayerWeaverDB = saved
        assert.are.equal(3, stored)
        assert.are.equal(2, #recent)
        assert.are.equal(2, recent[1].a)
        assert.are.equal(1, recent[2].a)
    end)

    it("cushions trims with slack above the keep line", function()
        assert.is_true(NS.LOG_CAP > NS.LOG_MAX)
    end)
end)

describe("queue", function()
    it("pops from the front and reports its size", function()
        local q = NS.Queue.new()
        assert.is_true(q:isEmpty())
        q:push(1)
        q:push(2)
        assert.are.equal(2, q:size())
        assert.are.equal(1, q:peek())
        assert.are.equal(1, q:pop())
        assert.are.equal(2, q:pop())
        assert.is_nil(q:pop())
        assert.is_true(q:isEmpty())
        assert.are.equal(0, q:size())
    end)
end)

describe("loot helpers", function()
    it("maps names to methods and back", function()
        assert.are.equal(3, NS.getLootMethod())
        assert.are.equal("Group Loot", NS.lootMethodName(3))
        assert.are.equal("unknown", NS.lootMethodName(nil))
    end)
end)

describe("tooltip wrap", function()
    local function fakeTooltip(textWidth)
        local widths, wrapped, wordWraps = {}, {}, {}
        _G.GameTooltip = {
            SetOwner = function() end,
            SetText = function(_, _, ...)
                -- Like a client that only honors SetWordWrap.
                wrapped[#wrapped + 1] = select("#", ...) > 0
            end,
            AddLine = function() end,
            Show = function() end,
        }
        _G.GameTooltipTextLeft1 = {
            SetWordWrap = function()
                wordWraps[#wordWraps + 1] = true
            end,
            GetStringWidth = function()
                return textWidth
            end,
            SetWidth = function(_, w)
                widths[#widths + 1] = w
            end,
        }
        return widths, wrapped, wordWraps
    end

    it("wraps a line wider than the cap even when the flag is ignored", function()
        local widths, wrapped, wordWraps = fakeTooltip(900)
        NS.showTip({}, "ANCHOR_TOP", "long")
        _G.GameTooltip, _G.GameTooltipTextLeft1 = nil, nil
        assert.are.equal(0, widths[1])
        assert.are.equal(260, widths[2])
        assert.are.equal(true, wrapped[1]) -- the client was asked to wrap the line
        assert.are.equal(1, #wordWraps) -- and it was told to wrap it
    end)

    it("falls back when the client rejects the wrap form", function()
        local widths, wordWraps = {}, {}
        local plain = 0
        _G.GameTooltip = {
            SetOwner = function() end,
            SetText = function(_, _, ...)
                if select("#", ...) > 0 then error("no wrap form") end
                plain = plain + 1
            end,
            AddLine = function() end,
            Show = function() end,
        }
        _G.GameTooltipTextLeft1 = {
            SetWordWrap = function()
                wordWraps[#wordWraps + 1] = true
            end,
            GetStringWidth = function()
                return 90
            end,
            SetWidth = function(_, w)
                widths[#widths + 1] = w
            end,
        }
        NS.showTip({}, "ANCHOR_TOP", "short")
        _G.GameTooltip, _G.GameTooltipTextLeft1 = nil, nil
        assert.are.equal(1, plain)
        assert.are.equal(0, widths[1])
        assert.are.equal(1, #wordWraps)
    end)

    it("resets a short line to auto width", function()
        local widths = fakeTooltip(90)
        NS.showTip({}, "ANCHOR_TOP", "short")
        _G.GameTooltip, _G.GameTooltipTextLeft1 = nil, nil
        assert.are.equal(1, #widths)
        assert.are.equal(0, widths[1])
    end)
end)

describe("NWB layer", function()
    -- NWB's global is untrusted, and busted needs it written through _G.
    it("reads a valid number on Classic", function()
        _G.NWB_CurrentLayer = 3
        local n = NS.nwbLayer()
        _G.NWB_CurrentLayer = nil
        if NS.FOREVER then
            assert.is_nil(n)
        else
            assert.are.equal(3, n)
        end
    end)

    it("ignores an invalid or secret value", function()
        _G.NWB_CurrentLayer = "junk"
        assert.is_nil(NS.nwbLayer())
        _G.NWB_CurrentLayer = 0
        assert.is_nil(NS.nwbLayer())
        _G.NWB_CurrentLayer = math.huge
        assert.is_nil(NS.nwbLayer())
        local secret = {}
        NS.setSecret(secret)
        _G.NWB_CurrentLayer = secret
        assert.is_nil(NS.nwbLayer())
        _G.NWB_CurrentLayer = nil
        NS.setSecret(nil)
    end)
end)

describe("AutoLayer zone code", function()
    it("encodes four letters, base 26 with A as 0", function()
        assert.are.equal("AAAB", NS.autoLayerCode(1))
        assert.are.equal("AABQ", NS.autoLayerCode(42))
        assert.are.equal("ZZZZ", NS.autoLayerCode(26 * 26 * 26 * 26 - 1))
        assert.is_nil(NS.autoLayerCode(26 * 26 * 26 * 26))
        assert.is_nil(NS.autoLayerCode(0))
        assert.is_nil(NS.autoLayerCode("42"))
    end)
end)

describe("countdown text", function()
    it("rounds up and pads the seconds", function()
        assert.are.equal("2:00", NS.formatClock(119.5))
        assert.are.equal("1:01", NS.formatClock(61))
        assert.are.equal("0:01", NS.formatClock(0.2))
    end)

    it("never shows a negative or unreadable time", function()
        assert.are.equal("0:00", NS.formatClock(-3))
        assert.are.equal("0:00", NS.formatClock(nil))
        assert.are.equal("0:00", NS.formatClock(0 / 0))
        assert.are.equal("0:00", NS.formatClock(math.huge))
    end)
end)

describe("saved window anchor", function()
    it("returns a valid anchor and its offsets", function()
        local point, x, y = NS.savedAnchor({ point = "TOPLEFT", x = 12, y = -40 })
        assert.are.equal("TOPLEFT", point)
        assert.are.equal(12, x)
        assert.are.equal(-40, y)
    end)

    it("rejects an unknown anchor, a NaN or a far offset", function()
        assert.is_nil(NS.savedAnchor({ point = "MIDDLE", x = 0, y = 0 }))
        assert.is_nil(NS.savedAnchor({ point = "TOP", x = 0 / 0, y = 0 }))
        assert.is_nil(NS.savedAnchor({ point = "TOP", x = 1e9, y = 0 }))
        assert.is_nil(NS.savedAnchor({ point = "TOP", x = "1", y = 0 }))
        assert.is_nil(NS.savedAnchor("TOP"))
    end)
end)
