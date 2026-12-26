-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Which chat lines count as an ask for a layer invite.

local base = require("Tests.wow_mock")
local NS = setmetatable({
    anarchyZoneCode = function(code)
        return code == "aabc" and 28 or nil
    end,
}, { __index = base })
assert(loadfile("Core/AskMatch.lua"))("AskMatch", NS)

local function reads(msg, where, want)
    assert.are.equal(want, (NS.isRequest(msg, where)), where .. ": " .. msg)
end

describe("ask matching", function()
    it("takes a plain ask in every channel", function()
        reads("inv layer", "general", true)
        reads("INV LAYER pls", "guild", true)
        reads("layer?", "layer", true)
        reads("inv", "whisper", true)
    end)

    it("wants a request word in general and guild chat", function()
        reads("this layer is empty", "general", false)
        reads("inv", "guild", false)
        reads("inv me to a layer please so that i can finish this one last quest here", "general", false)
    end)

    it("ignores trades, recruiting and questions", function()
        reads("wts enchant inv layer", "general", false)
        reads("which layer are you on, inv?", "layer", false)
        reads("hello there", "whisper", false)
    end)

    it("reads the zone from a header and strips it", function()
        local body, scope = NS.stripHeader("<AZ> <ALZaabc> inv layer")
        assert.are.equal("inv layer", body)
        assert.are.equal("28", scope)
        body, scope = NS.stripHeader("<AL2V1_9_7Z42>inv")
        assert.are.equal("inv", body)
        assert.are.equal("42", scope)
        body, scope = NS.stripHeader("inv layer")
        assert.are.equal("inv layer", body)
        assert.is_nil(scope)
    end)

    it("tells an addon ask from a note", function()
        assert.is_true(NS.isDirectAddonAsk("inv layer <LayerWeaver 42>"))
        assert.is_false(NS.isDirectAddonAsk("lw:seen inv layer"))
        assert.is_false(NS.isDirectAddonAsk("hello"))
    end)
end)
