-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- "Ask own guild last" orders guildmates and never drops them.
local Queue = {}
Queue.__index = Queue
function Queue.new()
    return setmetatable({ head = 1, tail = 0 }, Queue)
end
function Queue:push(v)
    self.tail = self.tail + 1
    self[self.tail] = v
end
function Queue:pop()
    if self.head > self.tail then return nil end
    local v = self[self.head]
    self[self.head] = nil
    self.head = self.head + 1
    return v
end
function Queue:isEmpty()
    return self.head > self.tail
end
function Queue:size()
    return self.tail - self.head + 1
end

local ASK = "inv layer test"
local NS = {
    Queue = Queue,
    log = function() end,
    isSecret = function()
        return false
    end,
    -- Util's contract is the first result of a successful call, if a non-empty string.
    safeStr = function(fn, ...)
        local ok, v = pcall(fn, ...)
        return (ok and type(v) == "string" and v ~= "") and v or nil
    end,
    normalizeName = function(name)
        return name
    end,
    stripRealm = function(name)
        return name
    end,
    hostSetOwnAskWaiting = function() end,
    playerZoneId = function()
        return 42
    end,
    playerZoneName = function()
        return "The Barrens"
    end,
    fullName = function()
        return "Me"
    end,
    layerCurrent = function()
        return nil
    end,
    sendRecordAsk = function() end,
    buildAskText = function()
        return ASK
    end,
    playerPos = function()
        return nil
    end,
    requestSetNotice = function() end,
    parseRouteTag = function()
        return { zone = "42" }
    end,
    after = function() end,
    lifetimeAdd = function() end,
}

assert(loadfile("Locales/Locale.lua"))("Request", NS)
local chunk = assert(loadfile("Core/Request.lua"))
chunk("Request", NS)
assert(loadfile("Core/Who.lua"))("Request", NS)

-- Each test owns its cleanup, so a failure cannot leak a stub into another spec.
local function withHarness(guildLast, fn)
    local saved = {
        GetTime = _G.GetTime,
        C_FriendList = _G.C_FriendList,
        Enum = _G.Enum,
        IsInGuild = _G.IsInGuild,
        GetGuildInfo = _G.GetGuildInfo,
        LayerWeaverDB = _G.LayerWeaverDB,
    }
    _G.GetTime = function()
        return 100
    end
    _G.C_FriendList = { SendWho = function() end, SetWhoToUi = function() end }
    _G.Enum = { SocialWhoOrigin = { Social = 1 } }
    _G.IsInGuild = function()
        return true
    end
    _G.GetGuildInfo = function()
        return "Guild", "Guild"
    end
    _G.LayerWeaverDB = { guildLast = guildLast }
    local ok, err = pcall(fn)
    for key, value in pairs(saved) do
        _G[key] = value
    end
    assert(ok, err)
end

