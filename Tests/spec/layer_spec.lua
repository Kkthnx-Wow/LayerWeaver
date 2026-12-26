-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Saved layers are untrusted, and two entries once came back with one letter.

local NS = require("Tests.wow_mock")
assert(loadfile("Core/Cap.lua"))("LayerWeaver", NS)
assert(loadfile("Core/Layer.lua"))("LayerWeaver", NS)

describe("layer save repair", function()
    it("gives every loaded layer its own number and letter", function()
        local savedTime = _G.time
        _G.time = function()
            return 5000
        end
        _G.LayerWeaverDB = {
            layers = {
                ["1-10"] = { n = 1, letter = "A", last = 4900 },
                ["2-20"] = { n = 1, letter = "A", last = 4900 },
                ["3-30"] = { n = "bad", letter = "A", last = 4900 },
                ["4-40"] = { n = 2, letter = "B", last = 1 }, -- older than an hour
            },
        }
        local ok, err = pcall(NS.layerLoadDB)
        _G.time = savedTime
        _G.LayerWeaverDB = nil
        assert(ok, err)

        local letters, numbers, count = {}, {}, 0
        for _, l in ipairs(NS.layerList()) do
            count = count + 1
            assert.is_nil(letters[l.letter], "letter " .. tostring(l.letter) .. " is taken twice")
            assert.is_nil(numbers[l.n], "number " .. tostring(l.n) .. " is taken twice")
            letters[l.letter], numbers[l.n] = true, true
        end
        assert.are.equal(3, count)
        assert.is_true(letters.A and letters.B and letters.C)
    end)
end)

describe("layer tooltip text", function()
    local CREATURE = "Creature-0-4000-0-777-1234-0000ABCDEF"
    it("gives nothing for a player or an unreadable GUID", function()
        assert.is_nil(NS.layerTooltipText("Player-1-0ABC"))
        assert.is_nil(NS.layerTooltipText(42))
        NS.setSecret(CREATURE)
        assert.is_nil(NS.layerTooltipText(CREATURE))
        NS.setSecret(nil)
    end)
    it("names the layer a creature stands on", function()
        local savedTime = _G.time
        _G.time = function()
            return 5000
        end
        assert.are.equal("Unknown layer", (NS.layerTooltipText(CREATURE)))
        -- Two creatures on one layer agree, so the read lands.
        NS.layerObserve(nil, CREATURE)
        NS.layerObserve(nil, "Creature-0-4000-0-777-99-0000ABCDE0")
        local text, ours = NS.layerTooltipText(CREATURE)
        _G.time = savedTime
        assert.is_true(ours)
        assert.is_truthy(string.find(text, "(yours)", 1, true))
        local other, otherOurs = NS.layerTooltipText("Creature-0-5000-0-888-1-0000ABCDE1")
        assert.are.equal("Another layer", other)
        assert.is_false(otherOurs)
    end)
end)

describe("the new mark", function()
    it("fades from the layer a minute after the swap", function()
        local saved = { GetBuildInfo, GetTime, time }
        local now = 1000
        _G.GetBuildInfo = function()
            return "1.60.1", "71619", "", 16001
        end
        _G.GetTime = function()
            return now
        end
        _G.time = function()
            return 5000
        end
        local ok, err = pcall(function()
            local own = setmetatable({ FOREVER = true, capRecord = function() end, lifetimeAdd = function() end }, { __index = NS })
            assert(loadfile("Core/Layer.lua"))("LayerWeaver", own)
            own.layerObserve(nil, "Creature-0-4000-0-777-1234-0000ABCDEF")
            own.layerObserve(nil, "Creature-0-4000-0-777-99-0000ABCDE0")
            own.layerOnSwapWorked(own.layerCurrent(), nil, now)
            assert.is_true(select(2, own.layerTitle(own.layerCurrent())))
            now = now + 59
            assert.is_true(select(2, own.layerTitle(own.layerCurrent())))
            now = now + 1
            local text, isNew = own.layerTitle(own.layerCurrent())
            assert.is_false(isNew)
            assert.is_nil(string.find(text, "new", 1, true))
        end)
        _G.GetBuildInfo, _G.GetTime, _G.time = saved[1], saved[2], saved[3]
        assert(ok, err)
    end)
end)

describe("zone cap", function()
    it("times the reset from the cap's own oldest move when extra stamps are stored", function()
        local savedTime = _G.time
        _G.time = function()
            return 5000
        end
        -- Twelve moves inside the hour, two more than the cap of ten.
        local stamps = {}
        for i = 1, 12 do
            stamps[i] = 2000 + i * 100
        end
        _G.LayerWeaverDB = { cap = { [NS.playerZoneName()] = stamps } }
        local ok, err = pcall(NS.layerLoadDB)
        local remaining, resetIn = NS.capStatus()
        _G.time = savedTime
        _G.LayerWeaverDB = nil
        assert(ok, err)
        assert.are.equal(0, remaining)
        -- The third stamp (2300) is the oldest of the newest ten: 3600 - (5000 - 2300).
        assert.are.equal(900, resetIn)
    end)
end)

describe("own layer kept across a reload", function()
    -- A second copy of the module stands in for the game after /reload.
    local function afterReload(who, fn)
        local savedTime = _G.time
        _G.time = function()
            return 5000
        end
        _G.LayerWeaverDB = { ownLayer = { id = "777-4000", zone = NS.playerZoneName(), who = who, at = 4990 } }
        local fresh = setmetatable({}, { __index = NS })
        local ok, err = pcall(function()
            assert(loadfile("Core/Cap.lua"))("LayerWeaver", fresh)
            assert(loadfile("Core/Layer.lua"))("LayerWeaver", fresh)
            fresh.layerLoadDB()
            fn(fresh)
        end)
        _G.time = savedTime
        _G.LayerWeaverDB = nil
        assert(ok, err)
    end

    it("comes back for the same character", function()
        afterReload(NS.fullName("player"), function(fresh)
            fresh.layerMarkReload()
            fresh.layerRestoreOwn()
            assert.is_truthy(fresh.layerCurrent())
            assert.is_true(fresh.layerSame("777-4000", fresh.layerCurrent()))
        end)
    end)

    it("is not used without a reload or for another character", function()
        afterReload(NS.fullName("player"), function(fresh)
            fresh.layerRestoreOwn()
            assert.is_nil(fresh.layerCurrent())
        end)
        afterReload("Someone Else", function(fresh)
            fresh.layerMarkReload()
            fresh.layerRestoreOwn()
            assert.is_nil(fresh.layerCurrent())
        end)
    end)
end)
