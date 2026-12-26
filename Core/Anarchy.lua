-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- LayerAnarchy interop for the three networks LayerWeaver does not speak.
-- Its fourth network is the LayerSwap wire, which Compat.lua already reads.
--
--   FLH        "FLHNET2" addon whispers.  LQ asks a host to offer, LO is the
--              offer, DR asks a known host directly, LR accepts an offer. The
--              host answers LW, then LI or LN.  HI in guild chat says where
--              the host stands.
--   VoidNet    "VLAYER" and "VOIDNET" addon whispers.  Q asks a host, A is
--              its answer, HR asks a known host directly, and the host
--              answers HA, then HP.
--   AutoLayer  "layer..." channels.  An ask is "inv layer" with its
--              "<ALZxxxx>" zone code, and the invite is the whole answer.
--              AskMatch.stripHeader decodes that code. AnarchyChannels.lua
--              joins the channels so their users can find the host.
--
-- Every ask goes through Host.hostOnRequest, so one set of checks decides
-- every invite. The layer token changes with the layer, so an ask for the
-- layer we left is refused. A client that also runs LayerAnarchy leaves
-- these networks to it, or both would invite the same player.

local _, NS = ...

local log, isSecret = NS.log, NS.isSecret
local strlower, strmatch, strsub = string.lower, string.match, string.sub

local WIRE = "0.1.3" -- FLH's wire version, as its clients send it
local BUILD = "0.2.1" -- FLH's release. Anything above reads as out of date

local CFG = {
    TOKEN_MIN = 100000,
    TOKEN_MAX = 999999,
    HI_GAP = 120,
    ASK_GAP = 3,
    DISCOVER_GAP = 20,
    LQ_GAP = 5,
    ANSWER_GAP = 60,
    OFFER_KEEP = 30,
    TELL_KEEP = 30,
    TELL_WAIT = 3,
    GATE_KEEP = 600,
    GATE_MAX = 400,
    HOUR = 3600,
    GUEST_FOR = 90,
    GUEST_TICK = 5,
    GUEST_CHOSEN = 30,
    HI_KEEP = 600,
}

-- Defined in the guest section but referenced earlier.
local guest, guestFlh, onGuestFlh, onGuestVoid, applyChannels, recentHi
local active, offBy = false, nil

-- Registered at load, since the setting can turn on later and an unseen
-- prefix is dropped.
NS.registerPrefix("FLHNET2")
NS.registerPrefix("VLAYER")
NS.registerPrefix("VOIDNET")

local channels = NS.anarchyChannels
local joins = NS.anarchyJoins

local function send(prefix, text, chatType, target)
    local result = NS.sendAddon(prefix, text, chatType, target)
    if result ~= 0 and result ~= true then log("anarchy", "send", prefix, chatType, tostring(result)) end
    return result
end

-- The token follows the layer id, so an ask for a layer we left is refused
-- as "layer changed".
local token, tokenLayer
local function layerToken()
    local current = NS.layerCurrent()
    if token == nil or tokenLayer ~= current then
        token, tokenLayer = math.random(CFG.TOKEN_MIN, CFG.TOKEN_MAX), current
    end
    return token
end

local function layerPair()
    return tostring(layerToken()) .. "-0"
end

-- Map numbers arrive in other players' whispers, so the cache is capped.
local zoneCache, zoneCacheCount = {}, 0
local function zoneOfMap(map)
    map = tonumber(map)
    if not map or map <= 0 then return nil end
    local zone = zoneCache[map]
    if not zone then
        -- An unknown map is not cached, so the next ask retries.
        zone = NS.zoneOfMap(map)
        if zone then
            if zoneCacheCount >= 256 then
                zoneCache, zoneCacheCount = {}, 0
            end
            zoneCache[map] = zone
            zoneCacheCount = zoneCacheCount + 1
        end
    end
    return zone
end

local function sameZone(map)
    local zone = zoneOfMap(map)
    if not zone then return nil end
    local here = NS.playerZoneId()
    return here ~= nil and tostring(here) == tostring(zone)
end

local LANGS = {
    en = true,
    pt = true,
    es = true,
    de = true,
    fr = true,
    ko = true,
    zh = true,
    ja = true,
    ru = true,
}
local lang, realm, tail

