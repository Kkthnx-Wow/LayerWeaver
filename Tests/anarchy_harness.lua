-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Loads the real Core files against stub APIs and checks our LayerAnarchy
-- channel names and wire replies against what its hosts and askers expect.

io.stdout:setvbuf("no")
local TOC = tonumber(os.getenv("TOC") or "11509")
local scriptDir = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]+$") or "."
local ROOT = scriptDir:gsub("[/\\]?Tests$", "")
if ROOT == "" then ROOT = "." end
ROOT = ROOT .. "/"

local now = 1000
local serverNow = 1735800000
local frames = {}
local timers = {}
local sends = {}
local invites = {}
local joins = {}
local leaves = {}
local channelIds = {}
local nextChannel = 10
local filters, prefixes, removedChannels = {}, {}, {}
local realmName = "Area 52"
local faction = "Horde"
local zoneId = 42
local calendar = { monthDay = 2, month = 12, year = 2026, hour = 12, minute = 0 }
local layerNow = "111-1"
local inInstance = nil
local talk = true

local checks, failures = 0, 0
local function check(name, cond, detail)
    checks = checks + 1
    if not cond then
        failures = failures + 1
        print("FAIL " .. name .. (detail and (" :: " .. tostring(detail)) or ""))
    end
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local function fire(event, ...)
    if event == "CHAT_MSG_ADDON" then
        local prefix = ...
        if type(prefix) ~= "string" or not prefixes[prefix] then return end
    end
    local args = pack(...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.script then f.script(f.frame, event, unpack(args, 1, args.n)) end
    end
end

local function advance(sec)
    local target = now + sec
    while true do
        local at, index
        for i, t in ipairs(timers) do
            if not at or t.at < at then
                at, index = t.at, i
            end
        end
        if not at or at > target then break end
        now = at
        local timer = table.remove(timers, index)
        timer.fn()
    end
    now = target
end

-- Stubs
function GetBuildInfo()
    return "1.15.9", "71139", "Dec 2 2026", TOC
end
function GetTime()
    return now
end
function time()
    return math.floor(now)
end
function GetServerTime()
    return serverNow
end
function date(fmt)
    return "00:00:00"
end

function strsplit(delim, str)
    local out = {}
    for part in string.gmatch(str, "([^" .. delim .. "]+)") do
        out[#out + 1] = part
    end
    return unpack(out)
end
function GetLocale()
    return "enUS"
end
function GetRealmName()
    return realmName
end
function GetNormalizedRealmName()
    return realmName
end

function UnitFactionGroup()
    return faction
end
function GetZoneText()
    return "Felwood"
end
function GetRealZoneText()
    return "Felwood"
end
function UnitName(unit)
    if unit ~= "player" then return nil end
    if TOC >= 16000 then return "Bram" end
    return "Bram", "Realm"
end
function UnitExists()
    return false
end
function IsInGroup()
    return false
end
function IsInRaid()
    return false
end
function UnitIsGroupLeader()
    return false
end
function GetNumGroupMembers()
    return 0
end
function IsInGuild()
    return true
end
function IsInInstance()
    return inInstance
end
function UnitIsDeadOrGhost()
    return false
end
function InCombatLockdown()
    return false
end
function UnitOnTaxi()
    return false
end
function UnitGUID()
    return nil
end
function issecretvalue()
    return false
end

C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix)
        if type(prefix) == "string" then prefixes[prefix] = true end
        return true
    end,
    SendAddonMessage = function(prefix, text, kind, target)
        sends[#sends + 1] = { prefix = prefix, text = text, kind = kind, target = target }
        return 0
    end,
    AreOutgoingAddonChatMessagesRestricted = function()
        return TOC >= 16000
    end,
    GetGeneralChannelLocalID = function()
        return 1
    end,
    GetChannelInfoFromIdentifier = function()
        return nil
    end,
    GetChannelRosterInfo = function()
        return nil
    end,
    InChatMessagingLockdown = function()
        return false
    end,
    GetNumActiveChannels = function()
        return 0
    end,
}
function RegisterAddonMessagePrefix(prefix)
    if type(prefix) == "string" then prefixes[prefix] = true end
    return true
end

local addonLoaded = {}
C_AddOns = {
    IsAddOnLoaded = function(name)
        return addonLoaded[name] == true
    end,
}
C_DateAndTime = {
    GetCurrentCalendarTime = function()
        return calendar
    end,
}
C_Timer = {
    After = function(sec, fn)
        timers[#timers + 1] = { at = now + (sec or 0), fn = fn }
    end,
}

-- CVars the forced nameplate read saves and restores.
local cvars = {}
C_CVar = {
    GetCVar = function(name)
        return cvars[name]
    end,
    SetCVar = function(name, value)
        cvars[name] = value
        return true
    end,
}

C_Map = {
    GetBestMapForUnit = function()
        return zoneId
    end,
    GetMapInfo = function(id)
        if id == zoneId then return { mapType = 3, parentMapID = 0, name = "Felwood" } end
    end,
    GetMapWorldSize = function()
        return 1000, 1000
    end,
    GetPlayerMapPosition = function()
        return { x = 0.5, y = 0.5 }
    end,
}

local declinedInvites = 0
C_PartyInfo = {
    LeaveParty = function() end,
    InviteUnit = function(name)
        invites[#invites + 1] = name
        return true
    end,
    UninviteUnit = function()
        return true
    end,
    DeclineInvite = function()
        declinedInvites = declinedInvites + 1
    end,
    GetLootMethod = function()
        return 3
    end,
}
function InviteUnit(name)
    invites[#invites + 1] = name
    return true
end
function LeaveParty() end
function DeclineGroup()
    declinedInvites = declinedInvites + 1
end
local acceptedInvites = 0
function AcceptGroup()
    acceptedInvites = acceptedInvites + 1
end
function GetLootMethod()
    return "group"
end
function SetLootMethod() end
function SetSelectedDisplayChannel() end
function GetNumDisplayChannels()
    return 0
end
function GetChannelDisplayInfo()
    return nil
end
function GetChannelName(name)
    return channelIds[name] or 0
end
function GetChannelList()
    return
end
function JoinTemporaryChannel(name, pw)
    joins[#joins + 1] = { name = name, pw = pw }
    if not channelIds[name] then
        channelIds[name] = nextChannel
        nextChannel = nextChannel + 1
    end
end
function LeaveChannelByName(name)
    leaves[#leaves + 1] = name
    channelIds[name] = nil
end
Constants = { ChatFrameConstants = { MaxChatWindows = 10 } }

C_FriendList = {
    SendWho = function() end,
    SetWhoToUi = function() end,
    GetNumWhoResults = function()
        return 0
    end,
    GetWhoInfo = function()
        return nil
    end,
    IsFriend = function()
        return false
    end,
    GetFriendInfo = function()
        return nil
    end,
}

EventRegistry = { RegisterCallback = function() end }

ChatFrameUtil = {
    AddMessageEventFilter = function(ev, fn)
        filters[ev] = fn
    end,
    GetActiveWindow = function()
        return nil
    end,
    OpenChat = function() end,
    ChooseBoxForSend = function()
        return nil
    end,
}
function ChatFrame_AddMessageEventFilter(ev, fn)
    filters[ev] = fn
end
function ChatFrame_OpenChat() end
for i = 1, 10 do
    local list = {}
    _G["ChatFrame" .. i] = {
        channelList = list,
        RemoveChannel = function(self, name)
            removedChannels[#removedChannels + 1] = name
            for k, v in pairs(self.channelList) do
                if v == name then self.channelList[k] = nil end
            end
        end,
    }
end
UISpecialFrames = {}

function CreateFrame(kind, name, parent, template)
    local frame = { events = {}, script = nil }
    if name then _G[name] = frame end
    frames[#frames + 1] = frame
    return {
        frame = frame,
        RegisterEvent = function(_, ev)
            frame.events[ev] = true
        end,
        UnregisterEvent = function(_, ev)
            frame.events[ev] = nil
        end,
        SetScript = function(_, kind, fn)
            frame.script = fn
        end,
        IsEventRegistered = function(_, ev)
            return frame.events[ev] == true
        end,
        Show = function() end,
        Hide = function() end,
        IsShown = function()
            return true
        end,
        SetSize = function() end,
        SetPoint = function() end,
        CreateFontString = function()
            return { SetText = function() end }
        end,
    }
end

SlashCmdList = {}
function ChatFrame_OpenChat() end

-- Load the addon
local NS = {}
local function loadFile(name)
    local chunk, err = loadfile(ROOT .. name)
    if not chunk then error(err) end
    chunk("LayerWeaver", NS)
end

loadFile("Locales/Locale.lua")
loadFile("Core/Util.lua")
loadFile("Core/Settings.lua")
loadFile("Core/Cap.lua")
loadFile("Core/Layer.lua")
loadFile("Core/Send.lua")
loadFile("Core/ChatFilter.lua")
loadFile("Core/Compat.lua")
loadFile("Core/Host.lua")
loadFile("Core/Request.lua")
loadFile("Core/Who.lua")
loadFile("Core/AnarchyChannels.lua")
loadFile("Core/Anarchy.lua")
loadFile("Core/AskMatch.lua")
loadFile("Core/Events.lua")

-- Fixed layer and zone for the wire tests. Detection checks use the real one.
local realLayerCurrent = NS.layerCurrent
NS.layerCurrent = function()
    return layerNow
end
NS.playerZoneId = function()
    return zoneId
end
NS.playerZoneName = function()
    return "Felwood"
end
NS.inInstance = function()
    return inInstance
end

fire("ADDON_LOADED", "LayerWeaver")
fire("PLAYER_LOGIN")
advance(2)

-- Channel names match LayerAnarchy's functions exactly
local ALPHA, MOD = "bcdfghjkmnpqrstvwxz23456789", 2147483629
local TAG, SALT, NAME_LEN, PW_LEN = "Vn", 52817, 6, 8
local CODE_PRIME, SALT_PRIME, PW_PRIME, HASH_MUL = 7919, 97, 104729, 31
local HORDE, ALLIANCE, NEUTRAL = 1, 2, 3

local function mix(h, n)
    return (h * HASH_MUL + n) % MOD
end
local function code(seed, len)
    local h, out = seed, {}
    for i = 1, len do
        h = mix(mix(h, i), CODE_PRIME)
        out[i] = ALPHA:sub(h % #ALPHA + 1, h % #ALPHA + 1)
    end
    return table.concat(out)
end
local function derive(slot, hour, side)
    local salt = SALT + slot
    local s = mix(mix(mix(salt, hour), salt % SALT_PRIME), side)
    return TAG .. code(s, NAME_LEN), code(mix(s, PW_PRIME), PW_LEN)
end

local function adlerHex(text)
    local a, b = 1, 0
    for i = 1, #text do
        a = (a + text:byte(i)) % 65521
        b = (b + a) % 65521
    end
    return ("%04x%04x"):format(b, a)
end

local function referenceNames()
    local out = {}
    local hour = math.floor(serverNow / 3600)
    local side = (faction == "Horde" and HORDE) or (faction == "Alliance" and ALLIANCE) or NEUTRAL
    local name, pw = derive(0, hour, side)
    out[1] = { name = name, pw = pw, kind = "void" }
    local d, m, y = calendar.monthDay, calendar.month, calendar.year
    local days = {
        ("%02d-%02d-%04d"):format(d, m, y),
        ("%04d-%02d-%02d"):format(y, m, d),
        ("%02d-%02d-%04d"):format(m, d, y),
    }
    out[#out + 1] = { name = "layer", kind = "auto" }
    for i = 1, 3 do
        out[#out + 1] = { name = "layer" .. adlerHex(realmName .. "-" .. days[i]), kind = "auto" }
    end
    return out
end

local combos = 0
for _, hourOffset in ipairs({ 0, 1, 7, 23, 1000 }) do
    for _, side in ipairs({ "Horde", "Alliance", "Neutral" }) do
        for _, realm in ipairs({ "Area 52", "Wyrmrest Accord" }) do
            serverNow = 1735800000 + hourOffset * 3600 + 1234
            faction = (side ~= "Neutral") and side or nil
            realmName = realm
            calendar = { monthDay = (hourOffset % 27) + 1, month = (hourOffset % 11) + 1, year = 2026 }
            local got = NS.anarchyNames()
            local want = referenceNames()
            combos = combos + 1
            check("names count " .. combos, #got == 5, #got)
            for i = 1, 4 do
                check("void name " .. combos, got[1].name == want[1].name, got[1].name .. " ~= " .. want[1].name)
                check("void pw " .. combos, got[1].pw == want[1].pw, got[1].pw .. " ~= " .. want[1].pw)
                check("auto name " .. combos .. " #" .. i, got[i].name == want[i].name, got[i].name .. " ~= " .. want[i].name)
            end
        end
    end
end
check("combos ran", combos == 30, combos)

serverNow = 1735800000
faction, realmName = "Horde", "Area 52"
calendar = { monthDay = 2, month = 12, year = 2026 }

-- Channels are joined, hidden from chat, and left when hosting stops
check("joined five channels", #joins == 5, #joins)

local hostHi
for _, s in ipairs(sends) do
    if s.kind == "GUILD" and type(s.text) == "string" and s.text:find("^HI|42|%d+|1|") then hostHi = s end
end
check("host guild HI sent", hostHi ~= nil, hostHi and hostHi.text)
for _, j in ipairs(joins) do
    local hidden = false
    local name = j.name
    local frame1 = _G.ChatFrame1
    for _, listed in pairs(frame1.channelList) do
        if listed == name then hidden = true end
    end
    check("channel hidden " .. name, not hidden)
    local hide = NS.filterChatLine(nil, "CHAT_MSG_CHANNEL", "x", "a", nil, nil, nil, nil, nil, nil, name)
    if name == "layer" then
        check("bare layer chat visible", hide == false)
    else
        check("filter hides " .. name, hide == true)
    end
end
check("filter keeps other", NS.filterChatLine(nil, "CHAT_MSG_CHANNEL", "x", "a", nil, nil, nil, nil, nil, nil, "General") == false)
local noticeFilter = filters["CHAT_MSG_CHANNEL_NOTICE"]
check("notice filter installed", type(noticeFilter) == "function")
if noticeFilter then
    check("notice hidden", noticeFilter(nil, "CHAT_MSG_CHANNEL_NOTICE", "JOIN", nil, nil, nil, nil, nil, nil, 5, joins[1].name) == true)
    check("notice kept", noticeFilter(nil, "CHAT_MSG_CHANNEL_NOTICE", "JOIN", nil, nil, nil, nil, nil, nil, 5, "General") == false)
end

-- FLH
local function lastSend(prefix)
    for i = #sends, 1, -1 do
        if sends[i].prefix == prefix then return sends[i] end
    end
end

local function startsWith(text, want)
    return type(text) == "string" and string.sub(text, 1, #want) == want
end

local token = NS.anarchyToken()
check("token range", token >= 100000 and token <= 999999, token)

sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LQ|9001|42|*|555555|555555|LANG=en", "WHISPER", "Bryn")
local offer = lastSend("FLHNET2")
check("LQ gets LO", offer and startsWith(offer.text, "LO|9001|42|" .. token .. "|"), offer and offer.text)
check("LO language", offer and offer.text:find("|LANG=en$") ~= nil, offer and offer.text)

sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "FLHNET2", "DR|9002|42|" .. token .. "|555555|", "WHISPER", "Bryn")
local lw, li
for _, s in ipairs(sends) do
    if s.text == "LW|9002" then lw = s end
    if s.text == "LI|9002" then li = s end
end
check("DR gets LW", lw ~= nil)
check("DR gets LI after invite", li ~= nil)
check("DR invites", #invites == 1 and invites[1] == "Bryn", invites[1])
advance(61)

sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "FLHNET2", "DR|9003|42|555555|555555|", "WHISPER", "Cara")
local ln = lastSend("FLHNET2")
check("wrong token refused", ln and ln.text == "LN|9003|layer changed", ln and ln.text)
check("wrong token no invite", #invites == 0)

sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LQ|9004|42|*|555555|555555|LANG=en", "WHISPER", "Dana")
fire("CHAT_MSG_ADDON", "FLHNET2", "LR|9004|42|" .. token .. "|0.1.3", "WHISPER", "Dana")
advance(1.5)
local lrLi = false
for _, s in ipairs(sends) do
    if s.text == "LI|9004" then lrLi = true end
end
check("LR accepted", lrLi and #invites == 1 and invites[1] == "Dana", #invites)
advance(61)

sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "WP|321|Area52|0.1.3|42|555555|0", "WHISPER", "Ed")
local wr = lastSend("FLHNET2")
check("WP gets WR", wr and startsWith(wr.text, "WR|321|Area52|0.1.3|42|" .. token .. "|1|"), wr and wr.text)

sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "CQ|654|42|0.1.3", "WHISPER", "Finn")
local ca = lastSend("FLHNET2")
check("CQ gets CA", ca and startsWith(ca.text, "CA|654|42|" .. token .. "|1|0.1.3|"), ca and ca.text)

-- FLH broadcasts its asks on a channel too. The offer still goes by whisper.
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LQ|9010|42|*|555555|555555|LANG=en", "CHANNEL", "Ola")
local chOffer = lastSend("FLHNET2")
check("channel LQ gets LO", chOffer and chOffer.kind == "WHISPER" and startsWith(chOffer.text, "LO|9010|42|"), chOffer and chOffer.text)
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LO|9011|42|555555|0|0|ACT=0|LANG=en", "CHANNEL", "Ola")
check("channel LO ignored", #sends == 0)

-- DISCOVER is answered once per gap per sender.
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "DISCOVER|42|555555", "GUILD", "Pia")
fire("CHAT_MSG_ADDON", "FLHNET2", "DISCOVER|42|555555", "WHISPER", "Pia")
fire("CHAT_MSG_ADDON", "FLHNET2", "DISCOVER|42|555555", "WHISPER", "Pia")
local pCount = 0
for _, s in ipairs(sends) do
    if startsWith(s.text, "P|42|") then pCount = pCount + 1 end
end
check("DISCOVER answered once", pCount == 1, pCount)

-- ZI is a direct ask with DR's fields.
sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "FLHNET2", "ZI|9012|42|" .. token .. "|555555|", "WHISPER", "Quin")
local ziLw
for _, s in ipairs(sends) do
    if s.text == "LW|9012" then ziLw = s end
end
check("ZI gets LW", ziLw ~= nil)
advance(61)

-- VoidNet
sends = {}
fire("CHAT_MSG_ADDON", "VLAYER", "Q:1:1:42:123456:Bryn", "WHISPER", "Bryn")
local answer = lastSend("VLAYER")
check("Q gets A", answer and answer.text == "A:1:42:" .. token .. "-0:1", answer and answer.text)

sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "VLAYER", "HR:1:42:" .. token .. "-0:888", "WHISPER", "Gwen")
local ha, hp
for _, s in ipairs(sends) do
    if s.text == "HA:1:888:ok" then ha = s end
    if s.text == "HP:1:888:" .. token .. "-0" then hp = s end
end
check("HR gets HA ok", ha ~= nil)
check("HR gets HP", hp ~= nil)
advance(1.5)
check("HR invites", #invites == 1 and invites[1] == "Gwen", invites[1])
advance(61)

sends = {}
fire("CHAT_MSG_ADDON", "VLAYER", "HR:1:42:777777-0:889", "WHISPER", "Hana")
local no = lastSend("VLAYER")
check("HR wrong pair refused", no and no.text == "HA:1:889:no:layer", no and no.text)

sends = {}
fire("CHAT_MSG_ADDON", "VOIDNET", "O:5", "WHISPER", "Ivo")
local pong = lastSend("VOIDNET")
check("ping answered", pong and pong.text == "o")
sends = {}
fire("CHAT_MSG_ADDON", "VOIDNET", "o", "WHISPER", "Jon")
check("pong not answered", #sends == 0)

-- AutoLayer channel and guild asks
local autoBase
for _, j in ipairs(joins) do
    if j.name:find("^layer") then
        autoBase = j.name
        break
    end
end
check("auto channel joined", autoBase ~= nil)

sends, invites = {}, {}
fire("CHAT_MSG_CHANNEL", "<AZ> <ALZaabq> inv layer", "Cara", nil, nil, nil, nil, nil, autoBase, nil, nil, nil)
advance(1.5)
check("channel ask invites", #invites == 1 and invites[1] == "Cara", invites[1])
advance(61)

sends, invites = {}, {}
fire("CHAT_MSG_CHANNEL", "<AZ> <ALZaabr> inv layer", "Dora", nil, nil, nil, nil, nil, autoBase, nil, nil, nil)
check("wrong zone no invite", #invites == 0, invites[1])

sends, invites = {}, {}
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> inv layer", "Erik")
advance(1.5)
check("guild ask invites", #invites == 1 and invites[1] == "Erik", invites[1])
advance(61)

sends, invites = {}, {}
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabr> inv layer", "Fred")
check("guild wrong zone no invite", #invites == 0, invites[1])

sends, invites = {}, {}
fire("CHAT_MSG_GUILD", "inv layer <LayerWeaver 42 not 111-1 r3>", "Gina")
check("our own ask not doubled", #invites == 0, invites[1])

-- The player's own ask words, blocked words and blacklist. The Forever
-- invite budget is spent by now, and these checks are about who is asked.
advance(5)
local realCanInvite = NS.hostCanInvite
NS.hostCanInvite = function()
    return true
end
NS.listAdd("ask", "lyr")
NS.listAdd("block", "boost")
NS.listAdd("block", "carry run")
NS.listAdd("player", "Jill")
sends, invites = {}, {}
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> lyr", "Hank")
advance(1.5)
check("own ask word invites", #invites == 1 and invites[1] == "Hank", invites[1])
advance(61)
sends, invites = {}, {}
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> inv layer boost", "Ivan")
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> inv layer carry run", "Ivan")
advance(1.5)
check("own blocked word and phrase drop the ask", #invites == 0, invites[1])
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> inv layer", "Jill")
advance(1.5)
check("blacklisted asker not invited", #invites == 0, invites[1])
local cyrillicWord = "\209\129\208\187\208\190\208\185"
NS.listAdd("ask", cyrillicWord)
fire("CHAT_MSG_GUILD", "<AZ> <ALZaabq> " .. cyrillicWord .. " pls", "Olga")
advance(1.5)
check("a non-Latin ask word invites", #invites == 1 and invites[1] == "Olga", invites[1])
advance(61)
NS.listDel("ask", cyrillicWord)
NS.listDel("ask", "lyr")
NS.listDel("block", "boost")
NS.listDel("block", "carry run")
NS.listDel("player", "Jill")

-- Guild-only hosting answers guildmates alone
-- The roster is empty until the server sends it, and an empty read must
-- not hold for the cache minute.
local guildRoster = {}
function GetNumGuildMembers()
    return #guildRoster
end
function GetGuildRosterInfo(i)
    return guildRoster[i]
end
LayerWeaverDB.hostGuildOnly = true
sends, invites = {}, {}
fire("CHAT_MSG_CHANNEL", "<AZ> <ALZaabq> inv layer", "Mike", nil, nil, nil, nil, nil, autoBase, nil, nil, nil)
advance(1.5)
check("guild-only skips a stranger", #invites == 0, invites[1])
guildRoster[1] = "Lars-Realm"
fire("CHAT_MSG_CHANNEL", "<AZ> <ALZaabq> inv layer", "Lars", nil, nil, nil, nil, nil, autoBase, nil, nil, nil)
advance(1.5)
check("guild-only invites a guildmate", #invites == 1 and invites[1] == "Lars", invites[1])
advance(61)
LayerWeaverDB.hostGuildOnly = nil
GetNumGuildMembers, GetGuildRosterInfo = nil, nil
NS.hostCanInvite = realCanInvite

-- Host off leaves the channels and the networks refuse
NS.hostSetHosting(false)
advance(1)
check("channels left", #leaves == 5, #leaves)
check("the host state reads off", NS.hostState() == "off", NS.hostState())
check("channel table empty", next(NS.anarchyChannels) == nil)

sends, invites = {}, {}
fire("CHAT_MSG_ADDON", "FLHNET2", "DR|9100|42|" .. token .. "|555555|", "WHISPER", "Hugo")
local off = lastSend("FLHNET2")
check("host off refuses", off and off.text == "LN|9100|hosting disabled", off and off.text)
check("host off no invite", #invites == 0)

-- Setting off and LayerAnarchy loaded
LayerWeaverDB.interopAnarchy = false
NS.anarchySync()
advance(1)
check("setting off not active", next(NS.anarchyChannels) == nil)
LayerWeaverDB.interopAnarchy = true
NS.hostSetHosting(true)
advance(2)
check("setting back on joins", #joins == 10, #joins)

-- Cached names, memoised zone codes and the LayerAnarchy gate
local firstNames = NS.anarchyNames()
check("names cached", NS.anarchyNames() == firstNames)
local firstName = firstNames[1] and firstNames[1].name
serverNow = serverNow + 3600
local nextNames = NS.anarchyNames()
check("names change at the hour", nextNames ~= firstNames and nextNames[1].name ~= firstName, nextNames[1] and nextNames[1].name)
serverNow = serverNow - 3600

local dayBefore = calendar.monthDay
calendar.monthDay = dayBefore + 1
local dayNames = NS.anarchyNames()
check("names change with the local day", dayNames ~= nextNames)
calendar.monthDay = dayBefore

-- A recorded channel still joined at load is ours only after a reload.
do
    local function adoptAs(reload)
        LayerWeaverDB.interopAnarchy = false
        NS.anarchySync()
        check("interop off drops the channel records", LayerWeaverDB.anarchyChannels == nil)
        local name = NS.anarchyNames()[1].name
        channelIds[name] = 77
        LayerWeaverDB.anarchyChannels = { [name] = true }
        LayerWeaverDB.interopAnarchy = true
        NS.anarchySync()
        local entry = NS.anarchyChannels[name]
        check("an adopted channel is read-only before the world loads", entry and entry.owned == false)
        NS.anarchyOnEnterWorld(reload)
        return name, entry
    end
    local name, entry = adoptAs(false)
    check("after a login the channel stays the player's", entry.owned == false)
    check("after a login its record is dropped", not (LayerWeaverDB.anarchyChannels and LayerWeaverDB.anarchyChannels[name]))
    name, entry = adoptAs(true)
    check("after a reload the channel is ours again", entry.owned == true)
    check("after a reload its record is kept", LayerWeaverDB.anarchyChannels and LayerWeaverDB.anarchyChannels[name] == true)
    advance(2)
end

check("zone code memo", NS.anarchyZoneCode("aabq") == 42)
check("zone code memo again", NS.anarchyZoneCode("aabq") == 42)
check("zone code memo rejects", NS.anarchyZoneCode("aa5z") == nil)

addonLoaded.LayerAnarchy = true
check("anarchyOn notices LayerAnarchy", NS.anarchyOn() == false)
addonLoaded.LayerAnarchy = nil
check("anarchyOn without it", NS.anarchyOn() == true)

sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LQ|9006|43|*|" .. token .. "|" .. token .. "|LANG=en", "WHISPER", "Hana")
check("LQ in another zone no LO", #sends == 0, sends[1] and sends[1].text)

-- Guest asks over FLH and VoidNet
NS.hostSetHosting(false)
advance(1)
-- The player's own "layer" entry plus the protocol channels, so hiding shows.
_G.ChatFrame1.channelList[1] = "layer"
do
    local names, slot = NS.anarchyNames(), 2
    for i = 1, #names do
        if names[i].name ~= "layer" then
            _G.ChatFrame1.channelList[slot] = names[i].name
            slot = slot + 1
        end
    end
end
removedChannels = {}
local fakeSwap = { where = "direct", from = "111-1", want = nil, at = now }
local stateFn = NS.requestSwapState
NS.requestSwapState = function()
    return fakeSwap
end

sends = {}
NS.anarchyAskStarted(fakeSwap)
advance(3)
check("guest joins the channels", channelIds["layer"] ~= nil)
check("day channel hidden on join", #removedChannels > 0 and _G.ChatFrame1.channelList[2] == nil)
check("bare layer not removed from chat", _G.ChatFrame1.channelList[1] == "layer")
do
    local hidBare = false
    for _, name in ipairs(removedChannels) do
        if name == "layer" then hidBare = true end
    end
    check("bare layer never hidden", not hidBare)
end
local lq
for _, s in ipairs(sends) do
    if s.prefix == "FLHNET2" and s.kind == "CHANNEL" and type(s.text) == "string" and s.text:find("^LQ|") then
        lq = s
        break
    end
end
check("guest FLH LQ sent", lq ~= nil, lq and lq.text)
local guestId = lq and lq.text:match("^LQ|(%d+)|")

sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LO|" .. tostring(guestId) .. "|42|707070|0|0|ACT=0|LANG=en", "WHISPER", "HostA")
local lr
for _, s in ipairs(sends) do
    if s.prefix == "FLHNET2" and type(s.text) == "string" and s.text:find("^LR|") then lr = s end
end
check("guest FLH LR sent", lr ~= nil and lr.target == "HostA" and lr.text == "LR|" .. tostring(guestId) .. "|42|707070|0.1.3", lr and lr.text)

local n = #sends
fire("CHAT_MSG_ADDON", "FLHNET2", "LO|" .. tostring(guestId) .. "|42|808080|0|0|ACT=0|LANG=en", "WHISPER", "HostB")
local second = false
for i = n + 1, #sends do
    if sends[i].text and sends[i].text:find("^LR|") then second = true end
end
check("guest accepts one host", not second)
fire("CHAT_MSG_ADDON", "FLHNET2", "LI|" .. tostring(guestId), "WHISPER", "HostA")
advance(36)
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "LO|" .. tostring(guestId) .. "|42|919191|0|0|ACT=0|LANG=en", "WHISPER", "HostC")
local lr2
for _, s in ipairs(sends) do
    if s.prefix == "FLHNET2" and type(s.text) == "string" and s.text:find("^LR|") then lr2 = s end
end
check("guest replaces a silent host", lr2 ~= nil and lr2.target == "HostC", lr2 and lr2.text)

NS.anarchyAskStopped()
advance(1)
check("guest leaves its own channels", channelIds["layer"] == nil)

-- A channel the player already had must not be claimed or left by a guest ask.
JoinTemporaryChannel("layer")
local priorId = channelIds["layer"]
local priorLeaves = #leaves
NS.anarchyAskStarted(fakeSwap)
advance(3)
NS.anarchyAskStopped()
advance(1)
check("pre-existing layer kept", channelIds["layer"] == priorId)
do
    local leftLayer = false
    for i = priorLeaves + 1, #leaves do
        if leaves[i] == "layer" then leftLayer = true end
    end
    check("pre-existing layer not left", not leftLayer)
end
LeaveChannelByName("layer")

NS.anarchyAskStarted({ where = "direct", want = "222-2", from = "111-1", at = now })
check("guest skips a specific layer", channelIds["layer"] == nil)

sends = {}
NS.anarchyAskStarted(fakeSwap)
advance(3)
NS.anarchyAskName("HostV")
local q
for _, s in ipairs(sends) do
    if s.prefix == "VLAYER" and type(s.text) == "string" and s.text:find("^Q:1:1:") then
        q = s
        break
    end
end
check("guest VoidNet Q sent", q ~= nil, q and q.text)
local qNonce = q and q.text:match("^Q:1:1:%d+:(%d+):")
fire("CHAT_MSG_ADDON", "VLAYER", "A:1:42:909090-0:1", "WHISPER", "HostV")
local hr
for _, s in ipairs(sends) do
    if s.prefix == "VLAYER" and type(s.text) == "string" and s.text:find("^HR:1:42:909090%-0:") then hr = s end
end
check("guest VoidNet HR sent", hr ~= nil and hr.target == "HostV", hr and hr.text)
fire("CHAT_MSG_ADDON", "VLAYER", "HA:1:" .. tostring(qNonce) .. ":ok", "WHISPER", "HostV")

NS.anarchyAskStopped()
advance(1)

-- Their hosts announce in guild with an addon message (chat type GUILD).
sends = {}
NS.anarchyAskStarted(fakeSwap)
advance(3)
local probe = false
for _, s in ipairs(sends) do
    if s.kind == "GUILD" and type(s.text) == "string" and s.text:find("^HI|42|%d+|0|") then probe = true end
end
check("guest guild HI probe sent", probe)
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "HI|42|525252|1|0.1.3|Realm|", "GUILD", "Bram")
check("guest ignores its own HI", #sends == 0, #sends > 0 and sends[1].text)
fire("CHAT_MSG_ADDON", "FLHNET2", "HI|42|535353|0|0.1.3|Realm|", "GUILD", "GuestOnly")
check("guest ignores non-host HI", #sends == 0)
fire("CHAT_MSG_ADDON", "FLHNET2", "HI|42|515151|1|0.1.3|Realm|", "GUILD", "HostG")
local dr
for _, s in ipairs(sends) do
    if s.prefix == "FLHNET2" and type(s.text) == "string" and s.text:find("^DR|") then dr = s end
end
check("guest guild HI DR sent", dr ~= nil and dr.target == "HostG", dr and dr.text)
NS.anarchyAskStopped()
advance(1)

-- An HI heard while idle is kept for the next ask, since HI is rate-limited.
sends = {}
fire("CHAT_MSG_ADDON", "FLHNET2", "HI|42|616161|1|0.1.3|Realm|", "GUILD", "HostD")
check("idle guild HI cached", #sends == 0)
sends = {}
NS.anarchyAskStarted(fakeSwap)
advance(1)
local dr2
for _, s in ipairs(sends) do
    if s.prefix == "FLHNET2" and type(s.text) == "string" and s.text:find("^DR|") then dr2 = s end
end
check("cached guild host asked", dr2 ~= nil and dr2.target == "HostD", dr2 and dr2.text)
NS.anarchyAskStopped()
advance(1)
NS.requestSwapState = stateFn
check("guest channels left at the end", channelIds["layer"] == nil)

-- Login detection with the NWB fallback and the forced nameplate read
-- With no layer read, Classic shows NWB's number. Forever has no NWB.
NWB_CurrentLayer = 3
do
    local savedCurrent = NS.layerCurrent
    NS.layerCurrent = function()
        return nil
    end
    local text, state = NS.layerStatusText("Detecting...")
    if TOC >= 16000 then
        check("NWB number ignored on Forever", text == "Detecting..." and state == "none", text)
    else
        check("NWB number shown when unknown", text == "Layer 3" and state == "nwb", text .. " / " .. tostring(state))
    end
    NS.layerCurrent = savedCurrent
end
NWB_CurrentLayer = nil

-- A forced read skips an instance and puts the exact CVar values back.
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
inInstance = "Wailing Caverns"
NS.layerForceScan("check")
check("forced read skips an instance", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)
inInstance = nil
NS.layerForceScan("check")
check("forced read shows friends", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
check("forced read shows enemies", cvars.nameplateShowEnemies == "1", cvars.nameplateShowEnemies)
advance(1)
check("forced read restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)
check("forced read restores enemies", cvars.nameplateShowEnemies == "1", cvars.nameplateShowEnemies)

-- A logout inside the read window puts the plates back too.
advance(11)
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
NS.layerForceScan("check")
check("forced read is running before logout", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
LayerWeaverDB = {}
fire("PLAYER_LOGOUT")
LayerWeaverDB = nil
check("logout restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)
check("logout restores enemies", cvars.nameplateShowEnemies == "1", cvars.nameplateShowEnemies)

-- A restore in combat waits and keeps a saved copy across a reload.
advance(11)
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
NS.layerForceScan("check")
do
    local realCombat = InCombatLockdown
    InCombatLockdown = function()
        return true
    end
    LayerWeaverDB = {}
    advance(1)
    check("combat holds the restore", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
    local held = LayerWeaverDB.platesSaved
    check("held restore is saved", type(held) == "table" and held.friends == "0" and held.enemies == "1")
    InCombatLockdown = realCombat
    fire("PLAYER_REGEN_ENABLED")
    check("combat end restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)
    check("combat end clears the saved copy", LayerWeaverDB.platesSaved == nil)

    -- The next load finishes a restore the last session could not.
    LayerWeaverDB = { platesSaved = { friends = "0", enemies = "bogus" } }
    cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "1", "1"
    NS.layerLoadDB()
    NS.Layer_forceRestore()
    check("load restores a held value", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)
    check("load ignores a corrupt value", cvars.nameplateShowEnemies == "1", cvars.nameplateShowEnemies)
    check("load clears the saved copy", LayerWeaverDB.platesSaved == nil)
    LayerWeaverDB = nil
end

-- The normal login path, where entering the world schedules the read.
advance(11)
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
fire("PLAYER_ENTERING_WORLD", true, false)
advance(1.1)
check("entering world starts a forced read", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
advance(1)
check("entering world restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)

-- A border resets the retry gate, so a zone change still gets its read.
advance(11)
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
NS.layerForceScan("check")
check("forced read before the border", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
NS.layerOnBorder()
check("border clears the layer", realLayerCurrent() == nil, tostring(realLayerCurrent()))
NS.layerForceSoon("border")
advance(1.1)
check("border starts a forced read", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
advance(1)
check("border restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)

-- A zone change in flight is read at touchdown.
advance(11)
cvars.nameplateShowFriends, cvars.nameplateShowEnemies = "0", "1"
UnitOnTaxi = function()
    return true
end
NS.layerTick()
UnitOnTaxi = function()
    return false
end
NS.layerTick()
check("landing starts a forced read", cvars.nameplateShowFriends == "1", cvars.nameplateShowFriends)
advance(1)
check("landing restores friends", cvars.nameplateShowFriends == "0", cvars.nameplateShowFriends)

-- One creature is enough in a forced read but not in the border quiet window.
advance(11)
UnitGUID = function(unit)
    if unit == "nameplate1" then return "Creature-0-4444-0-5-1234-5678" end
    return nil
end
NS.borderAt = GetTime()
NS.layerScanVisible("check")
check("one creature is not enough without the forced read", realLayerCurrent() == nil, tostring(realLayerCurrent()))
NS.layerForceScan("check")
check("the forced read waits for the plates", realLayerCurrent() == nil, tostring(realLayerCurrent()))
advance(1)
check("forced read sets the layer from one creature", realLayerCurrent() ~= nil, tostring(realLayerCurrent()))
UnitGUID = function()
    return nil
end

-- Only the invite our ask earned is accepted, and only once. The direct
-- route needs /who, which only the Forever profile stubs.
if NS.FOREVER then
    local tag = NS.buildTagWith("LayerWeaver", 0, "42")
    local idleBefore = acceptedInvites
    fire("PARTY_INVITE_REQUEST", "HostN", nil, nil, nil, nil, true)
    check("an invite without an ask is not accepted", acceptedInvites == idleBefore, tostring(acceptedInvites))
    NS.requestSetAutoAccept(false)
    NS.requestOnEcho("direct", tag)
    check("a swap ask started for the invite checks", NS.requestIsActive())
    NS.requestOnHeard("HostZ", "111-1", "42", nil, nil, "h")
    local acceptedBefore = acceptedInvites
    fire("PARTY_INVITE_REQUEST", "HostZ", nil, nil, nil, nil, true)
    check("auto accept off leaves the invite manual", acceptedInvites == acceptedBefore, tostring(acceptedInvites))
    check("manual invite notice", NS.requestNotice() == "Invite from HostZ. Accept to swap.", tostring(NS.requestNotice()))

    NS.requestSetAutoAccept(true)
    fire("PARTY_INVITE_REQUEST", "StrangerZ", nil, nil, nil, nil, true)
    check("a stranger's invite is not accepted", acceptedInvites == acceptedBefore, tostring(acceptedInvites))

    NS.requestOnHeard("HostS", "111-1", "42", nil, nil, "h")
    local declinedBefore = declinedInvites
    fire("PARTY_INVITE_REQUEST", "HostS", nil, nil, nil, nil, false)
    check("a same-shard invite is declined, not accepted", acceptedInvites == acceptedBefore and declinedInvites == declinedBefore + 1, tostring(acceptedInvites) .. "/" .. tostring(declinedInvites))

    -- Past the decline cap a same-shard invite stays manual, or we would
    -- join the layer we are leaving.
    for i = 1, 5 do
        NS.requestOnHeard("HostS" .. i, "111-1", "42", nil, nil, "h")
        fire("PARTY_INVITE_REQUEST", "HostS" .. i, nil, nil, nil, nil, false)
    end
    NS.requestOnHeard("HostS6", "111-1", "42", nil, nil, "h")
    fire("PARTY_INVITE_REQUEST", "HostS6", nil, nil, nil, nil, false)
    check("a same-shard invite past the decline cap stays manual", acceptedInvites == acceptedBefore, tostring(acceptedInvites))
    check("the manual notice names the sixth host", NS.requestNotice() == "Invite from HostS6. Accept to swap.", tostring(NS.requestNotice()))

    NS.requestOnHeard("HostZ2", "111-1", "42", nil, nil, "h")
    fire("PARTY_INVITE_REQUEST", "HostZ2", nil, nil, nil, nil, true)
    check("auto accepts the invite our ask earned", acceptedInvites == acceptedBefore + 1, tostring(acceptedInvites))
    check("joining is pending after the accept", NS.requestJoining())
    check("the swap role reads joining", NS.requestRole() == "joining", NS.requestRole())

    NS.requestOnHeard("HostZ3", "111-1", "42", nil, nil, "h")
    declinedBefore = declinedInvites
    fire("PARTY_INVITE_REQUEST", "HostZ3", nil, nil, nil, nil, true)
    check("a second invite is declined, not accepted", acceptedInvites == acceptedBefore + 1 and declinedInvites == declinedBefore + 1, tostring(acceptedInvites) .. "/" .. tostring(declinedInvites))

    NS.requestAction()
    check("stop cannot abandon a pending join", NS.requestJoining())
    advance(16)
    check("a join that never arrives stops being pending", not NS.requestJoining())
    NS.requestOnHeard("HostR", "111-1", "42", nil, nil, "h")
    fire("PARTY_INVITE_REQUEST", "HostR", nil, nil, nil, nil, true)
    check("a fresh invite is accepted after the wait", acceptedInvites == acceptedBefore + 2, tostring(acceptedInvites))
    advance(16)
    NS.requestAction()
    check("stop works after the second wait", not NS.requestIsActive())

    NS.requestOnEcho("direct", tag)
    check("a second ask started for the join checks", NS.requestIsActive())
    check("a running ask waits for invites", NS.requestAwaitingInvite())
    NS.requestOnHeard("HostQ", "111-1", "42", nil, nil, "h")
    fire("PARTY_INVITE_REQUEST", "HostQ", nil, nil, nil, nil, true)
    check("the second ask is accepted", acceptedInvites == acceptedBefore + 3, tostring(acceptedInvites))
    NS.requestOnGroupJoin("HostQ")
    check("the group event ends the pending join", not NS.requestJoining())
    check("the swap role reads leave in the host group", NS.requestRole() == "leave", NS.requestRole())
    check("a joined ask no longer waits for invites", not NS.requestAwaitingInvite())

    -- HostQ is a reached host, so this is a real invite, not a manual one.
    local groupedBefore = acceptedInvites
    fire("PARTY_INVITE_REQUEST", "HostQ", nil, nil, nil, nil, true)
    check("an invite while grouped is not accepted", acceptedInvites == groupedBefore, tostring(acceptedInvites))

    NS.requestOnGroupLeft()
    local leftBefore = acceptedInvites
    fire("PARTY_INVITE_REQUEST", "HostR", nil, nil, nil, nil, true)
    check("an invite after leaving is not accepted", acceptedInvites == leftBefore, tostring(acceptedInvites))

    -- An ask past its own TTL cannot accept an invite either.
    NS.requestOnEcho("direct", tag)
    NS.requestOnHeard("HostT", "111-1", "42", nil, nil, "h")
    advance(121)
    local expiredBefore = acceptedInvites
    fire("PARTY_INVITE_REQUEST", "HostT", nil, nil, nil, nil, true)
    check("an expired ask cannot accept an invite", acceptedInvites == expiredBefore, tostring(acceptedInvites))

    -- A manual invite that arrived in time can be accepted after the ask TTL,
    -- while the client's own invite popup is still up.
    NS.requestSetAutoAccept(false)
    NS.requestOnEcho("direct", tag)
    NS.requestOnHeard("HostL", "111-1", "42", nil, nil, "h")
    advance(100)
    fire("PARTY_INVITE_REQUEST", "HostL", nil, nil, nil, nil, true)
    advance(25)
    check("an invite answered past the ask TTL keeps its ask", NS.requestIsActive())
    advance(40)
    check("the kept ask ends with the invite popup", not NS.requestIsActive())

    NS.requestOnEcho("direct", tag)
    NS.requestOnHeard("HostL2", "111-1", "42", nil, nil, "h")
    advance(100)
    fire("PARTY_INVITE_REQUEST", "HostL2", nil, nil, nil, nil, true)
    advance(25)
    check("the panel refresh keeps the late ask", NS.requestIsActive())
    NS.requestOnGroupJoin("HostL2")
    check("a late accept still marks the swap group", NS.requestInGroup())
    NS.requestOnGroupLeft()
    advance(61)
    check("a joined ask ends after leaving with no layer read", not NS.requestIsActive())
    NS.requestSetAutoAccept(true)
end

-- The setting defaults on, follows the saved toggle, and uses the client API.
LayerWeaverDB = {}
check("auto accept defaults on", NS.requestAutoAccept())
NS.requestSetAutoAccept(false)
check("auto accept follows the saved toggle", not NS.requestAutoAccept())
LayerWeaverDB = nil
check("auto accept defaults on without saved data", NS.requestAutoAccept())
local acceptedApi = acceptedInvites
check("accepts a group invite through the client API", NS.acceptGroup() and acceptedInvites == acceptedApi + 1, tostring(acceptedInvites))

-- The invite popup declines as it hides unless its own Accept ran, like the client's.
local popup
local function showPopup()
    popup = { which = "PARTY_INVITE" }
end
function StaticPopup_FindVisible(which)
    return popup and popup.which == which and popup or nil
end
function StaticPopup_Hide(which)
    if popup and popup.which == which then
        local shown = popup
        popup = nil
        if not shown.inviteAccepted then DeclineGroup() end
    end
end
showPopup()
local declinedBefore, acceptedBefore = declinedInvites, acceptedInvites
check("accepting with the popup shown accepts once", NS.acceptGroup() and acceptedInvites == acceptedBefore + 1, tostring(acceptedInvites))
check("accepting with the popup shown sends no decline", declinedInvites == declinedBefore, tostring(declinedInvites))
check("accepting closes the popup", popup == nil)
showPopup()
declinedBefore = declinedInvites
NS.declineGroup()
check("declining with the popup shown declines once", declinedInvites == declinedBefore + 1, tostring(declinedInvites))
declinedBefore = declinedInvites
NS.declineGroup()
check("declining with no popup uses the client API", declinedInvites == declinedBefore + 1, tostring(declinedInvites))
StaticPopup_FindVisible, StaticPopup_Hide = nil, nil

-- LayerSwap askers and hosts get our answers in LayerSwap's own words
local function lsSend(text, kind)
    for _, s in ipairs(sends) do
        if s.prefix == "LayerSwap" and s.text == text and (not kind or s.kind == kind) then return s end
    end
end
local function lsStarts(want)
    for _, s in ipairs(sends) do
        if s.prefix == "LayerSwap" and type(s.text) == "string" and s.text:sub(1, #want) == want then return s end
    end
end

NS.hostSetHosting(true)
advance(2)
if NS.FOREVER then
    sends, invites = {}, {}
    fire("CHAT_MSG_ADDON", "LayerSwap", "inv layer <LS 42 not 999-9 r3>", "WHISPER", "Lena")
    advance(5)
    check("LayerSwap whisper ask invites", #invites == 1 and invites[1] == "Lena", invites[1])
    local heard = lsStarts("heard Lena|111-1|42|")
    check("LayerSwap asker hears us on its prefix", heard ~= nil and heard.kind == "WHISPER", heard and heard.text)
    advance(61)

    sends, invites = {}, {}
    fire("CHAT_MSG_ADDON", "LayerSwap", "inv layer <LayerWeaver 42 not 999-9 r3> <LS 42 not 999-9 r3>", "WHISPER", "Mona")
    advance(5)
    check("our asker's LayerSwap copy is not read twice", #invites == 0, invites[1])

    sends, invites = {}, {}
    fire("CHAT_MSG_GUILD", "inv layer <LS 42 not 999-9 r3>", "Pia")
    advance(5)
    check("LayerSwap guild ask invites", #invites == 1 and invites[1] == "Pia", invites[1])
    check("claim goes out on LayerSwap's prefix", lsSend("claim Pia", "GUILD") ~= nil)
    advance(61)

    sends, invites = {}, {}
    local ownLayer = realLayerCurrent() or "111-1"
    fire("CHAT_MSG_ADDON", "LayerSwap", "inv layer <LS 42 not " .. ownLayer .. " r3>", "WHISPER", "Quin")
    advance(5)
    check("LayerSwap asker on our layer gets no invite", #invites == 0, invites[1])
    check("LayerSwap asker on our layer hears same", lsSend("same", "WHISPER") ~= nil)
    advance(61)

    sends, invites = {}, {}
    fire("CHAT_MSG_ADDON", "LayerSwap", "claim Rita", "CHANNEL", "Sven")
    fire("CHAT_MSG_ADDON", "LayerSwap", "inv layer <LS 42 not 999-9 r3>", "WHISPER", "Rita")
    advance(5)
    check("a LayerSwap claim makes us yield", #invites == 0, invites[1])
    advance(61)
end

-- VoidNet follows its peers to a later slot
local voidHour = math.floor(serverNow / 3600)
local slotOne = derive(1, voidHour, HORDE)
joins = {}
fire("CHAT_MSG_ADDON", "VOIDNET", "M:1:" .. voidHour, "WHISPER", "Tova")
advance(2)
check("one vote keeps slot 0", NS.anarchyVoidSlot() == 0, NS.anarchyVoidSlot())
fire("CHAT_MSG_ADDON", "VOIDNET", "M:1:" .. voidHour, "WHISPER", "Tova")
advance(2)
check("a repeat vote is not counted", NS.anarchyVoidSlot() == 0, NS.anarchyVoidSlot())
fire("CHAT_MSG_ADDON", "VOIDNET", "M:2:" .. (voidHour + 1), "WHISPER", "Ulf")
fire("CHAT_MSG_ADDON", "VOIDNET", "M:2:" .. (voidHour + 1), "WHISPER", "Vera")
advance(2)
check("votes for another hour are ignored", NS.anarchyVoidSlot() == 0, NS.anarchyVoidSlot())
fire("CHAT_MSG_ADDON", "VOIDNET", "M:1:" .. voidHour, "WHISPER", "Wim")
advance(5)
check("two voters move to slot 1", NS.anarchyVoidSlot() == 1, NS.anarchyVoidSlot())
local joinedSlotOne = false
for _, j in ipairs(joins) do
    if j.name == slotOne then joinedSlotOne = true end
end
check("slot 1 channel joined", joinedSlotOne, slotOne)
check("slot 1 is in the name set", NS.anarchyNames()[1].name == slotOne, NS.anarchyNames()[1].name)

-- A swap counts only for a new reading in the zone the ask came from, and on
-- Forever an ask with no starting layer waits for the server's transfer.
if NS.FOREVER then
    local tag = NS.buildTagWith("LayerWeaver", 0, "42")
    local worked = 0
    local realWorked = NS.layerOnSwapWorked
    NS.layerOnSwapWorked = function(...)
        worked = worked + 1
        return realWorked(...)
    end
    local function joinHost(host)
        NS.requestOnEcho("direct", tag)
        NS.requestOnHeard(host, "111-1", "42", nil, nil, "h")
        NS.requestOnGroupJoin(host)
    end

    joinHost("HostB")
    local st = NS.requestSwapState()
    if st then st.from = "111-1" end
    zoneId = 43
    NS.requestOnLayerChanged("222-2")
    check("a reading across a zone border is not a swap", worked == 0 and NS.requestSwapState() ~= nil, tostring(worked))
    local realZone = NS.playerZoneId
    NS.playerZoneId = function()
        return nil
    end
    NS.requestOnLayerChanged("222-2")
    NS.playerZoneId = realZone
    zoneId = 42
    check("a missing zone reading does not block the swap", worked == 1, tostring(worked))
    NS.requestOnGroupLeft()
    advance(61)

    joinHost("HostC")
    st = NS.requestSwapState()
    if st then st.from = nil end
    NS.requestOnLayerChanged("333-3")
    check("with no starting layer a reading waits for the transfer", worked == 1, tostring(worked))
    NS.requestOnShardTransfer()
    NS.requestOnLayerChanged("333-3")
    check("the transfer lets the reading count", worked == 2, tostring(worked))
    NS.requestOnGroupLeft()
    advance(61)
    NS.layerOnSwapWorked = realWorked

    -- Roster events repeat in any party; a join counts on entering a group
    -- or while an ask waits for its host.
    local grouped = false
    local realInGroup, realUnitName, realJoin = IsInGroup, UnitName, NS.requestOnGroupJoin
    local joinCalls = 0
    IsInGroup = function()
        return grouped
    end
    UnitName = function(unit)
        if unit == "party1" then return "HostG" end
        return realUnitName(unit)
    end
    NS.requestOnGroupJoin = function(...)
        joinCalls = joinCalls + 1
        return realJoin(...)
    end
    grouped = true
    fire("GROUP_ROSTER_UPDATE")
    check("entering a group counts as a join", joinCalls == 1, tostring(joinCalls))
    fire("GROUP_ROSTER_UPDATE")
    check("a repeat roster event in a party is not a join", joinCalls == 1, tostring(joinCalls))
    grouped = false
    fire("GROUP_ROSTER_UPDATE")
    grouped = true
    fire("GROUP_ROSTER_UPDATE")
    check("leaving and joining again counts again", joinCalls == 2, tostring(joinCalls))
    grouped = false
    fire("GROUP_ROSTER_UPDATE")
    IsInGroup, UnitName, NS.requestOnGroupJoin = realInGroup, realUnitName, realJoin
end

-- A layer channel join is checked before it is reported, and a chat ask the
-- server never echoes ends instead of waiting out the ask.
if not NS.FOREVER then
    local function noticeHas(text)
        local n = NS.requestNotice()
        return type(n) == "string" and string.find(n, text, 1, true) ~= nil, tostring(n)
    end
    local savedGeneral = C_ChatInfo.GetGeneralChannelLocalID
    C_ChatInfo.GetGeneralChannelLocalID = function()
        return nil
    end
    channelIds.layer = nil
    JoinChannelByName = function() end
    check("an unjoined layer channel routes to a join", NS.requestSwap() == "joined")
    advance(3)
    check("a refused join says so", noticeHas("Could not join the layer channel"))
    JoinChannelByName = function(name)
        channelIds[name] = nextChannel
        nextChannel = nextChannel + 1
    end
    NS.requestSwap()
    advance(3)
    check("a join that landed says joined", noticeHas("Joined the layer channel"))
    JoinChannelByName = nil

    local said = {}
    SendChatMessage = function(msg, kind, _, target)
        said[#said + 1] = { msg = msg, kind = kind, target = target }
    end
    check("a chat ask goes out on the layer channel", NS.requestSwap() == "sent" and #said == 1, tostring(#said))
    advance(6)
    check("a chat ask with no echo ends", not NS.requestIsActive())
    check("a chat ask with no echo says so", noticeHas("did not show in chat"))
    check("a missed ask can be sent again at once", NS.requestSwap() == "sent")
    NS.requestOnEcho("layer", said[#said].msg)
    advance(6)
    check("an echoed chat ask keeps waiting", NS.requestIsActive())
    NS.requestStop("test")
    SendChatMessage = nil
    C_ChatInfo.GetGeneralChannelLocalID = savedGeneral
end

print(string.format("%d checks, %d failures (%s)", checks, failures, TOC >= 16000 and "Forever" or "Classic"))
if failures > 0 then os.exit(1) end
