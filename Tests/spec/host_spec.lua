-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- A claim is stored as { by, at }, and the sweep once did arithmetic on the
-- table itself.
local NS = require("Tests.wow_mock")
NS.PARTY_MAX = 5

-- Host matches refusal lines with Send's shared system patterns, as in the TOC order.
assert(loadfile("Core/Send.lua"))("Host", NS)
assert(loadfile("Core/ChatFilter.lua"))("Host", NS)
local chunk = assert(loadfile("Core/Host.lua"))
chunk("Host", NS)

-- Reads Host's locals through upvalues, so production needs no test accessor.
local function upvalue(fn, name)
    for i = 1, 60 do
        local key, value = debug.getupvalue(fn, i)
        if not key then return nil end
        if key == name then return value end
    end
end

local prune = assert(upvalue(NS.hostTick, "pruneHostState"), "pruneHostState upvalue missing")
local claims = assert(upvalue(prune, "claims"), "claims upvalue missing")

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

describe("host claim sweep", function()
    it("keeps a claim until its keep window ends, then drops it", function()
        withClock(100, function(setNow)
            NS.hostOnNote("lw:claim Bram", "Hosty")
            local key = NS.normalizeName("Bram")
            assert.is_not_nil(claims[key])
            assert.are.equal("number", type(claims[key].at))
            assert.are.equal(NS.normalizeName("Hosty"), claims[key].by)

            NS.hostTick()
            assert.is_not_nil(claims[key], "a fresh claim survives the sweep")

            setNow(190)
            NS.hostTick()
            assert.is_not_nil(claims[key], "a claim at the keep line survives")

            setNow(190.1)
            NS.hostTick()
            assert.is_nil(claims[key], "a claim past the keep line is dropped")
        end)
    end)

    it("drops a malformed claim entry", function()
        withClock(100, function()
            claims["Broken"] = true
            NS.hostTick()
            assert.is_nil(claims["Broken"])
        end)
    end)
end)

describe("host heard targets", function()
    it("records the raw name from a heard note", function()
        withClock(100, function()
            NS.requestOnHeard = function() end
            NS.hostOnNote("lw:heard Bram|42|42|h", "Host-Realm")
            local entry = NS.heardFrom[NS.normalizeName("Host-Realm")]
            assert.is_not_nil(entry)
            assert.are.equal("Host-Realm", entry.raw)
            assert.are.equal(100, entry.at)
        end)
    end)

    it("keeps a heard target for the keep window, then drops it", function()
        withClock(100, function(setNow)
            NS.heardFrom["Host"] = { raw = "Host-Realm", at = 100 }
            NS.hostTick()
            assert.is_not_nil(NS.heardFrom["Host"])

            setNow(1000)
            NS.hostTick()
            assert.is_not_nil(NS.heardFrom["Host"], "a target at the keep line survives")

            setNow(1000.1)
            NS.hostTick()
            assert.is_nil(NS.heardFrom["Host"], "a target past the keep line is dropped")
        end)
    end)
end)

describe("host state kept across a reload", function()
    local lootKeptOf = function()
        return upvalue(NS.hostOnEnterWorld, "lootKept")
    end

    it("drops corrupt ages, names and loot method from the saved copy", function()
        withClock(100, function()
            local savedTime = _G.time
            _G.time = function()
                return 5000
            end
            local me = NS.fullName("player")
            _G.LayerWeaverDB = {
                hostKept = {
                    who = me,
                    at = 4990,
                    sent = { "x", -5, 3 },
                    invited = { [42] = 1, Good = 2, Bad = "y" },
                    movedBy = { [""] = 1 },
                    loot = { was = "neon", guests = { "Ann", 7, "" } },
                },
            }
            local ok, err = pcall(NS.hostUnkeep)
            _G.time = savedTime
            assert(ok, err)
            assert.is_nil(_G.LayerWeaverDB.hostKept)
            local kept = lootKeptOf()
            assert.is_not_nil(kept)
            assert.is_nil(kept.was)
            assert.are.same({ "Ann" }, kept.guests)
            _G.LayerWeaverDB = nil
        end)
    end)
end)

describe("host saved rest list", function()
    it("drops expired, future and corrupt rests on load", function()
        local savedTime = _G.time
        _G.time = function()
            return 200000
        end
        _G.LayerWeaverDB = {
            rest = {
                Fresh = { at = 199000, id = "1" },
                Old = { at = 1000, id = "2" },
                Future = { at = 300000, id = "3" },
                Junk = "x",
            },
        }
        local ok, err = pcall(NS.hostLoadDB)
        _G.time = savedTime
        local rest = _G.LayerWeaverDB.rest
        _G.LayerWeaverDB = nil
        assert(ok, err)
        assert.is_not_nil(rest.Fresh)
        assert.is_nil(rest.Old)
        assert.is_nil(rest.Future)
        assert.is_nil(rest.Junk)
    end)
end)