local function manifest()
    if tail then return tail end
    local l = strlower(strsub(NS.safeStr(GetLocale) or "enUS", 1, 2))
    lang = LANGS[l] and l or "other"
    local r = NS.safeStr(GetNormalizedRealmName) or NS.safeStr(GetRealmName) or ""
    r = string.gsub(r, "[|:%s]", "")
    realm = (r ~= "" and r) or "?"
    tail = ("LANG=%s|POP=0|BUILD=%s"):format(lang, BUILD)
    return tail
end

local function tailText()
    manifest()
    return tail
end
local function realmText()
    manifest()
    return realm
end
local function langText()
    manifest()
    return lang
end

-- One reply gate per sender, as their protocol does.
local gates, gateCount = {}, 0
local gateSweepAt = CFG.GATE_MAX

local function gate(kind, key, seconds)
    local byKey = gates[kind]
    if not byKey then
        byKey = {}
        gates[kind] = byKey
    end
    local now, last = GetTime(), byKey[key]
    if last and now - last < seconds then return false end
    byKey[key] = now
    if last then return true end
    gateCount = gateCount + 1
    if gateCount > gateSweepAt then
        gateCount = 0
        for _, list in pairs(gates) do
            for k, at in pairs(list) do
                if now - at > CFG.GATE_KEEP then
                    list[k] = nil
                else
                    gateCount = gateCount + 1
                end
            end
        end
        -- With every sender still recent, the next one must not sweep again.
        gateSweepAt = math.max(CFG.GATE_MAX, gateCount + 100)
    end
    return true
end

local function hostReady()
    if not NS.hostIsHosting() then return false, "hosting disabled" end
    if NS.inInstance() then return false, "inside an instance" end
    if not NS.hostCanInvite() then return false, "busy" end
    return true
end

-- LI waits until Host reports the invite call went out, since an invite can
-- still be spaced or refused after our checks.
local tell = {} -- [normName] = { id, target, at }

local function expectTell(key, id, target)
    tell[key] = { id = id, target = target, at = GetTime() }
    NS.after(CFG.TELL_KEEP, function()
        local p = tell[key]
        if p and p.id == id then tell[key] = nil end
    end)
end

local function acceptFlh(id, sender, key)
    local ok, why = hostReady()
    if not ok then
        send("FLHNET2", ("LN|%s|%s"):format(id, why or "busy"), "WHISPER", sender)
        return
    end
    send("FLHNET2", "LW|" .. id, "WHISPER", sender)
    expectTell(key, id, sender)
    -- No invite by TELL_WAIT means a refusal, not a 25 s wait for the asker.
    NS.after(CFG.TELL_WAIT, function()
        local p = tell[key]
        if p and p.id == id then
            tell[key] = nil
            send("FLHNET2", ("LN|%s|busy"):format(id), "WHISPER", sender)
        end
    end)
    if not NS.hostOnRequest("whisper", "inv layer", sender, nil, nil, true) then
        tell[key] = nil
        send("FLHNET2", ("LN|%s|%s"):format(id, "busy"), "WHISPER", sender)
    end
end

local offers, offerCount = {}, 0 -- [normName] = { id, at }

local function rememberOffer(key, id, now)
    if offers[key] == nil then offerCount = offerCount + 1 end
    offers[key] = { id = id, at = now }
    if offerCount > 200 then
        offerCount = 0
        for k, o in pairs(offers) do
            if now - o.at > CFG.OFFER_KEEP then
                offers[k] = nil
            else
                offerCount = offerCount + 1
            end
        end
    end
end

local function onFlhAsk(text, sender, key)
    local id, map, target, myLayer = strmatch(text, "^LQ|(%d+)|(%d+)|([^|]*)|([^|]*)%|")
    if not id then return end
    if not hostReady() then return end
    if not sameZone(map) then return end
    local tokenNow = layerToken()
    local wanted, theirs = tonumber(target), tonumber(myLayer)
    if wanted and wanted ~= tokenNow then return end
    if theirs == tokenNow then return end
    if not gate("flh lq", key, CFG.LQ_GAP) then return end
    rememberOffer(key, id, GetTime())
    local members = type(GetNumGroupMembers) == "function" and NS.safeNum(GetNumGroupMembers) or 0
    send("FLHNET2", ("LO|%s|%d|%d|%d|%d|ACT=0|LANG=%s"):format(id, NS.playerZoneId() or 0, tokenNow, members or 0, 0, langText()), "WHISPER", sender)
