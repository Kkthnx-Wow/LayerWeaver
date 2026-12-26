-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- A transient refusal holds one target for a window, a throttle pauses its
-- chat type for seconds, and a permanent one holds the type for the session.

local NS = require("Tests.wow_mock")

_G.IsInGuild = function()
    return true
end

_G.JoinChannelByName = function()
    return true
end

local sent, calls
local savedChatInfo, savedGuild, savedJoin = _G.C_ChatInfo, _G.IsInGuild, _G.JoinChannelByName

_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function()
        return true
    end,
    SendAddonMessage = function(prefix, text, kind, target)
        calls = calls + 1
        sent = { prefix = prefix, text = text, kind = kind, target = target }
        return NS.testSendResult or 0
    end,
    AreOutgoingAddonChatMessagesRestricted = function()
        return false
    end,
}

local chunk = assert(loadfile("Core/Send.lua"))
chunk("LayerWeaver", NS)
assert(loadfile("Core/ChatFilter.lua"))("LayerWeaver", NS)

local function withTime(now, fn)
    local saved = _G.GetTime
    _G.GetTime = function()
        return now
    end
    fn()
    _G.GetTime = saved
end

local function attempt(now, kind, channel)
    local res, why, wait
    withTime(now, function()
        res, why, wait = NS.sendNote(kind, channel, "lw:probe")
    end)
    return res, why, wait
end

describe("send gate", function()
    it("sends once the API accepts the target", function()
        calls, sent = 0, nil
        NS.testSendResult = 0
        assert.are.equal(0, attempt(100, "WHISPER", "Bram"))
        assert.are.equal(1, calls)
        assert.are.equal("WHISPER", sent and sent.kind)
    end)

    it("retries a transient refusal after the window", function()
        calls, sent = 0, nil
        NS.testSendResult = 12 -- TargetOffline
        assert.are.equal(12, attempt(100, "WHISPER", "Alf"))
        assert.are.equal(1, calls)
        -- Inside the window the gate answers without calling the API.
        local res, why, wait = attempt(130, "WHISPER", "Alf")
        assert.is_nil(res)
        assert.are.equal("hold", why, "one target is held, not the send type")
        assert.are.equal(30, wait)
        assert.are.equal(1, calls)
        -- Past it the send is tried again, and a target that is back online
        -- goes through.
        NS.testSendResult = 0
        assert.are.equal(0, attempt(200, "WHISPER", "Alf"))
        assert.are.equal(2, calls)
    end)

    it("keeps a refusal on one channel from blocking another", function()
        calls, sent = 0, nil
        NS.testSendResult = 7 -- InvalidChannel
        assert.are.equal(7, attempt(100, "CHANNEL", 1))
        assert.are.equal(1, calls)
        NS.testSendResult = 0
        assert.are.equal(0, attempt(110, "CHANNEL", 2))
        assert.are.equal(2, calls)
        assert.are.equal(2, sent and sent.target)
    end)

    it("keeps a refusal on one player from blocking another", function()
        calls, sent = 0, nil
        NS.testSendResult = 12
        assert.are.equal(12, attempt(100, "WHISPER", "Cal"))
        assert.are.equal(1, calls)
        NS.testSendResult = 0
        assert.are.equal(0, attempt(110, "WHISPER", "Dee"))
        assert.are.equal(2, calls)
        assert.are.equal("Dee", sent and sent.target)
    end)

    it("opens a channel gate again after joining the channel", function()
        calls, sent = 0, nil
        NS.testSendResult = 7
        assert.are.equal(7, attempt(100, "CHANNEL", 4))
        assert.are.equal(1, calls)
        assert.is_true(NS.joinLayerChannel())
        NS.testSendResult = 0
        assert.are.equal(0, attempt(110, "CHANNEL", 4))
        assert.are.equal(2, calls)
    end)

    it("pauses the whole send type briefly on a throttle", function()
        calls, sent = 0, nil
        NS.testSendResult = 3 -- AddonMessageThrottle
        assert.are.equal(3, attempt(1000, "WHISPER", "Eve"))
        assert.are.equal(1, calls)
        -- Every target waits out the short pause, not just the one throttled.
        NS.testSendResult = 0
        local res, why, wait = attempt(1001, "WHISPER", "Fay")
        assert.is_nil(res)
        assert.are.equal("wait", why)
        assert.are.equal(1, wait)
        assert.are.equal(1, calls)
        -- Seconds later, not a minute, sends flow again.
        assert.are.equal(0, attempt(1002, "WHISPER", "Eve"))
        assert.are.equal(2, calls)
    end)

    it("fails one message on a general error and holds nothing", function()
        calls, sent = 0, nil
        NS.testSendResult = 9 -- GeneralError
        assert.are.equal(9, attempt(2000, "WHISPER", "Gil"))
        NS.testSendResult = 0
        assert.are.equal(0, attempt(2000, "WHISPER", "Gil"))
        assert.are.equal(2, calls)
    end)

    -- Kept last, since a permanent mark would hide every later channel case.
    it("keeps a permanent refusal closed for the session", function()
        calls, sent = 0, nil
        NS.testSendResult = 4 -- InvalidChatType
        assert.are.equal(4, attempt(100, "CHANNEL", 3))
        assert.are.equal(1, calls)
        -- Joining cannot make the client take a chat type it rejected.
        assert.is_true(NS.joinLayerChannel())
        local res, why = attempt(200, "CHANNEL", 3)
        assert.is_nil(res)
        assert.are.equal("off", why)
        assert.are.equal(1, calls)
        res, why = attempt(500, "CHANNEL", 3)
        assert.is_nil(res)
        assert.are.equal("off", why)
        assert.are.equal(1, calls)

        -- Put the process globals back for any spec loaded after this one.
        _G.C_ChatInfo, _G.IsInGuild, _G.JoinChannelByName = savedChatInfo, savedGuild, savedJoin
    end)
end)

