-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The window parts use Blizzard's templates and skip writes that change nothing.

local base = require("Tests.wow_mock")
local UI = require("Tests.fake_ui")

local function world(fn)
    UI.with(nil, function()
        local NS = setmetatable({}, { __index = base })
        assert(loadfile("UI/Theme.lua"))("Widgets", NS)
        assert(loadfile("UI/Widgets.lua"))("Widgets", NS)
        fn(NS, CreateFrame("Frame"))
    end)
end

describe("widgets", function()
    it("writes text and color only when they change", function()
        world(function(NS, parent)
            local fs = NS.newText(parent, "GameFontNormal", "LEFT")
            assert.are.equal("GameFontNormal", fs._font)
            NS.setText(fs, "Layer A")
            NS.setColor(fs, NS.themeColors.ok)
            local before = UI.writes
            NS.setText(fs, "Layer A")
            NS.setColor(fs, NS.themeColors.ok)
            assert.are.equal(before, UI.writes)
            NS.setText(fs, "Layer B")
            assert.are.equal("Layer B", fs:GetText())
        end)
    end)

    it("picks the swap icon by faction", function()
        world(function(NS)
            local old = UnitFactionGroup
            for side, name in pairs({ Horde = "iconhorde64", Alliance = "iconalliance64", Neutral = "iconalliance64" }) do
                _G.UnitFactionGroup = function()
                    return side
                end
                assert.are.equal(NS.MEDIA .. name, NS.swapIcon())
            end
            _G.UnitFactionGroup = old
        end)
    end)

    it("builds buttons and scroll areas from the game's templates", function()
        world(function(NS, parent)
            local b = NS.newButton(parent, "Kick", 60)
            assert.are.equal("UIPanelButtonTemplate", b._template)
            assert.are.equal(22, b:GetHeight())
            assert.are.equal("Kick", b.Text:GetText())
            local scroll, child = NS.newScroll(parent)
            assert.are.equal("ScrollFrame", scroll._kind)
            assert.are.equal("MinimalScrollBar", scroll.ScrollBar._template)
            assert.are.equal(scroll, child:GetParent())
        end)
    end)

    it("draws the zone cap once per change", function()
        world(function(NS, parent)
            local bar = NS.newCapBar(parent)
            bar:SetLeft(NS.CAP_TOTAL)
            local before = UI.writes
            bar:SetLeft(NS.CAP_TOTAL)
            assert.are.equal(before, UI.writes)
            bar:SetLeft(0)
            assert.is_true(UI.writes > before)
            assert.is_truthy(bar.Text)
        end)
    end)

    it("takes the first art the client has, or none", function()
        world(function(NS, parent)
            local tex = parent:CreateTexture()
            C_Texture.GetAtlasInfo = function(name)
                return name == "second" and {} or nil
            end
            assert.is_true(NS.setArt(tex, "first", "second"))
            assert.are.equal("second", tex._atlas)
            assert.is_false(NS.setArt(tex, "first"))
        end)
    end)

    it("shows a button's tooltip only while there is one", function()
        world(function(NS, parent)
            local shown, text = 0, "Help"
            NS.showTip = function(_, _, t)
                shown = shown + (t == "Help" and 1 or 0)
            end
            local b = NS.newButton(parent, "Kick", 60, function()
                return text
            end)
            b._scripts.OnEnter(b)
            assert.are.equal(1, shown)
            text = nil
            b._scripts.OnEnter(b)
            assert.are.equal(1, shown)
        end)
    end)

    it("a check box follows its setting, not its own click", function()
        world(function(NS, parent)
            local value, calls, refuse = false, {}, false
            local box = NS.newCheck(parent, "Show", function()
                return value
            end, function(v)
                calls[#calls + 1] = v
                if not refuse then value = v end
            end, "Tip")
            assert.are.equal("UICheckButtonTemplate", box._template)
            UI.click(box)
            assert.are.same({ true }, calls)
            assert.is_true(box:GetChecked())
            -- A setting that does not take leaves the box as it was.
            refuse = true
            UI.click(box)
            assert.is_true(box:GetChecked())
            local before = UI.writes
            box:Refresh()
            assert.are.equal(before, UI.writes)
            value = false
            box:Refresh()
            assert.is_false(box:GetChecked())
        end)
    end)
end)