end

local function onFlhDirect(text, sender, key)
    -- DR and ZI are both a direct ask with the same fields.
    local id, map, theirToken = strmatch(text, "^%u%u|(%d+)|(%d+)|(%d+)%|")
    if not id then return end
    if not sameZone(map) or tonumber(theirToken) ~= layerToken() then
        -- Refusals are gated too, so a flood of asks cannot flood replies.
        if gate("flh no", key, CFG.ASK_GAP) then send("FLHNET2", ("LN|%s|%s"):format(id, "layer changed"), "WHISPER", sender) end
        return
    end
    if not gate("flh dr", key, CFG.ASK_GAP) then return end
    acceptFlh(id, sender, key)
end

local function onFlhAccepted(text, sender, key)
    local id, map, theirToken = strmatch(text, "^LR|(%d+)|(%d+)|(%d+)%|")
    if not id then return end
    local offer = offers[key]
    offers[key] = nil
    if not offer or offer.id ~= id or GetTime() - offer.at > CFG.OFFER_KEEP then
        if gate("flh no", key, CFG.ASK_GAP) then send("FLHNET2", ("LN|%s|%s"):format(id, "busy"), "WHISPER", sender) end
        return
    end
    if not sameZone(map) or tonumber(theirToken) ~= layerToken() then
        if gate("flh no", key, CFG.ASK_GAP) then send("FLHNET2", ("LN|%s|%s"):format(id, "layer changed"), "WHISPER", sender) end
        return
    end
    acceptFlh(id, sender, key)
end

local function onFlhProbe(text, sender, key)
    -- WP is WP|id|realm|wire|map|..., the same layout as its WR answer.
    local id, map = strmatch(text, "^WP|(%d+)|[^|]*|[^|]*|(%d+)")
    if not id or not sameZone(map) then return end
    if not gate("flh wp", key, CFG.ASK_GAP) then return end
    local host = NS.hostIsHosting() and 1 or 0
    send("FLHNET2", ("WR|%s|%s|%s|%d|%d|%d|%s"):format(id, realmText(), WIRE, NS.playerZoneId() or 0, layerToken(), host, tailText()), "WHISPER", sender)
end

local function onFlhChannelAsk(text, sender, key)
    local id, map = strmatch(text, "^CQ|(%d+)|(%d+)")
    if not id or not sameZone(map) then return end
    if not hostReady() then return end
    if not gate("flh cq", key, CFG.ASK_GAP) then return end
    send("FLHNET2", ("CA|%s|%d|%d|1|%s|%s|%s"):format(id, NS.playerZoneId() or 0, layerToken(), WIRE, realmText(), tailText()), "WHISPER", sender)
end

local function onFlhDiscover(text, sender, key)
    local map = strmatch(text, "|(%d+)")
    if not map or not sameZone(map) then return end
    if not gate("flh discover", key, CFG.DISCOVER_GAP) then return end
    local tokenNow = layerToken()
    send("FLHNET2", ("P|%d|%d|%s|%d|%s"):format(NS.playerZoneId() or 0, tokenNow, WIRE, tokenNow, tailText()), "WHISPER", sender)
end

local function onFlh(text, sender, key)
    local head = strsub(text, 1, 2)
    if head == "DR" or head == "ZI" then
        onFlhDirect(text, sender, key)
    elseif head == "LQ" then
        onFlhAsk(text, sender, key)
    elseif head == "LR" then
        onFlhAccepted(text, sender, key)
    elseif head == "WP" then
        onFlhProbe(text, sender, key)
    elseif head == "CQ" then
        onFlhChannelAsk(text, sender, key)
    elseif strsub(text, 1, 8) == "DISCOVER" then
        onFlhDiscover(text, sender, key)
    elseif head == "LO" or head == "LW" or head == "LI" or head == "LN" or head == "LD" or head == "LA" then
        if onGuestFlh then onGuestFlh(text, sender, key) end
    end
end

-- The guild HI advert, at their own rate of one per two minutes.
local hiAt = -math.huge