describe("host invite refusals", function()
    local function pendingTable()
        return upvalue(upvalue(NS.hostCanInvite, "pendingCount"), "pending")
    end

    it("keeps an invite pending after the invite confirmation line", function()
        local savedInvite, savedDecline = _G.ERR_INVITE_PLAYER_S, _G.ERR_DECLINE_GROUP_S
        _G.ERR_INVITE_PLAYER_S = "You have invited %s to join your group."
        _G.ERR_DECLINE_GROUP_S = "%s declines your group invitation."
        local p = pendingTable()
        local bob, bobby = NS.normalizeName("Bob"), NS.normalizeName("Bobby")
        p[bob], p[bobby] = 100, 100
        withClock(100, function()
            NS.hostFreePending("You have invited Bob to join your group.")
            assert.are.equal(100, p[bob], "the confirmation is not a refusal")
            NS.hostFreePending("Bobby declines your group invitation.")
            assert.is_nil(p[bobby])
            assert.are.equal(100, p[bob], "a longer name does not free a shorter one")
        end)
        p[bob] = nil
        _G.ERR_INVITE_PLAYER_S, _G.ERR_DECLINE_GROUP_S = savedInvite, savedDecline
    end)
end)

describe("host seen-layer note", function()
    it("skips a plain ask whose seen note names our layer", function()
        local saved = {
            layerCurrent = NS.layerCurrent,
            layerOurs = NS.layerOurs,
            hostSettleHeard = NS.hostSettleHeard,
            say = NS.say,
        }
        NS.layerCurrent = function()
            return "500-1"
        end
        NS.layerOurs = function(id)
            return id == "500-1"
        end
        NS.hostSettleHeard = function() end
        NS.say = function() end
        local savedInGroup = _G.IsInGroup
        _G.IsInGroup = function()
            return false
        end
        local ok, err = pcall(function()
            NS.hostSetHosting(true, true)
            NS.hostOnNote("lw:seen 400-1 500-1 1-2-3 x", "Seer")
            local before = NS.hostStats().skipped
            NS.hostOnRequest("layer", "inv layer", "Seer", nil, "42")
            assert.are.equal(before + 1, NS.hostStats().skipped)
            NS.hostSetHosting(false, true)
        end)
        _G.IsInGroup = savedInGroup
        for k, v in pairs(saved) do
            NS[k] = v
        end
        assert(ok, err)
    end)
end)

describe("host claims", function()
    local claimThenInvite = assert(upvalue(NS.hostOnRequest, "claimThenInvite"), "claimThenInvite upvalue missing")
    local sendClaim = assert(upvalue(claimThenInvite, "sendClaim"), "sendClaim upvalue missing")

    local function capture(fn)
        local saved = { sendNote = NS.sendNote, lsSendNote = NS.lsSendNote, generalChannelId = NS.generalChannelId, layerChannelId = NS.layerChannelId }
        local notes, lsNotes = {}, {}
        NS.sendNote = function(kind, channel, text)
            notes[#notes + 1] = { kind = kind, channel = channel, text = text }
            return 0
        end
        NS.lsSendNote = function(kind, channel, text)
            lsNotes[#lsNotes + 1] = { kind = kind, channel = channel, text = text }
        end
        NS.generalChannelId = function()
            return 1
        end
        NS.layerChannelId = function()
            return 5
        end
        local ok, err = pcall(fn, notes, lsNotes)
        for k, v in pairs(saved) do
            NS[k] = v
        end
        assert(ok, err)
    end

    it("claims a General ask on General, without the LayerSwap word", function()
        capture(function(notes, lsNotes)
            sendClaim("Ann", "general")
            assert.are.same({ { kind = "CHANNEL", channel = 1, text = "lw:claim Ann" } }, notes)
            assert.are.equal(0, #lsNotes)
        end)
    end)

    it("still claims layer and guild asks on both prefixes", function()
        capture(function(notes, lsNotes)
            sendClaim("Ann", "layer")
            sendClaim("Ann", "guild")
            assert.are.equal(5, notes[1].channel)
            assert.are.equal("GUILD", notes[2].kind)
            assert.are.equal(2, #lsNotes)
        end)
    end)

    it("sends nothing for a whisper or a missing channel", function()
        capture(function(notes)
            NS.generalChannelId = function()
                return nil
            end
            sendClaim("Ann", "general")
            sendClaim("Ann", "whisper")
            assert.are.equal(0, #notes)
        end)
    end)
end)
