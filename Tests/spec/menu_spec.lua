-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The quick menu's entries, and that its check boxes read live state.

local base = require("Tests.wow_mock")
local UI = require("Tests.fake_ui")

local function world(fn)
    local w = { host = true, auto = true, mini = true, icon = true, said = 0, calls = {} }
    local menu
    local util = {
        CreateContextMenu = function(owner, build)
            menu = { owner = owner, items = {}, by = {} }
            local function add(kind)
                return function(_, text, a, b)
                    local item = { kind = kind, text = text, get = b and a, run = b or a }
                    menu.items[#menu.items + 1] = item
                    if text then menu.by[text] = item end
                end
            end
            build(owner, { CreateTitle = add("title"), CreateButton = add("button"), CreateCheckbox = add("check"), CreateDivider = add("divider") })
        end,
    }
    UI.with({ MenuUtil = util }, function()
        local function call(name)
            return function()
                w.calls[#w.calls + 1] = name
            end
        end
        local NS = setmetatable({
            requestAutoAccept = function()
                return w.auto
            end,
            requestSetAutoAccept = function(on)
                w.auto = on
            end,
            hostIsHosting = function()
                return w.host
            end,
            hostSetHosting = function(on)
                w.host = on
            end,
            miniBarShown = function()
                return w.mini
            end,
            miniBarToggle = function()
                w.mini = not w.mini
            end,
            minimapShown = function()
                return w.icon
            end,
            minimapToggle = function()
                if w.noLibs then return false end
                w.icon = not w.icon
                return true
            end,
            requestRole = function()
                return "swap"
            end,
            requestRoleText = function()
                return "Swap Layer"
            end,
            panelToggle = call("panel"),
            requestAction = call("action"),
            requestSwapGuild = call("guild"),
            onRefresh = call("refresh"),
            say = function()
                w.said = w.said + 1
            end,
        }, { __index = base })
        assert(loadfile("UI/Menu.lua"))("Menu", NS)
        fn(NS, w, function()
            NS.showQuickMenu("owner")
            return menu
        end)
    end)
end

describe("quick menu", function()
    it("offers three actions and five switches", function()
        world(function(_, w, open)
            local m = open()
            assert.are.equal("owner", m.owner)
            local kinds = {}
            for _, item in ipairs(m.items) do
                kinds[item.kind] = (kinds[item.kind] or 0) + 1
            end
            assert.are.equal(3, kinds.button)
            assert.are.equal(5, kinds.check)
            m.by["Open Panel"].run()
            m.by["Swap Layer"].run()
            m.by["Ask Guild"].run()
            assert.are.same({ "panel", "action", "refresh", "guild", "refresh" }, w.calls)
            LayerWeaverPanel = CreateFrame("Frame")
            assert.is_truthy(open().by["Close Panel"])
        end)
    end)

    it("reads each switch live and flips it", function()
        world(function(_, w, open)
            local m = open()
            for text, key in pairs({ ["Auto Accept"] = "auto", Host = "host", ["Mini Bar"] = "mini", ["Minimap Button"] = "icon" }) do
                local item = m.by[text]
                assert.is_true(item.get())
                item.run()
                assert.is_false(w[key])
                assert.is_false(item.get())
                w[key] = true
                assert.is_true(item.get())
            end
            local quiet = m.by["Hide Swap Spam"]
            assert.is_true(quiet.get())
            quiet.run()
            assert.is_false(LayerWeaverDB.quietChat)
            assert.is_false(quiet.get())
            quiet.run()
            assert.is_true(LayerWeaverDB.quietChat)
        end)
    end)

    it("tells how to get the minimap button back, only when it went away", function()
        world(function(_, w, open)
            local item = open().by["Minimap Button"]
            item.run()
            assert.are.equal(1, w.said)
            item.run()
            w.noLibs = true
            item.run()
            assert.are.equal(1, w.said)
        end)
    end)
end)