local function announceHi(force)
    if not active or not NS.hostIsHosting() then return end
    if type(IsInGuild) == "function" and not IsInGuild() then return end
    local now = GetTime()
    if not force and now - hiAt < CFG.HI_GAP then return end
    hiAt = now
    send("FLHNET2", ("HI|%d|%d|1|%s|%s|%s"):format(NS.playerZoneId() or 0, layerToken(), BUILD, realmText(), tailText()), "GUILD")
end

local function onVoidAsk(prefix, text, sender, key)
    local ttl, zone, asker = strmatch(text, "^Q:1:(%d+):(%d+):%d+:(.+)$")
    if not ttl then return end
    if ttl ~= "1" and ttl ~= "0" then return end
    if #asker > 48 then return end
    if ttl == "1" and strlower(asker) ~= strlower(sender) then return end
    if not sameZone(zone) then return end
    if not hostReady() then return end
    if not gate("void q", key, CFG.ANSWER_GAP) then return end
    send(prefix, ("A:1:%s:%s:1"):format(zone, layerPair()), "WHISPER", sender)
end

local function onVoidHop(prefix, text, sender, key)
    local zone, pair, nonce = strmatch(text, "^HR:1:(%d+):(%d+%-%d+):(%d+)$")
    if not zone then return end
    if not sameZone(zone) then return end
    if pair ~= layerPair() then
        if gate("void no", key, CFG.ASK_GAP) then send(prefix, ("HA:1:%s:no:layer"):format(nonce), "WHISPER", sender) end
        return
    end
    local ok, why = hostReady()
    if not ok then
        send(prefix, ("HA:1:%s:no:%s"):format(nonce, why == "inside an instance" and "zone" or "off"), "WHISPER", sender)
        return
    end
    if not gate("void hr", key, CFG.ANSWER_GAP) then return end
    if not NS.hostOnRequest("whisper", "inv layer", sender, nil, nil, true) then
        send(prefix, ("HA:1:%s:no:busy"):format(nonce), "WHISPER", sender)
        return
    end
    send(prefix, ("HA:1:%s:ok"):format(nonce), "WHISPER", sender)
    send(prefix, ("HP:1:%s:%s"):format(nonce, layerPair()), "WHISPER", sender)
end

local function onVoid(prefix, text, _, sender, key)
    -- Only a ping is answered. Answering a bare "o" would let two clients
    -- answer each other forever.
    if strmatch(text, "^O:%d+$") then
        if not gate("void ping", key, CFG.ASK_GAP) then return end
        send("VOIDNET", "o", "WHISPER", sender)
        return
    end
    if prefix == "VOIDNET" and strsub(text, 1, 2) == "M:" then
        joins.vote(text, key)
        return
    end
    if strsub(text, 1, 2) == "Q:" then
        onVoidAsk(prefix, text, sender, key)
    elseif strsub(text, 1, 3) == "HR:" then
        onVoidHop(prefix, text, sender, key)
    elseif strsub(text, 1, 2) == "A:" or strsub(text, 1, 3) == "HA:" then
        if onGuestVoid then onGuestVoid(prefix, text, sender, key) end
    end
end

function NS.anarchyToken()
    return layerToken()
end

local hourDue = false

local function enabled()
    local db = LayerWeaverDB
    return not (type(db) == "table" and db.interopAnarchy == false)
end

local function layerAnarchyLoaded()
    local api = C_AddOns and C_AddOns.IsAddOnLoaded
    if type(api) ~= "function" then return false end
    local ok, loaded = pcall(api, "LayerAnarchy")
    return ok and not isSecret(loaded) and loaded == true
end

-- Off whenever LayerAnarchy itself is loaded.
function NS.anarchyOn()
    return enabled() and not layerAnarchyLoaded()
end

local function nextHourIn()
    local now = NS.safeNum(GetServerTime)
    if not now then return CFG.HOUR end
    local left = CFG.HOUR - (now % CFG.HOUR)
    if left <= 5 then left = left + CFG.HOUR end
    return left + 5
end

local function scheduleHour()
    if hourDue then return end
    hourDue = true
    NS.after(nextHourIn(), function()
        hourDue = false
        if not active or not (NS.hostIsHosting() or guest) then return end
        -- applyChannels keeps the instance check that a bare join skips.
        applyChannels()
        announceHi(false)
        scheduleHour()
    end)
end

