-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The notice helpers need only GetTime and the NS functions wired at load.
local NS = {
    Queue = {
        new = function()
            return {}
        end,
    },
    log = function() end,
    normalizeName = function(name)
        return name
    end,
    stripRealm = function(name)
        return name
    end,
    isSecret = function()
        return false
    end,
    hostSetOwnAskWaiting = function() end,
}

assert(loadfile("Locales/Locale.lua"))("Request", NS)
local chunk = assert(loadfile("Core/Request.lua"))
chunk("Request", NS)
assert(loadfile("Core/Who.lua"))("Request", NS)

-- GetTime is restored even when an assertion fails.
local function withClock(initial, fn)
    local originalGetTime = _G.GetTime
    local now = initial
    _G.GetTime = function()
        return now
    end
    local ok, err = pcall(fn, function(value)
        now = value
    end)
    _G.GetTime = originalGetTime
    assert(ok, err)
end

describe("request notices", function()
    it("keeps the full notice after the compact one expires", function()
        withClock(100, function(setNow)
            NS.requestSetNotice(nil)
            NS.requestShowSwapResult("Moved to Layer B")
            assert.are.equal("Moved to Layer B", NS.requestNotice())
            assert.are.equal("Swapped!", NS.requestShortNotice())

            setNow(108.1)
            assert.is_nil(NS.requestShortNotice())
            assert.are.equal("Moved to Layer B", NS.requestNotice())

            setNow(145.1)
            assert.is_nil(NS.requestNotice())
            assert.is_nil(NS.requestShortNotice())
        end)
    end)

    it("keeps the compact notice for the full time by default", function()
        withClock(100, function(setNow)
            NS.requestSetNotice(nil)
            NS.requestSetNotice("Joined", 20, "Joining...")
            setNow(119)
            assert.are.equal("Joining...", NS.requestShortNotice())
            setNow(120.1)
            assert.is_nil(NS.requestShortNotice())
            assert.is_nil(NS.requestNotice())
        end)
    end)

    it("replaces a compact notice with a newer notice", function()
        withClock(100, function(setNow)
            NS.requestSetNotice(nil)
            NS.requestShowSwapResult("Moved to Layer B")
            setNow(103)
            assert.are.equal("Swapped!", NS.requestShortNotice())

            NS.requestSetNotice("Joined", 20, "Joining...")
            assert.are.equal("Joining...", NS.requestShortNotice())
            assert.are.equal("Joined", NS.requestNotice())

            setNow(123.1)
            assert.is_nil(NS.requestShortNotice())
            assert.is_nil(NS.requestNotice())
        end)
    end)

    it("falls back to the full lifetime for an invalid compact time", function()
        withClock(100, function(setNow)
            NS.requestSetNotice(nil)
            NS.requestSetNotice("Joined", 20, "Joining...", "bad")
            setNow(119)
            assert.are.equal("Joining...", NS.requestShortNotice())
            setNow(120.1)
            assert.is_nil(NS.requestShortNotice())
            assert.is_nil(NS.requestNotice())
        end)
    end)
end)
