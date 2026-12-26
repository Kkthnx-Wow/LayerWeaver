-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The zone cap counts moves for an hour and survives bad saved data.

local base = require("Tests.wow_mock")

local function world(fn)
    local saved = _G.time
    local w = { now = 10000, zone = "Durotar" }
    _G.time = function()
        return w.now
    end
    local NS = setmetatable({
        log = function() end,
        playerZoneName = function()
            return w.zone
        end,
    }, { __index = base })
    assert(loadfile("Core/Cap.lua"))("Cap", NS)
    local ok, err = pcall(fn, NS, w)
    _G.time = saved
    assert(ok, err)
end

describe("zone cap", function()
    it("counts moves per zone and frees one after an hour", function()
        world(function(NS, w)
            for _ = 1, base.CAP_TOTAL do
                assert.is_false(NS.capAtLimit())
                NS.capRecord()
                w.now = w.now + 10
            end
            assert.is_true(NS.capAtLimit())
            local left, resetIn = NS.capStatus()
            assert.are.equal(0, left)
            assert.are.equal(3600 - base.CAP_TOTAL * 10, resetIn)
            w.zone = "The Barrens"
            assert.are.equal(base.CAP_TOTAL, (NS.capStatus()))
            w.zone = "Durotar"
            w.now = 10000 + 3600
            assert.are.equal(1, (NS.capStatus()))
        end)
    end)

    it("counts a move in the zone and at the time it is given", function()
        world(function(NS, w)
            NS.capRecord("The Barrens", w.now - 60)
            assert.are.equal(base.CAP_TOTAL, (NS.capStatus()))
            w.zone = "The Barrens"
            assert.are.equal(base.CAP_TOTAL - 1, (NS.capStatus()))
            w.now = w.now + 3540
            assert.are.equal(base.CAP_TOTAL, (NS.capStatus()))
        end)
    end)

    it("keeps only valid stamps from saved data", function()
        world(function(NS, w)
            NS.capLoad({ cap = { Durotar = { w.now - 5, "x", w.now + 50, w.now - 4000 }, [3] = { w.now }, Ashenvale = "bad" } })
            assert.are.equal(base.CAP_TOTAL - 1, (NS.capStatus()))
            local db = {}
            NS.capSave(db)
            assert.are.same({ Durotar = { w.now - 5 } }, db.cap)
            NS.capLoad({ cap = "bad" })
            assert.are.equal(base.CAP_TOTAL - 1, (NS.capStatus()))
        end)
    end)
end)