-- Hosting or a running guest ask keeps the channels joined.
applyChannels = function()
    if not active or NS.inInstance() then
        joins.leave()
        return
    end
    if not (NS.hostIsHosting() or guest) then
        joins.leave()
        return
    end
    joins.join()
    if guest then
        for name in pairs(channels) do
            guestFlh(name)
        end
    end
end

local function sync()
    if not enabled() then
        offBy = "setting"
    elseif layerAnarchyLoaded() then
        offBy = "LayerAnarchy"
    else
        offBy = nil
    end
    local was = active
    active = offBy == nil
    if not active then
        if was then log("anarchy", "off", tostring(offBy)) end
        guest = nil
        joins.leave()
        -- Records left from an earlier session no longer name our joins.
        if type(LayerWeaverDB) == "table" then LayerWeaverDB.anarchyChannels = nil end
        return
    end
    if not was then
        joins.adopt()
        joins.hideNotices()
        log("anarchy", "on", "FLH, VoidNet, AutoLayer")
    end
    applyChannels()
    scheduleHour()
    announceHi(false)
end
NS.anarchySync = sync

-- A channel that just joined gets the running ask, and a moved VoidNet slot
-- means a new set of names.
joins.onJoined = function(name)
    guestFlh(name)
end
joins.onSlotMoved = function()
    applyChannels()
end

-- Guest LQ goes to their channels and our /who candidates, Q to the same
-- candidates. The first accepted offer wins and Request handles the invite.
recentHi = {}

local function guestLqText()
    if not guest then return nil end
    local zone = NS.playerZoneId()
    if not zone then return nil end
    local tokenNow = layerToken()
    return ("LQ|%d|%d|*|%s|%s|LANG=%s"):format(guest.id, zone, tokenNow, tokenNow, langText())
end

guestFlh = function(name)
    if not guest then return end
    local entry = channels[name]
    if not entry or entry.kind ~= "auto" or not entry.id then return end
    guest.sent = guest.sent or {}
    if guest.sent[name] then return end
    local text = guestLqText()
    if not text then return end
    local res = send("FLHNET2", text, "CHANNEL", entry.id)
    if res == 0 then
        guest.sent[name] = true
    else
        -- A refused channel gets a few tries per ask.
        guest.tries = guest.tries or {}
        guest.tries[name] = (guest.tries[name] or 0) + 1
        if guest.tries[name] >= 3 then guest.sent[name] = true end
    end
end

local function guestMark(sender, zone)
    if not NS.requestOnHeard then return end
    NS.requestOnHeard(NS.normalizeName(sender), nil, zone and tostring(zone) or nil, nil, nil, "h")
end

local function guestChose(key)
    guest.chosen, guest.chosenAt = key, GetTime()
end

-- A guild HI carries the host's own layer key for a direct ask. Recent ones
-- are kept between asks, since HI is rate-limited.
local function rememberHi(text, sender)
    local map, layerKey, host = strmatch(text, "^HI|(%d+)|(%d+)|([01])|")
    if not map or host ~= "1" or not sameZone(map) then return nil end
    local who = NS.normalizeName(sender)
    local meFull = NS.fullName("player") or ""
    if type(who) ~= "string" or who == "" or who == NS.normalizeName(meFull) or NS.stripRealm(who) == NS.stripRealm(meFull) then return nil end
    local now, n, oldestKey, oldestAt = GetTime(), 0
    for key, h in pairs(recentHi) do
        if now - h.at > CFG.HI_KEEP then
            recentHi[key] = nil
        else
            n = n + 1
            if not oldestAt or h.at < oldestAt then
                oldestKey, oldestAt = key, h.at
            end
        end
    end
    if n >= 8 and oldestKey and oldestKey ~= who then recentHi[oldestKey] = nil end
    recentHi[who] = { name = sender, map = map, key = layerKey, at = now }
    return who
end

local function tryGuildHi()
    if not guest then return end
    local bestKey, best, now = nil, nil, GetTime()
    for key, h in pairs(recentHi) do
        if not guest.dropped[key] and not guest.hiAsked[key] and tostring(zoneOfMap(h.map) or h.map) == guest.zone and now - h.at <= CFG.HI_KEEP and (not best or h.at > best.at) then
            bestKey, best = key, h
        end
    end
    if not best then return end
    -- The host may have stopped since its HI, so other offers stay open.
    guest.hiAsked[bestKey] = true
    guestMark(best.name, best.map)
    send("FLHNET2", ("DR|%d|%s|%s|%s"):format(guest.id, best.map, best.key, WIRE), "WHISPER", best.name)
