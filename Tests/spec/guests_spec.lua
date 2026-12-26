-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The guests a host invited. Who is counted, who is removed, and what happens
-- to the group's loot method.

local base = require("Tests.wow_mock")

-- One host with its own state and a fake party. Reads fall through to the
-- shared mock, writes stay here.
local function world(fn)
    local names = { "GetTime", "IsInGroup", "IsInRaid", "UnitExists", "UnitIsGroupLeader", "LayerWeaverDB", "time" }
    local saved = {}
    for _, n in ipairs(names) do
        saved[n] = _G[n]
    end
    local w = { now = 1000, party = {}, leader = true, kicked = {}, invited = {}, loot = base.LOOT_GROUP, sets = {}, timers = {}, said = {} }
    _G.GetTime = function()
        return w.now
    end
    _G.time = function()
        return 5000
    end
    _G.IsInGroup = function()
        return #w.party > 0
    end
    _G.IsInRaid = function()
        return false
    end
    _G.UnitExists = function()
        return false
    end
    _G.UnitIsGroupLeader = function()
        return w.leader
    end
    _G.LayerWeaverDB = {}

    local NS = setmetatable({
        groupMembers = function()
            return w.party
        end,
        uninviteUnit = function(name)
            w.kicked[#w.kicked + 1] = name
            return true
        end,
        inviteUnit = function(name)
            w.invited[#w.invited + 1] = name
            return true
        end,
        getLootMethod = function()
            return w.loot
        end,
        setLootMethod = function(m)
            w.sets[#w.sets + 1] = m
            if not w.lootStuck then w.loot = m end
            return true
        end,
        after = function(secs, cb)
            w.timers[#w.timers + 1] = { at = w.now + secs, cb = cb }
        end,
        say = function(text)
            w.said[#w.said + 1] = text
        end,
        inInstance = function()
            return false
        end,
        inCombat = function()
            return false
        end,
        sendRestricted = function()
            return false
        end,
        sendNote = function()
            return 0
        end,
        lsSendNote = function() end,
        layerScanVisible = function() end,
        layerCurrent = function()
            return nil
        end,
        layerSame = function(a, b)
            return a == b
        end,
        requestReplyHeard = function() end,
        layerChannelId = function()
            return 5
        end,
        generalChannelId = function()
            return 1
        end,
    }, { __index = base })
    NS.PARTY_MAX = 5
    assert(loadfile("Core/Send.lua"))("Guests", NS)
    assert(loadfile("Core/ChatFilter.lua"))("Guests", NS)
    -- Send defines these for real, so the fakes go back on top.
    NS.sendRestricted = function()
        return false
    end
    NS.sendNote = function()
        return 0
    end
    assert(loadfile("Core/Host.lua"))("Guests", NS)

    -- Runs every timer due by the new time, oldest first.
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
    -- One guest asks by whisper, is invited and joins.
    function w.guest(name)
        NS.hostOnRequest("whisper", "inv layer", name)
        w.advance(2)
        w.party[#w.party + 1] = name
        NS.hostOnRoster()
    end

    local ok, err = pcall(fn, NS, w)
    for _, n in ipairs(names) do
        _G[n] = saved[n]
    end
    assert(ok, err)
end

describe("host guests", function()
    it("counts an invited guest once and forgets them when they leave", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            assert.are.same({ "Ann" }, w.invited)
            assert.are.equal(1, NS.hostStats().joined)
            NS.hostOnRoster()
            assert.are.equal(1, NS.hostStats().joined, "a repeat roster event is not a join")

            w.party = {}
            NS.hostOnRoster()
            -- Someone of the same name the player invites later is not our guest.
            w.now = w.now + 400
            NS.hostTick()
            w.party = { "Ann" }
            NS.hostOnRoster()
            NS.hostKick()
            assert.are.equal(0, #w.kicked)
        end)
    end)

    it("removes only the guests it invited", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            w.party[#w.party + 1] = "Friend"
            NS.hostOnRoster()
            NS.hostKick()
            assert.are.same({ "Ann" }, w.kicked)
        end)
    end)

    it("removes nobody without the lead", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            w.leader = false
            NS.hostKick()
            assert.are.equal(0, #w.kicked)
        end)
    end)

    it("removes a guest who accepts after Host went off", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            NS.hostOnRequest("whisper", "inv layer", "Ann")
            w.advance(2)
            NS.hostSetHosting(false, true)
            w.party = { "Ann" }
            NS.hostOnRoster()
            assert.are.same({ "Ann" }, w.kicked)
            assert.are.equal(0, NS.hostStats().joined)
        end)
    end)
end)

describe("host log", function()
    local function entriesFor(name)
        local out = {}
        for _, e in ipairs(_G.LayerWeaverDB.log or {}) do
            if e.a == base.normalizeName(name) then out[#out + 1] = e end
        end
        return out
    end

    it("keeps one entry for an ask it will not serve, with the reason", function()
        world(function(NS)
            NS.hostSetHosting(true, true)
            NS.isBlacklisted = function()
                return true
            end
            NS.hostOnRequest("whisper", "inv layer", "Ann")
            local list = entriesFor("Ann")
            assert.are.equal(1, #list)
            assert.are.equal("request", list[1].kind)
            assert.are.equal("inv layer", list[1].b)
            assert.are.equal("skipped: blacklisted", list[1].d)
            assert.are.equal(1, NS.hostStats().skipped)
        end)
    end)

    it("does not write one asker's reason on another's entry", function()
        world(function(NS, w)
            NS.FOREVER = true
            NS.hostSetHosting(true, true)
            NS.hostOnRequest("guild", "inv layer", "Ann", { zone = "42" })
            NS.hostOnRequest("guild", "inv layer", "Bob", { zone = "42" })
            NS.inInstance = function()
                return true
            end
            w.advance(5)
            for _, name in ipairs({ "Ann", "Bob" }) do
                for _, e in ipairs(entriesFor(name)) do
                    if e.kind == "skip" then assert.are.equal("in an instance", e.b) end
                    if e.kind == "request" and e.d then assert.are.equal("skipped: in an instance", e.d) end
                end
            end
            assert.are.equal(2, NS.hostStats().skipped)
        end)
    end)
end)

describe("host loot", function()
    it("sets free for all for its own guests", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            assert.are.equal(base.LOOT_FFA, w.loot)
        end)
    end)

    it("puts the old method back when someone else joins", function()
        world(function(NS, w)
            w.loot = 4
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            assert.are.equal(base.LOOT_FFA, w.loot)
            w.party[#w.party + 1] = "Friend"
            NS.hostOnRoster()
            assert.are.equal(4, w.loot)
        end)
    end)

    it("leaves the loot of the player's own group alone", function()
        world(function(NS, w)
            NS.hostSetHosting(true, true)
            w.party = { "Friend" }
            NS.hostOnRoster()
            w.advance(5)
            assert.are.equal(0, #w.sets)
        end)
    end)

    it("stops after three refused tries", function()
        world(function(NS, w)
            w.lootStuck = true
            NS.hostSetHosting(true, true)
            w.guest("Ann")
            for _ = 1, 10 do
                w.advance(2)
                NS.hostOnRoster()
            end
            assert.is_true(#w.sets >= 1 and #w.sets <= 3)
        end)
    end)
end)

describe("camp and sleeping bag pause", function()
    local CAMP, BAG = 1229739, 429959

    -- auras maps a spell id to its aura, to "error" or to a secret marker.
    local function camp(auras, fn)
        world(function(NS, w)
            NS.FOREVER = true
            local saved = _G.C_UnitAuras
            local calls = { index = 0, byId = 0 }
            _G.C_UnitAuras = {
                GetAuraDataByIndex = function(_, i)
                    calls.index = calls.index + 1
                    if i <= 20 then return { spellId = i } end
                end,
                GetPlayerAuraBySpellID = function(id)
                    calls.byId = calls.byId + 1
                    local a = auras[id]
                    if a == "error" then error("aura is secret") end
                    return a
                end,
            }
            local ok, err = pcall(fn, NS, w, calls)
            _G.C_UnitAuras = saved
            base.setSecret(nil)
            assert(ok, err)
        end)
    end

    it("asks for the two auras by id and never walks the buff list", function()
        camp({}, function(NS, _, calls)
            assert.is_true((NS.hostCanInvite()))
            assert.are.equal(0, calls.index)
            assert.are.equal(2, calls.byId)
        end)
    end)

    it("pauses at a campfire", function()
        camp({ [CAMP] = { spellId = CAMP } }, function(NS)
            local ok, why = NS.hostCanInvite()
            assert.is_false(ok)
            assert.are.equal("at a camp", why)
        end)
    end)

    it("pauses in a sleeping bag until it is full or the wait is over", function()
        camp({ [BAG] = { spellId = BAG, applications = 1, duration = 7200, expirationTime = 1000 + 7200 - 10 } }, function(NS)
            local ok, why = NS.hostCanInvite()
            assert.is_false(ok)
            assert.are.equal("in sleeping bag", why)
        end)
        camp({ [BAG] = { spellId = BAG, applications = 3, duration = 7200, expirationTime = 8190 } }, function(NS)
            assert.is_true((NS.hostCanInvite()))
        end)
        camp({ [BAG] = { spellId = BAG, applications = 1, duration = 7200, expirationTime = 1000 + 7200 - 300 } }, function(NS)
            assert.is_true((NS.hostCanInvite()))
        end)
    end)

    it("keeps hosting when an aura cannot be read", function()
        camp({ [CAMP] = "error", [BAG] = "error" }, function(NS)
            assert.is_true((NS.hostCanInvite()))
        end)
        local hidden = { spellId = CAMP }
        camp({ [CAMP] = hidden }, function(NS)
            base.setSecret(hidden)
            assert.is_true((NS.hostCanInvite()))
        end)
    end)
end)
