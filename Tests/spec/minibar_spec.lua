-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.

local NS = require("Tests.wow_mock")

-- Applying a look is data plus a few frame methods, so a fake button drives it.
-- Theme supplies the palette the button state reads.
assert(loadfile("UI/Theme.lua"))("MiniBar", NS)
local chunk = assert(loadfile("UI/MiniBar.lua"))
chunk("MiniBar", NS)

local function fakeButton()
    local calls = { pulse = "unset", aura = nil, texture = nil, tint = nil }
    return {
        _icon = {
            SetTexture = function(_, path)
                calls.texture = path
            end,
            SetVertexColor = function(_, r, g, b, a)
                calls.tint = { r, g, b, a }
            end,
            SetScale = function() end,
            SetAlpha = function() end,
            SetRotation = function(_, rotation)
                calls.rotation = rotation
            end,
            Show = function() end,
        },
        _aura = {
            SetScale = function() end,
            SetAlpha = function() end,
            Show = function()
                calls.aura = true
            end,
            Hide = function()
                calls.aura = false
            end,
        },
        SetScript = function(_, script, fn)
            if script == "OnUpdate" then calls.pulse = fn end
        end,
        _backing = {
            SetBackdropColor = function(_, r, g, b, a)
                calls.bg = { r, g, b, a }
            end,
            SetBackdropBorderColor = function(_, r, g, b, a)
                calls.edge = { r, g, b, a }
            end,
        },
        _calls = calls,
    }
end

describe("mini bar states", function()
    it("shows the leave door with no aura or pulse", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "leave")
        local c = btn._calls
        assert.are.equal(NS.MEDIA .. "iconleave64", c.texture)
        assert.are.equal(nil, c.pulse)
        assert.are.equal(false, c.aura)
        assert.are.same({ 1, 1, 1, 0.95 }, c.tint)
        assert.are.same({ 0.07, 0.14, 0.10, 0.92 }, c.bg)
    end)

    it("asking installs the aura and the pulse", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "asking")
        local c = btn._calls
        assert.are.equal(NS.MEDIA .. "iconswap64", c.texture)
        assert.are.equal("function", type(c.pulse))
        assert.are.equal(true, c.aura)
    end)

    it("swap restores the swap glyph and clears the pulse", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "asking")
        NS.miniBarApplyState(btn, "swap")
        local c = btn._calls
        assert.are.equal(NS.MEDIA .. "iconswap64", c.texture)
        assert.are.equal(nil, c.pulse)
        assert.are.equal(false, c.aura)
    end)

    it("leave restores the swap glyph after the group", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "leave")
        NS.miniBarApplyState(btn, "swap")
        assert.are.equal(NS.MEDIA .. "iconswap64", btn._calls.texture)
        assert.are.equal(nil, btn._calls.pulse)
    end)

    it("the asking pulse wobbles the icon", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "asking")
        local pulse = btn._calls.pulse
        assert.are.equal("function", type(pulse))
        pulse(btn, 0.2)
        assert.are.equal("number", type(btn._calls.edge[4]))
        assert.are.equal("number", type(btn._calls.rotation))
        assert.are_not.equal(0, btn._calls.rotation)
    end)

    it("maps a group to leave", function()
        local look, role = NS.miniBarStateFor(true, false, 5)
        assert.are.equal("leave", look)
        assert.are.equal("leave", role)
    end)

    it("keeps the group ahead of an active ask", function()
        local look, role = NS.miniBarStateFor(true, true, 5)
        assert.are.equal("leave", look)
        assert.are.equal("leave", role)
    end)

    it("clears the request wobble with the leave state", function()
        local btn = fakeButton()
        NS.miniBarApplyState(btn, "asking")
        local pulse = btn._calls.pulse
        pulse(btn, 0.2)
        assert.are_not.equal(0, btn._calls.rotation)
        NS.miniBarApplyState(btn, "leave")
        assert.are.equal(0, btn._calls.rotation)
    end)

    it("maps an active ask to asking", function()
        local look, role = NS.miniBarStateFor(false, true, 0)
        assert.are.equal("asking", look)
        assert.are.equal("stop", role)
    end)

    it("maps an empty cap to dry", function()
        local look, role = NS.miniBarStateFor(false, false, 0)
        assert.are.equal("dry", look)
        assert.are.equal("swap", role)
    end)
end)

describe("mini bar quick menu width", function()
    it("keeps the floor for a missing or tiny label", function()
        assert.are.equal(164, NS.menuWidthFor(nil))
        assert.are.equal(164, NS.menuWidthFor(0))
        assert.are.equal(164, NS.menuWidthFor(120))
    end)

    it("grows past the floor for a long label", function()
        assert.are.equal(164, NS.menuWidthFor(140))
        assert.are.equal(204, NS.menuWidthFor(180))
        assert.are.equal(224, NS.menuWidthFor(200))
        assert.are.equal(225, NS.menuWidthFor(200.4))
    end)

    it("does not grow for a negative width", function()
        assert.are.equal(164, NS.menuWidthFor(-50))
    end)

    it("keeps a wide menu when the first open cannot measure", function()
        assert.are.equal(260, NS.menuWidthFor(nil, true))
        assert.are.equal(260, NS.menuWidthFor(180, true))
        assert.are.equal(260, NS.menuWidthFor(0, true))
    end)
end)

describe("mini bar quick menu label width", function()
    it("uses the unbounded width when the label is clipped", function()
        local label = {
            GetStringWidth = function()
                return 144
            end,
            GetUnboundedStringWidth = function()
                return 180
            end,
        }
        assert.are.equal(180, NS.menuLabelWidth(label))
    end)

    it("falls back to the bounded width", function()
        local label = {
            GetStringWidth = function()
                return 150
            end,
        }
        assert.are.equal(150, NS.menuLabelWidth(label))
    end)

    it("reports zero for an unreadable label", function()
        assert.are.equal(0, NS.menuLabelWidth(nil))
        assert.are.equal(
            0,
            NS.menuLabelWidth({
                GetStringWidth = function()
                    return 0
                end,
            })
        )
    end)
end)