end

onGuestFlh = function(text, sender, key)
    if not guest then return end
    local head = strsub(text, 1, 2)
    if head == "LO" then
        local id, map, offerKey = strmatch(text, "^LO|(%d+)|(%d+)|(%d+)%|")
        if not id or id ~= tostring(guest.id) or guest.dropped[key] or guest.chosen then return end
        if not sameZone(map) then return end
        guestChose(key)
        guestMark(sender, map)
        send("FLHNET2", ("LR|%s|%d|%s|%s"):format(id, tonumber(map) or 0, offerKey, WIRE), "WHISPER", sender)
    elseif head == "LN" or head == "LD" or head == "LA" then
        -- Every reply that is not an offer, a wait or an invite is a refusal.
        guest.dropped[key] = true
        if guest.chosen == key then
            guest.chosen = nil
            tryGuildHi()
        elseif guest.hiAsked[key] then
            tryGuildHi()
        end
    end
end

onGuestVoid = function(prefix, text, sender, key)
    if not guest then return end
    if strsub(text, 1, 2) == "A:" then
        local zone, pair, host = strmatch(text, "^A:1:(%d+):(%d+%-%d+):([01])$")
        if not zone or host ~= "1" or guest.dropped[key] or guest.chosen then return end
        if tostring(zoneOfMap(zone) or zone) ~= guest.zone then return end
        guestChose(key)
        guestMark(sender, zone)
        send(prefix, ("HR:1:%s:%s:%d"):format(zone, pair, guest.nonce), "WHISPER", sender)
        return
    end
    local nonce, rest = strmatch(text, "^HA:1:(%d+):(.+)$")
    if not nonce or tonumber(nonce) ~= guest.nonce then return end
    if strsub(rest, 1, 2) == "no" and guest.chosen == key then
        guest.dropped[key] = true
        guest.chosen = nil
        tryGuildHi()
    end
end

local function onGuildHi(text, sender)
    if not active then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if rememberHi(text, sender) and guest then tryGuildHi() end
end

-- Each ask owns its tick chain, so a quick stop and start cannot run two.
local function guestTick(g)
    if not guest or guest ~= g then return end
    if GetTime() > guest.untilAt then
        NS.anarchyAskStopped()
        return
    end
    if NS.inInstance() then
        NS.anarchyAskStopped()
        return
    end
    local zone = NS.playerZoneId()
    if not zone or tostring(zone) ~= guest.zone then
        NS.anarchyAskStopped()
        return
    end
    local s = guest.swap
    if (s and NS.requestSwapState and NS.requestSwapState() ~= s) or NS.requestInGroup() then
        NS.anarchyAskStopped()
        return
    end
    if guest.chosen and guest.chosenAt and GetTime() - guest.chosenAt >= CFG.GUEST_CHOSEN then
        guest.dropped[guest.chosen] = true
        guest.chosen = nil
        tryGuildHi()
    end
    for name in pairs(channels) do
        guestFlh(name)
    end
    NS.after(CFG.GUEST_TICK, g.tick)
end

local function canGuest(swapState)
    if not swapState or not active or not enabled() or layerAnarchyLoaded() then return false end
    if swapState.where == "guild" or swapState.want then return false end
    return not NS.inInstance()
end

function NS.anarchyAskStarted(swapState)
    -- Drop the old guest without leaving its channels first: the new ask
    -- would rejoin them in the same frame, before the leave has landed.
    local hadGuest = guest ~= nil
    guest = nil
    local zone = canGuest(swapState) and NS.playerZoneId()
    if not zone then
        if hadGuest then
            applyChannels()
            if NS.onRefresh then NS.onRefresh() end
        end
        return
    end
    guest = {
        swap = swapState,
        id = layerToken(),
        nonce = math.random(CFG.TOKEN_MIN, CFG.TOKEN_MAX),
        zone = tostring(zone),
        untilAt = GetTime() + CFG.GUEST_FOR,
        sent = {},
        asked = {},
        dropped = {},
        hiAsked = {},
    }
    -- HI with host flag 0 makes hosting guildmates answer with theirs.
    if type(IsInGuild) == "function" and IsInGuild() then send("FLHNET2", ("HI|%d|%d|0|%s|%s|"):format(zone, layerToken(), BUILD, realmText()), "GUILD") end
    local g = guest
    g.tick = function()
        guestTick(g)
    end
    tryGuildHi()
    applyChannels()
    for name in pairs(channels) do
        guestFlh(name)
    end
    NS.after(CFG.GUEST_TICK, g.tick)
