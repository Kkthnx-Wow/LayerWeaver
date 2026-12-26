-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- An asker joins a host, moves, and leaves the group on their own.

local base = require("Tests.wow_mock")

local function world(db, fn)
    local names = { "GetTime", "time", "IsInGroup", "IsInGuild", "LayerWeaverDB" }
    local saved = {}
    for _, n in ipairs(names) do
        saved[n] = _G[n]
    end
    local w = { now = 1000, grouped = false, left = 0, layer = "1-10", timers = {}, swaps = 0, unread = {} }
    _G.GetTime = function()
        return w.now
    end
    _G.time = _G.GetTime
    _G.IsInGroup = function()
        return w.grouped
    end
    _G.IsInGuild = function()
        return true
    end
    _G.LayerWeaverDB = db

    local NS = setmetatable({
        FOREVER = true,
        after = function(secs, cb)
            w.timers[#w.timers + 1] = { at = w.now + secs, cb = cb }
        end,
        leaveParty = function()
            w.left = w.left + 1
        end,
        layerIsPrivate = function()
            return true
        end,
        layerCurrent = function()
            return w.layer
        end,
        layerSame = function(a, b)
            return a == b
        end,
        layerLabel = function(id)
            return id
        end,
        layerList = function()
            return {}
        end,
        layerScanVisible = function() end,
        layerOnJoinedGroup = function() end,
        layerOnSwapWorked = function()
            w.swaps = w.swaps + 1
        end,
        layerOnSwapUnread = function(from, zone, at)
            w.unread[#w.unread + 1] = { from = from, zone = zone, at = at }
        end,
        playerZoneName = function()
            return w.zone or "The Barrens"
        end,
        capAtLimit = function()
            return false
        end,
        inInstance = function()
            return false
        end,
        playerPos = function()
            return nil
        end,
        hostSetOwnAskWaiting = function() end,
        hostOnAfterSwap = function() end,
        sendRestricted = function()
            return false
        end,
        sendRepeatLeft = function()
            return nil
        end,
        sendAskNotes = function() end,
        sendAskChat = function()
            return true
        end,
        sendRecordAsk = function() end,
        sendRecordInvite = function() end,
        sendForgetAsk = function() end,
        buildAskText = function()
            return "inv layer"
        end,
        parseRouteTag = function()
            return { zone = "42" }
        end,
    }, { __index = base })
    assert(loadfile("Core/Request.lua"))("AutoLeave", NS)
    assert(loadfile("Core/Who.lua"))("AutoLeave", NS)

    function w.advance(secs)
        local target = w.now + secs
        while true do
            local best
            for i, t in ipairs(w.timers) do
                if t.at <= target and (not best or t.at < w.timers[best].at) then best = i end
            end
            if not best then break end
            local t = table.remove(w.timers, best)
            w.now = math.max(w.now, t.at)
            t.cb()
        end
        w.now = target
    end
    function w.join()
        assert.are.equal("sent", NS.requestSwapGuild(nil))
        NS.requestOnEcho("guild", "inv layer")
        w.grouped = true
        NS.requestOnGroupJoin("Hosty")
    end
    -- The server moved us, but no creature nearby shows the new layer.
    function w.moveUnread()
        w.layer = nil
        NS.requestOnShardTransfer()
        w.grouped = false
        NS.requestOnGroupLeft()
    end
    function w.move()
        w.layer = "2-20"
        NS.requestOnShardTransfer()
        NS.requestOnLayerChanged("2-20")
    end

    local ok, err = pcall(fn, NS, w)
    for _, n in ipairs(names) do
        _G[n] = saved[n]
    end
    assert(ok, err)
end

describe("auto-leave", function()
    it("leaves the host group once the chosen delay after joining is over", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.advance(1)
            w.move()
            assert.are.equal(1, w.swaps)
            assert.are.equal("leave", NS.requestRole())
            assert.is_truthy(NS.requestLeaveCountdown())
            w.advance(8.5)
            assert.are.equal(0, w.left)
            w.advance(1)
            assert.are.equal(1, w.left)
        end)
    end)

    it("stays in the group when the setting is off", function()
        world({ autoLeave = false }, function(NS, w)
            w.join()
            w.move()
            w.advance(60)
            assert.are.equal(0, w.left)
            assert.is_nil(NS.requestLeaveCountdown())
        end)
    end)

    it("does not leave a group joined after the host group ended", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.move()
            w.grouped = false
            NS.requestOnGroupLeft()
            w.grouped = true -- the player's own group
            w.advance(60)
            assert.are.equal(0, w.left)
        end)
    end)

    it("counts a move the server reported when no layer is read in time", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.moveUnread()
            assert.are.equal("swap", NS.requestRole())
            w.zone = "Durotar"
            w.advance(59)
            NS.requestTick()
            assert.are.equal(0, #w.unread)
            w.advance(2)
            NS.requestTick()
            NS.requestTick()
            assert.are.equal(1, #w.unread)
            assert.are.equal("1-10", w.unread[1].from)
            assert.are.equal("The Barrens", w.unread[1].zone)
            assert.is_true(NS.requestHostAvoided("Hosty"))
        end)
    end)

    it("counts a late reading once", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.moveUnread()
            w.advance(30)
            w.layer = "2-20"
            NS.requestOnLayerChanged("2-20")
            w.advance(60)
            NS.requestTick()
            assert.are.equal(1, w.swaps)
            assert.are.equal(0, #w.unread)
        end)
    end)

    it("counts the last move before a new ask starts", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.moveUnread()
            NS.requestSwapGuild(nil)
            assert.are.equal(1, #w.unread)
            assert.are.equal("stop", NS.requestRole())
        end)
    end)

    it("does not count a host who never moved us", function()
        world({ autoLeaveDelay = 10 }, function(NS, w)
            w.join()
            w.layer = nil
            w.grouped = false
            NS.requestOnGroupLeft()
            assert.are.equal("stop", NS.requestRole())
            w.advance(61)
            NS.requestTick()
            assert.are.equal("swap", NS.requestRole())
            assert.are.equal(0, #w.unread)
        end)
    end)
end)