local function collectAsk(entries)
    NS.requestStop("spec")
    local calls = {}
    NS.sendWhisper = function(toName, text)
        if text == ASK then calls[#calls + 1] = toName end
        return 0
    end
    NS.requestOnEcho("layer", ASK)
    NS.requestStartWhoSearch(nil, nil, {})
    NS.requestOnWhoResults(entries)
    return calls
end

local function guildmate(name)
    return { fullName = name, area = "The Barrens", fullGuildName = "Guild" }
end

local function stranger(name)
    return { fullName = name, area = "The Barrens", fullGuildName = "" }
end

local function farAway(name)
    return { fullName = name, area = "Durotar", fullGuildName = "" }
end

describe("who ask ordering", function()
    it("keeps the /who order when 'guild last' is off", function()
        withHarness(false, function()
            local calls = collectAsk({ stranger("Pug One"), guildmate("Guildmate One") })
            assert.are.same({ "Pug One", "Guildmate One" }, calls)
        end)
    end)

    it("moves guildmates last when 'guild last' is on", function()
        withHarness(true, function()
            local calls = collectAsk({ guildmate("Guildmate Two"), stranger("Pug Two") })
            assert.are.same({ "Pug Two", "Guildmate Two" }, calls)
        end)
    end)

    it("still asks a guildmate when nobody else was found", function()
        withHarness(false, function()
            local calls = collectAsk({ guildmate("Only Mate") })
            assert.are.same({ "Only Mate" }, calls)
        end)
    end)

    it("still asks a lone guildmate when 'guild last' is on", function()
        withHarness(true, function()
            local calls = collectAsk({ guildmate("Only Mate Two") })
            assert.are.same({ "Only Mate Two" }, calls)
        end)
    end)

    it("keeps zone players ahead of other-zone players", function()
        withHarness(false, function()
            local calls = collectAsk({ farAway("Far Away"), stranger("Nearby") })
            assert.are.same({ "Nearby", "Far Away" }, calls)
        end)
    end)

    it("keeps other-zone players ahead of guildmates when 'guild last' is on", function()
        withHarness(true, function()
            local calls = collectAsk({ farAway("Far Away Two"), guildmate("Guildmate Three") })
            assert.are.same({ "Far Away Two", "Guildmate Three" }, calls)
        end)
    end)

    it("keeps a host's reply target when it has no ask entry", function()
        withHarness(true, function()
            NS.heardFrom = { Host = { raw = "Host-Realm", at = 100 } }
            NS.requestTick()
            assert.are.equal("Host-Realm", NS.heardFrom["Host"].raw)
        end)
    end)

    it("replies to that host's raw name after a tick", function()
        withHarness(true, function()
            NS.heardFrom = { Host = { raw = "Host-Realm", at = 100 } }
            NS.requestTick()
            local sent
            NS.sendNote = function(kind, channel)
                sent = { kind = kind, channel = channel }
            end
            NS.hostCanInvite = function()
                return true
            end
            NS.requestReplyHeard("direct", "Host", { zone = "42" }, true, 100)
            assert.are.equal("WHISPER", sent.kind)
            assert.are.equal("Host-Realm", sent.channel)
        end)
    end)

    it("keeps the host target after a burst target expires", function()
        withHarness(true, function()
            collectAsk({ stranger("Collision") })
            NS.heardFrom = { Collision = { raw = "Collision-Realm", at = 100 } }
            _G.GetTime = function()
                return 250.1
            end
            NS.requestTick()
            assert.is_nil(NS.whoFrom["Collision"])

            local sent
            NS.sendNote = function(kind, channel)
                sent = { kind = kind, channel = channel }
            end
            NS.hostCanInvite = function()
                return true
            end
            NS.requestReplyHeard("direct", "Collision", { zone = "42" }, true, 250.1)
            assert.are.equal("WHISPER", sent.kind)
            assert.are.equal("Collision-Realm", sent.channel)
        end)
    end)

    it("sweeps ask targets after the quiet window", function()
        withHarness(true, function()
            collectAsk({ stranger("Pug Three") })
            assert.are.equal("Pug Three", NS.whoFrom["Pug Three"])

            _G.GetTime = function()
                return 250
            end -- exactly 150 s later, still in window
            NS.requestTick()
            assert.are.equal("Pug Three", NS.whoFrom["Pug Three"])

            _G.GetTime = function()
                return 250.1
            end -- just past the window
            NS.requestTick()
            assert.is_nil(NS.whoFrom["Pug Three"])
        end)
    end)

    it("retries a gated whisper instead of burning the ask", function()
        withHarness(true, function()
            NS.requestStop("spec")
            NS.requestOnEcho("layer", ASK)
            NS.requestStartWhoSearch(nil, nil, {})

            local attempts, delayed = 0, nil
            local savedAfter = NS.after
            NS.after = function(secs, fn)
                delayed = { secs = secs, fn = fn }
            end
            NS.sendWhisper = function(_, text)
                if text == ASK then
                    attempts = attempts + 1
                    if attempts == 1 then return nil, "wait", 10 end
                    return 0
                end
                return 0
            end

            local ok, err = pcall(NS.requestOnWhoResults, { stranger("Pug Four") })
            NS.after = savedAfter
            assert(ok, err)
            assert.are.equal(1, attempts)
            assert.is_nil(NS.whoFrom["Pug Four"], "a gated ask leaves no reply route")
            assert.is_not_nil(delayed)
            assert.are.equal(10 + 0.05, delayed.secs)

            -- A gated whisper is not counted, so the retry asks the player again.
            local ok2, err2 = pcall(delayed.fn)
            assert(ok2, err2)
            assert.are.equal(2, attempts)
            assert.are.equal("Pug Four", NS.whoFrom["Pug Four"])
        end)
    end)
    it("passes over a held target without stalling the burst", function()
        withHarness(true, function()
            NS.requestStop("spec")
            NS.requestOnEcho("layer", ASK)
            NS.requestStartWhoSearch(nil, nil, {})

            local asked, delayed = {}, nil
            local savedAfter = NS.after
            NS.after = function(secs, fn)
                delayed = { secs = secs, fn = fn }
            end
            NS.sendWhisper = function(to, text)
                if text ~= ASK then return 0 end
                asked[#asked + 1] = to
                if to == "Pug Held" then return nil, "hold", 50 end
                return 0
            end

            local ok, err = pcall(NS.requestOnWhoResults, { stranger("Pug Held"), stranger("Pug Next") })
            NS.after = savedAfter
            assert(ok, err)
            assert.are.same({ "Pug Held", "Pug Next" }, asked)
            assert.is_nil(delayed, "nothing waits out the held target")
            assert.is_nil(NS.whoFrom["Pug Held"])
            assert.are.equal("Pug Next", NS.whoFrom["Pug Next"])
        end)
    end)

    it("keeps a throttled whisper for the next burst", function()
        withHarness(true, function()
            NS.requestStop("spec")
            NS.requestOnEcho("layer", ASK)
            NS.requestStartWhoSearch(nil, nil, {})

            local attempts, scheduled = 0, nil
            local savedAfter = NS.after
            NS.after = function(secs, fn)
                scheduled = { secs = secs, fn = fn }
            end
            NS.sendWhisper = function(_, text)
                if text == ASK then
                    attempts = attempts + 1
                    return 3
                end
                return 0
            end

            local ok, err = pcall(NS.requestOnWhoResults, { stranger("Pug Five") })
            NS.after = savedAfter
            assert(ok, err)
            assert.are.equal(1, attempts)
            assert.is_not_nil(scheduled)
            assert.is_nil(NS.whoFrom["Pug Five"], "a throttled ask leaves no reply route")

            -- The next burst takes the player again instead of skipping them.
            NS.sendWhisper = function(_, text)
                if text == ASK then attempts = attempts + 1 end
                return 0
            end
            local ok2, err2 = pcall(scheduled.fn)
            assert(ok2, err2)
            assert.are.equal(2, attempts)
            assert.are.equal("Pug Five", NS.whoFrom["Pug Five"])
        end)
    end)
end)
