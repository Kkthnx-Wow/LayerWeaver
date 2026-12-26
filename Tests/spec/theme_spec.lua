-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The shared state colors and their chat markup.

local base = require("Tests.wow_mock")

local function theme()
    local NS = setmetatable({}, { __index = base })
    assert(loadfile("UI/Theme.lua"))("LayerWeaver", NS)
    return NS
end

describe("theme", function()
    -- Views set red, green and blue only, so no color may lean on its alpha.
    it("keeps dim text apart from normal text without alpha", function()
        local COL = theme().themeColors
        assert.is_true(COL.text.r - COL.dim.r > 0.2)
        for name, c in pairs(COL) do
            assert.is_nil(c.a, name)
        end
    end)

    it("wraps text in a color's chat markup", function()
        local NS = theme()
        assert.are.equal("|cff61d680Hi|r", NS.themePaint("Hi", NS.themeColors.ok))
        assert.are.equal("|cff909090OFF|r", NS.themeOnOff(false))
        assert.are.equal("|cff61d680ON|r", NS.themeOnOff(true))
    end)

    it("turns the zone cap amber at three left and red at none", function()
        local NS = theme()
        local COL = NS.themeColors
        assert.are.equal(COL.ok, NS.themeCapColor(4))
        assert.are.equal(COL.text, NS.themeCapColor(4, COL.text))
        assert.are.equal(COL.warn, NS.themeCapColor(3, COL.text))
        assert.are.equal(COL.warn, NS.themeCapColor(1))
        assert.are.equal(COL.danger, NS.themeCapColor(0, COL.text))
    end)
end)
