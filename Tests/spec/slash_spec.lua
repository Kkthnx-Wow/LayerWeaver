-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Loads the /lw router against the mock and captures what it says.

local NS = require("Tests.wow_mock")

-- The router registers its command at load and reads _G.
_G.SlashCmdList = _G.SlashCmdList or {}
local chunk = assert(loadfile("UI/Slash.lua"))
chunk("LayerWeaver", NS)
local handler = assert(_G.SlashCmdList["LAYERWEAVER"])

local function run(cmd)
    local out = {}
    local say = NS.say
    NS.say = function(msg)
        out[#out + 1] = msg
    end
    handler(cmd)
    NS.say = say
    return out
end

local function logLines(log, cmd)
    local saved = _G.LayerWeaverDB
    _G.LayerWeaverDB = { log = log }
    local out = run(cmd or "log")
    _G.LayerWeaverDB = saved
    return out
end

describe("/lw log", function()
    it("reports an empty log", function()
        local out = logLines(nil)
        assert.are.equal(1, #out)
        assert.are.equal("Log is empty.", out[1])
    end)

    it("treats a corrupted saved log as empty", function()
        local out = logLines("junk")
        assert.are.equal(1, #out)
        assert.are.equal("Log is empty.", out[1])
    end)

    it("says when stored entries are unreadable", function()
        local out = logLines({ "junk", 5 })
        assert.are.equal(1, #out)
        assert.are.equal("Log has 2 entries, none readable.", out[1])
    end)

    it("prints only the readable window beside the stored count", function()
        local out = logLines({
            { kind = "probe", t = "00:00:00", a = 1 },
            { kind = "probe", t = "00:00:00", a = 2 },
            "junk",
        })
        assert.are.equal(3, #out)
        assert.are.equal("Newest 2 of 3 log entries", out[1])
        assert.are.equal("  00:00:00  probe  2", out[2])
        assert.are.equal("  00:00:00  probe  1", out[3])
    end)

    it("marks a damaged timestamp", function()
        local out = logLines({ { kind = "probe", a = 1 } })
        assert.are.equal("Newest 1 of 1 log entries", out[1])
        assert.are.equal("  ?  probe  1", out[2])
    end)

    it("marks an empty timestamp", function()
        local out = logLines({ { kind = "probe", t = "", a = 1 } })
        assert.are.equal("Newest 1 of 1 log entries", out[1])
        assert.are.equal("  ?  probe  1", out[2])
    end)

    it("prints every payload field that is present", function()
        local out = logLines({
            { kind = "loot", t = "12:00:00", a = "set", b = "ffa", c = 3 },
        })
        assert.are.equal(2, #out)
        assert.are.equal("Newest 1 of 1 log entries", out[1])
        assert.are.equal("  12:00:00  loot  set  ffa  3", out[2])
    end)

    it("prints the fourth payload field", function()
        local out = logLines({ { kind = "loot", t = "12:00:00", a = 1, b = 2, c = 3, d = 4 } })
        assert.are.equal("  12:00:00  loot  1  2  3  4", out[2])
    end)

    it("caps the listing at five entries", function()
        local log = {}
        for i = 1, 6 do
            log[i] = { kind = "k" .. i, t = "00:00:0" .. i }
        end
        local out = logLines(log)
        assert.are.equal(6, #out)
        assert.are.equal("Newest 5 of 6 log entries", out[1])
        assert.are.equal("  00:00:06  k6", out[2])
        assert.are.equal("  00:00:02  k2", out[#out])
    end)

    it("takes a count and clamps it", function()
        local log = {}
        for i = 1, 60 do
            log[i] = { kind = "k" .. i, t = "00:00:00" }
        end
        assert.are.equal(3, #logLines(log, "log 2"))
        assert.are.equal("Newest 50 of 60 log entries", logLines(log, "log 99")[1])
        assert.are.equal("Newest 1 of 60 log entries", logLines(log, "log 0")[1])
    end)
end)

describe("/lw swap", function()
    local function swapRun(arg, layers)
        local savedList, savedSwap, savedPrivate = NS.layerList, NS.requestSwap, NS.layerIsPrivate
        local asked
        NS.layerList = function()
            return layers or {}
        end
        NS.requestSwap = function(id)
            asked = id
        end
        NS.layerIsPrivate = function()
            return false
        end
        local out = run("swap " .. arg)
        NS.layerList, NS.requestSwap, NS.layerIsPrivate = savedList, savedSwap, savedPrivate
        return out, asked
    end

    it("asks for a seen layer letter", function()
        local zone = NS.playerZoneName()
        local out, asked = swapRun("B", { { id = "L1", letter = "B", zone = zone } })
        assert.are.equal(0, #out)
        assert.are.equal("L1", asked)
    end)

    it("reports a layer letter it has not seen", function()
        local out, asked = swapRun("B")
        assert.is_nil(asked)
        assert.are.equal(1, #out)
        assert.are.equal("No Layer B seen in this zone yet.", out[1])
    end)

    it("handles the number form per client", function()
        local out, asked = swapRun("1429")
        assert.is_nil(asked)
        if NS.FOREVER then
            assert.are.equal("Layer numbers are not available on Forever. Use a layer letter.", out[1])
        else
            assert.are.equal("No layer 1429 seen in this zone yet.", out[1])
        end
    end)

    it("asks for a seen NovaWorldBuffs number on Classic", function()
        if NS.FOREVER then return end
        local zone = NS.playerZoneName()
        local out, asked = swapRun("1429", { { id = "L2", nwb = 1429, zone = zone } })
        assert.are.equal(0, #out)
        assert.are.equal("L2", asked)
    end)

    it("rejects any other argument", function()
        local out, asked = swapRun("zz")
        assert.is_nil(asked)
        assert.are.equal(1, #out)
        assert.are.equal("Use /lw swap <letter> or /lw swap <number>.", out[1])
    end)
end)

describe("/lw guild", function()
    local function guildRun(cmd)
        local saved = NS.requestSwapGuild
        local asked = false
        NS.requestSwapGuild = function()
            asked = true
        end
        local out = run(cmd)
        NS.requestSwapGuild = saved
        return out, asked
    end

    it("asks only the guild", function()
        local out, asked = guildRun("guild")
        assert.are.equal(0, #out)
        assert.is_true(asked)
    end)

    it("rejects the guild prefix as unknown", function()
        local out, asked = guildRun("guilds")
        assert.is_false(asked)
        assert.are.equal("Unknown command. Type /lw help for options.", out[1])
    end)
end)

describe("/lw help and unknown commands", function()
    it("lists the layer argument and hosting switches", function()
        local out = run("help")
        assert.are.equal(4, #out)
        assert.are.equal("Commands: /lw | /lw swap [layer] | /lw stop | /lw guild | /lw host | /lw on | /lw off | /lw kick", out[1])
        assert.are.equal("Lists: /lw words | /lw block | /lw blacklist, each with add or del and a value", out[2])
        assert.are.equal("Options: /lw guildonly | /lw tooltip | /lw alert | /lw mute | /lw delay [seconds]", out[3])
        assert.are.equal("More: /lw mini | /lw minimap | /lw cap | /lw anarchy | /lw status | /lw stats [reset] | /lw log [count]", out[4])
    end)

    it("rejects an unknown command", function()
        local out = run("bogus")
        assert.are.equal(1, #out)
        assert.are.equal("Unknown command. Type /lw help for options.", out[1])
    end)
end)

describe("/lw lists, options and stats", function()
    local savedDB, savedTime, savedOnOff, savedStats
    before_each(function()
        savedDB, savedTime = _G.LayerWeaverDB, _G.time
        savedOnOff, savedStats = NS.themeOnOff, NS.hostStats
        NS.themeOnOff = function(on)
            return on and "ON" or "OFF"
        end
        NS.hostStats = function()
            return { requests = 2, invites = 1, joined = 1, skipped = 1 }
        end
        _G.time = function()
            return 1000
        end
        _G.LayerWeaverDB = {}
        NS.settingsLoadDB()
    end)
    after_each(function()
        _G.LayerWeaverDB, _G.time = savedDB, savedTime
        NS.themeOnOff, NS.hostStats = savedOnOff, savedStats
        NS.settingsLoadDB()
    end)

    it("adds, lists and removes ask words", function()
        assert.are.equal("Added hop to Ask words.", run("words add Hop")[1])
        assert.are.equal("Already on the list.", run("words add hop")[1])
        assert.are.equal("Ask words: hop", run("words")[1])
        assert.are.equal("Removed hop from Ask words.", run("words del hop")[1])
        assert.are.equal("Ask words: none.", run("words")[1])
        assert.are.equal("nope is not on Ask words.", run("words del nope")[1])
    end)

    it("keeps a blocked phrase and refuses a bad entry", function()
        assert.are.equal("Added boost run to Blocked words.", run("block add boost   run")[1])
        assert.is_truthy(string.find(run("block add !!")[1], "Not added", 1, true))
        assert.are.equal("Added bob-realm to Blacklist.", run("blacklist add Bob-Realm")[1])
        assert.is_true(NS.isBlacklisted("Bob-Realm"))
    end)

    it("toggles guild-only hosting", function()
        run("guildonly")
        assert.is_true(LayerWeaverDB.hostGuildOnly)
        run("guildonly")
        assert.is_false(LayerWeaverDB.hostGuildOnly)
    end)

    it("turns the tooltip line off from its default", function()
        run("tooltip")
        assert.is_false(LayerWeaverDB.tooltipLayer)
    end)

    it("sets a listed delay and refuses another", function()
        assert.are.equal("Auto-leave after 10 s.", run("delay 10")[1])
        assert.are.equal(10, LayerWeaverDB.autoLeaveDelay)
        assert.are.equal("Pick one of: 2, 4, 6, 8, 10, 15, 20 seconds.", run("delay 7")[1])
        assert.are.equal("Auto-leave after 15 s.", run("delay")[1])
    end)

    it("reports session and lifetime stats and resets them", function()
        NS.lifetimeAdd("swaps")
        local out = run("stats")
        assert.are.equal(3, #out)
        assert.is_truthy(string.find(out[2], "1 swaps", 1, true))
        run("stats reset")
        assert.are.equal(0, LayerWeaverDB.lifetime.swaps)
    end)
end)
