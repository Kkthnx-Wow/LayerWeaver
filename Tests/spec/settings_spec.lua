-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Settings reads untrusted saved data and the player's own list entries.

local NS = require("Tests.wow_mock")

local savedTime
local function load(db)
    _G.LayerWeaverDB = db
    NS.settingsLoadDB()
    return db
end

describe("settings", function()
    before_each(function()
        savedTime = _G.time
        _G.time = function()
            return 1000
        end
    end)
    after_each(function()
        _G.time = savedTime
        _G.LayerWeaverDB = nil
        NS.settingsLoadDB()
    end)

    it("drops flags of the wrong type and keeps real ones", function()
        local db = load({ hostGuildOnly = "yes", tooltipLayer = false, alertSound = true, muteGroupSounds = 1 })
        assert.is_nil(db.hostGuildOnly)
        assert.is_false(db.tooltipLayer)
        assert.is_true(db.alertSound)
        assert.is_nil(db.muteGroupSounds)
    end)

    it("keeps only a listed auto-leave delay and steps through the list", function()
        local db = load({ autoLeaveDelay = 7 })
        assert.is_nil(db.autoLeaveDelay)
        assert.are.equal(4, NS.autoLeaveDelay())
        assert.are.equal(6, NS.autoLeaveDelayNext())
        assert.are.equal(6, db.autoLeaveDelay)
        db.autoLeaveDelay = 20
        assert.are.equal(2, NS.autoLeaveDelayNext())
        db.autoLeaveDelay = 2
        assert.are.equal(4, NS.autoLeaveDelayNext())
        -- The default is not stored.
        assert.is_nil(db.autoLeaveDelay)
    end)

    it("cleans saved lists and fills the match tables", function()
        local db = load({
            askWords = { "Hop", "hop", "x", "two words", 5, "lyr" },
            blockWords = { "WTS", "boost run", "  spaced   out  ", "!" },
            blacklist = { "Bob-Realm", "has space", "" },
        })
        assert.are.same({ "hop", "lyr" }, db.askWords)
        assert.are.same({ "wts", "boost run", "spaced out" }, db.blockWords)
        assert.are.same({ "bob-realm" }, db.blacklist)
        assert.is_true(NS.userAskWords.hop)
        assert.are.same({ "hop", "lyr" }, NS.userAskList)
        assert.is_true(NS.userBlockWords.wts)
        assert.is_nil(NS.userBlockWords["boost run"])
        assert.are.same({ "boost run", "spaced out" }, NS.userBlockPhrases)
    end)

    it("matches a digit or non-Latin entry as plain text", function()
        load({})
        assert.are.equal("lf1m", NS.listAdd("block", "LF1M"))
        assert.are.same({ "lf1m" }, NS.userBlockPhrases)
        -- "sloy" in Cyrillic, two bytes a letter.
        local word = "\209\129\208\187\208\190\208\185"
        assert.are.equal(word, NS.listAdd("ask", word))
        assert.are.same({ word }, NS.userAskLoose)
        assert.is_nil(NS.userAskWords[word])
        assert.is_nil(NS.listAdd("ask", "\209\129!"))
    end)

    it("drops a list that is not a table", function()
        local db = load({ askWords = "hop", blacklist = { 1, 2 } })
        assert.is_nil(db.askWords)
        assert.is_nil(db.blacklist)
        assert.are.equal(0, #NS.userAskList)
    end)

    it("adds and removes entries and refuses bad ones", function()
        load({})
        assert.are.equal("hop", NS.listAdd("ask", " HOP "))
        local v, why = NS.listAdd("ask", "hop")
        assert.is_nil(v)
        assert.are.equal("dup", why)
        v, why = NS.listAdd("ask", "no spaces")
        assert.is_nil(v)
        assert.are.equal("bad", why)
        v, why = NS.listAdd("nope", "hop")
        assert.is_nil(v)
        assert.are.equal("bad", why)
        assert.is_true(NS.userAskWords.hop)
        assert.are.equal("hop", NS.listDel("ask", "Hop"))
        assert.is_nil(NS.userAskWords.hop)
        assert.is_nil(LayerWeaverDB.askWords)
        assert.is_nil(NS.listDel("ask", "hop"))
    end)

    it("stops a list at its cap", function()
        load({})
        local letters = "abcdefghijklmnopqrstuvwxyz"
        for i = 1, 50 do
            local a, b = math.floor((i - 1) / 26) + 1, (i - 1) % 26 + 1
            assert.is_truthy(NS.listAdd("ask", "w" .. letters:sub(a, a) .. letters:sub(b, b)))
        end
        local v, why = NS.listAdd("ask", "another")
        assert.is_nil(v)
        assert.are.equal("full", why)
    end)

    it("matches a blacklisted name with or without its realm", function()
        load({})
        NS.listAdd("player", "Bob")
        assert.is_true(NS.isBlacklisted("Bob"))
        assert.is_true(NS.isBlacklisted("bob-OtherRealm"))
        assert.is_false(NS.isBlacklisted("Bobby"))
        NS.setSecret("Bob")
        assert.is_false(NS.isBlacklisted("Bob"))
        NS.setSecret(nil)
    end)

    it("matches a Forever first name that arrives with its surname", function()
        load({})
        NS.listAdd("player", "Bob")
        local saved = NS.FOREVER
        NS.FOREVER = true
        local hit, other = NS.isBlacklisted("Bob Smith"), NS.isBlacklisted("Bobby Smith")
        NS.FOREVER = saved
        assert.is_true(hit)
        assert.is_false(other)
    end)

    it("repairs lifetime counters and counts up", function()
        local db = load({ lifetime = { requests = 3, invites = -1, joined = 0 / 0, swaps = 1.5, asks = "9", since = 500 } })
        assert.are.equal(3, db.lifetime.requests)
        assert.are.equal(0, db.lifetime.invites)
        assert.are.equal(0, db.lifetime.joined)
        assert.are.equal(0, db.lifetime.swaps)
        assert.are.equal(0, db.lifetime.asks)
        assert.are.equal(500, db.lifetime.since)
        NS.lifetimeAdd("swaps")
        NS.lifetimeAdd("unknown")
        assert.are.equal(1, db.lifetime.swaps)
        assert.is_nil(db.lifetime.unknown)
        NS.lifetimeReset()
        assert.are.equal(0, LayerWeaverDB.lifetime.requests)
        assert.are.equal(1000, LayerWeaverDB.lifetime.since)
    end)

    it("starts a fresh lifetime table when none is saved", function()
        local db = load({ lifetime = "junk" })
        assert.are.equal(0, db.lifetime.swaps)
        assert.are.equal(1000, db.lifetime.since)
    end)
end)