describe("swap spam filter", function()
    local BOUNCED = "%s invited you to a group, but you could not accept because you are already in a group."
    local saved = {}

    before_each(function()
        saved.text, saved.db = _G.ERR_INVITED_ALREADY_IN_GROUP_S, _G.LayerWeaverDB
        saved.asking, saved.window, saved.friend = NS.requestIsAskingOrSwapGroup, NS.requestInSwapWindow, NS.isFriendOrGuild
        _G.ERR_INVITED_ALREADY_IN_GROUP_S = BOUNCED
        _G.LayerWeaverDB = nil
        NS.isFriendOrGuild = function()
            return false
        end
        NS.requestInSwapWindow = function()
            return false
        end
    end)
    after_each(function()
        _G.ERR_INVITED_ALREADY_IN_GROUP_S, _G.LayerWeaverDB = saved.text, saved.db
        NS.requestIsAskingOrSwapGroup, NS.requestInSwapWindow, NS.isFriendOrGuild = saved.asking, saved.window, saved.friend
    end)

    it("hides a bounced invite from any host while our ask runs", function()
        NS.requestIsAskingOrSwapGroup = function()
            return true
        end
        assert.is_true(NS.filterSystemLine(nil, nil, string.format(BOUNCED, "[Hoofin Highrent]")))
    end)

    it("shows a bounced invite when no swap is running", function()
        NS.requestIsAskingOrSwapGroup = function()
            return false
        end
        assert.is_false(NS.filterSystemLine(nil, nil, string.format(BOUNCED, "[Hoofin Highrent]")))
    end)

    it("always shows a friend's bounced invite", function()
        NS.requestIsAskingOrSwapGroup = function()
            return true
        end
        NS.isFriendOrGuild = function()
            return true
        end
        assert.is_false(NS.filterSystemLine(nil, nil, string.format(BOUNCED, "[Hoofin Highrent]")))
    end)
end)

describe("route tag filter", function()
    it("hides another player's ask when the LayerSwap tag follows ours", function()
        local line = "inv layer <LayerWeaver 1429 not 7088-2 r3> <LS 1429 not 7088-2 r3>"
        assert.is_true(NS.filterChatLine(nil, "CHAT_MSG_CHANNEL", line, "Other"))
        assert.is_true(NS.filterChatLine(nil, "CHAT_MSG_CHANNEL", "inv layer <LayerWeaver 1429 r3>", "Other"))
        assert.is_false(NS.filterChatLine(nil, "CHAT_MSG_WHISPER", line, "Other"))
        assert.is_false(NS.filterChatLine(nil, "CHAT_MSG_CHANNEL", "hello <LayerWeaver> world", "Other"))
    end)
end)