end

function NS.anarchyAskStopped()
    if not guest then return end
    guest = nil
    applyChannels()
    if NS.onRefresh then NS.onRefresh() end
end

function NS.anarchyAskDeclined(name)
    if not guest then return end
    local key = NS.normalizeName(name)
    guest.dropped[key] = true
    if guest.chosen == key then guest.chosen = nil end
    if guest.hiAsked[key] then tryGuildHi() end
end

function NS.anarchyAskName(rawName)
    if not guest or guest.chosen or not active then return end
    if GetTime() > guest.untilAt then return end
    if type(rawName) ~= "string" or rawName == "" or isSecret(rawName) then return end
    local zone = NS.playerZoneId()
    if not zone then return end
    local key = NS.normalizeName(rawName)
    if guest.asked[key] then return end
    guest.asked[key] = true
    local me = NS.fullName("player") or NS.safeStr(UnitName, "player") or ""
    send("VLAYER", ("Q:1:1:%d:%d:%s"):format(zone, guest.nonce, me), "WHISPER", rawName)
    local lq = guestLqText()
    if lq then send("FLHNET2", lq, "WHISPER", rawName) end
end

local function init()
    sync()
    NS.after(5, function()
        if active then sync() end
    end)
    NS.after(20, function()
        if active then announceHi(true) end
    end)
end

-- Events.lua owns the event frame and calls these entry points.
NS.anarchyOnLogin = init

function NS.anarchyOnEnterWorld(isReloadingUi)
    if not joins.settleAdopted(isReloadingUi) then return end
    -- Login kept adopted channels aside; now they are joined or left as usual.
    if active then
        applyChannels()
    else
        joins.leave()
    end
end

-- Entering or leaving an instance changes whether the channels stay joined.
function NS.anarchyOnZone()
    if not active then return end
    applyChannels()
    announceHi(false)
end

-- The prefixes this file answers, for the dispatcher's cheap first check.
NS.ANARCHY_PREFIXES = { FLHNET2 = true, VLAYER = true, VOIDNET = true }

function NS.anarchyOnAddon(prefix, text, chatType, sender)
    if not active then return end
    if isSecret(prefix) or type(prefix) ~= "string" then return end
    if isSecret(text) or type(text) ~= "string" then return end
    if isSecret(sender) or type(sender) ~= "string" or sender == "" then return end
    if chatType == "GUILD" then
        -- Their HI and DISCOVER arrive as guild addon messages.
        if prefix == "FLHNET2" and strsub(text, 1, 3) == "HI|" then
            onGuildHi(text, sender)
        elseif prefix == "FLHNET2" and strsub(text, 1, 8) == "DISCOVER" then
            onFlhDiscover(text, sender, NS.normalizeName(sender))
        end
        return
    end
    if chatType == "CHANNEL" then
        -- FLH also broadcasts its asks on a channel. Answers still go by whisper.
        local head = strsub(text, 1, 3)
        if prefix == "FLHNET2" and (head == "LQ|" or head == "CQ|") then onFlh(text, sender, NS.normalizeName(sender)) end
        return
    end
    if chatType ~= "WHISPER" then return end
    if prefix == "FLHNET2" then
        onFlh(text, sender, NS.normalizeName(sender))
    elseif prefix == "VLAYER" or prefix == "VOIDNET" then
        onVoid(prefix, text, chatType, sender, NS.normalizeName(sender))
    end
end

if NS.hostSetInviteSent then
    NS.hostSetInviteSent(function(senderNorm)
        local p = tell[senderNorm]
        if not p then return end
        tell[senderNorm] = nil
        send("FLHNET2", "LI|" .. p.id, "WHISPER", p.target)
    end)
end

NS.hostAddHostingListener(function()
    sync()
end)
