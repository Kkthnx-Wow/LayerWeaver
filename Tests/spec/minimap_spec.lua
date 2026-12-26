-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The minimap option follows whether a button can exist at all.

local NS = require("Tests.wow_mock")
assert(loadfile("UI/Theme.lua"))("LayerWeaver", NS)
assert(loadfile("UI/Minimap.lua"))("LayerWeaver", NS)

describe("minimap option", function()
    it("is off and unchanged without the icon libraries", function()
        local savedStub, savedDB = _G.LibStub, _G.LayerWeaverDB
        _G.LibStub = nil
        _G.LayerWeaverDB = { minimap = { hide = false } }
        local shown = NS.minimapShown()
        NS.minimapToggle()
        local hide = _G.LayerWeaverDB.minimap.hide
        _G.LibStub, _G.LayerWeaverDB = savedStub, savedDB
        assert.is_false(shown)
        assert.is_false(hide)
    end)
    it("follows the saved setting when the libraries load", function()
        local savedStub, savedDB = _G.LibStub, _G.LayerWeaverDB
        local calls = {}
        local icons = {
            Hide = function()
                calls[#calls + 1] = "hide"
            end,
            Show = function()
                calls[#calls + 1] = "show"
            end,
        }
        _G.LibStub = function(name)
            if name == "LibDBIcon-1.0" then return icons end
            return {}
        end
        _G.LayerWeaverDB = {}
        local before = NS.minimapShown()
        NS.minimapToggle()
        local after = NS.minimapShown()
        _G.LibStub, _G.LayerWeaverDB = savedStub, savedDB
        assert.is_true(before)
        assert.is_false(after)
        assert.are.equal("hide", calls[1])
    end)
end)