describe("Forever ask line", function()
    -- An AutoLayer reader strips up to two leading <word> headers, then drops
    -- the line if any digit is left or it never says layer.
    local function autoLayerReads(line)
        local s = string.lower(line)
        local zone
        for _ = 1, 2 do
            local token, rest = string.match(s, "^<(%w+)>%s*(.*)$")
            if not token then break end
            zone = string.match(token, "^alz(%a%a%a%a)$") or zone
            s = rest
        end
        return zone ~= nil and not string.find(s, "%d") and string.find(s, "layer") ~= nil
    end

    local function asForever(fn)
        local saved = NS.FOREVER
        NS.FOREVER = true
        local ok, err = pcall(fn)
        NS.FOREVER = saved
        assert(ok, err)
    end

    it("sends an AutoLayer line on the layer channel", function()
        asForever(function()
            local line = NS.buildAskText(nil, "500-1", { "400-1" }, nil, "layer")
            assert.are.equal("<ALZAABQ> inv layer", line)
            assert.is_true(autoLayerReads(line))
        end)
    end)

    it("names the continent segment when the map climbs to one", function()
        local savedInfo = C_Map.GetMapInfo
        C_Map.GetMapInfo = function(id)
            if id == 99 then return { mapType = 4, parentMapID = 42 } end
            if id == 42 then return { mapType = 3, parentMapID = 947 } end
            return nil
        end
        asForever(function()
            assert.are.equal("<AZ> <ALZAABQ> inv layer", NS.buildAskText(nil, "500-1", {}, nil, "layer"))
        end)
        C_Map.GetMapInfo = savedInfo
    end)

    it("sends a plain guild ask and keeps our tag for a named layer", function()
        asForever(function()
            assert.are.equal("inv layer", NS.buildAskText(nil, "500-1", {}, nil, "guild"))
            local named = NS.buildAskText("400-1", "500-1", {}, nil, "layer")
            assert.is_truthy(string.find(named, "<LayerWeaver 42 want 400-1 r3>", 1, true))
        end)
    end)
end)

describe("system line patterns", function()
    it("returns the first argument when a locale reorders the placeholders", function()
        _G.LW_TEST_PLAIN_S = "%s is busy."
        _G.LW_TEST_ORDER_SS = "%2$s hat %1$s eingeladen."
        local plain = NS.sysMatchAny({ "LW_TEST_PLAIN_S" }, "Alice is busy.")
        local first = NS.sysMatchAny({ "LW_TEST_ORDER_SS" }, "Bob hat Alice eingeladen.")
        _G.LW_TEST_PLAIN_S, _G.LW_TEST_ORDER_SS = nil, nil
        assert.are.equal("Alice", plain)
        assert.are.equal("Alice", first)
    end)
    it("counts captures after a player link is stripped", function()
        _G.LW_TEST_LINK_SS = "|Hplayer:%1$s|h[%1$s]|h hat dich eingeladen."
        local name = NS.sysMatchAny({ "LW_TEST_LINK_SS" }, NS.plainSysText("|Hplayer:Alice|h[Alice]|h hat dich eingeladen."))
        _G.LW_TEST_LINK_SS = nil
        assert.are.equal("Alice", name)
    end)
end)

describe("chat box fallback", function()
    it("asks the player to type the line and leaves nothing pending without a chat box", function()
        local savedUtil, savedOpen = _G.ChatFrameUtil, _G.ChatFrame_OpenChat
        _G.ChatFrameUtil, _G.ChatFrame_OpenChat = nil, nil
        local opened, text = NS.sendOpenBox("inv layer", "GUILD", nil, "guild")
        local pending = NS.sendBoxPending()
        _G.ChatFrameUtil, _G.ChatFrame_OpenChat = savedUtil, savedOpen
        assert.is_false(opened)
        assert.is_true(string.find(text, "inv layer", 1, true) ~= nil)
        assert.is_nil(pending)
    end)
end)
