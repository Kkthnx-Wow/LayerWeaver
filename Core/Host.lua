-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Host side. Filters incoming asks, claims them, invites, guards loot and
-- pauses for combat, queues, camps and the invite rate cap.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local log = NS.log
local normalizeName = NS.normalizeName
local stripRealm = NS.stripRealm

-- One table keeps the file well under Lua 5.1's local limit.
local CFG = {
    PARTY_MAX = NS.PARTY_MAX,
    PLAYER_COOLDOWN = 60, -- seconds before re-inviting same player
    INVITE_SPACING = 1, -- min seconds between outgoing invites
    PENDING_TTL = 60, -- unanswered invite timeout
    CLAIM_WAIT = 1.5, -- max random jitter before claim
    NOTE_WAIT = 0.5, -- note-before-chat wait window
    SETTLE_AFTER = 4, -- max wait for deferred "heard" reply
    LATE_ACCEPT = 300, -- invite accepted within this counts as ours
    QUIET_FOR = 30, -- quiet-chat system suppression window
    QUIET_LEFT = 3,
    HOST_CAP = 6, -- max invites per HOST_WINDOW on restricted realms
    HOST_WINDOW = 600,
    COMBAT_REST = 2, -- seconds after fight before resuming invites
    NEAR_DEFAULT = 150,
    NEAR_MIN = 50,
    NEAR_MAX = 200,
    REST_FOR = 24 * 3600, -- 24h rest for guests joining under short CC
    SAME_GAP = 10, -- seconds between "same layer" replies to one asker
    NOTE_FRESH = 15, -- seconds an asker's notes describe their ask
    REST_MARGIN = 0.3,
    CAMP_AURA = 1229739, -- Welcoming Campfire
    BAG_AURA = 429959, -- Well-Rested (Cozy Sleeping Bag)
    BAG_FULL = 3,
    BAG_PAUSE = 240,
    MOVED_FOR = 1800, -- 30m avoid for guest whose join/leave moved host
    ON_FOR = 240, -- 4m active host time after a successful swap
    WATCH_FOR = 6, -- seconds after guest join/leave to attribute shard move
    JUDGE_FOR = 15,
    LOOT_FRESH = 1,
    LOOT_AFTER = 60,
    LOOT_LOOK = 1.2,
    HOST_KEPT_TTL = 120,
    -- How long the sweep keeps per-player bookkeeping. lastInvite uses
    -- LATE_ACCEPT, since hostOnRoster stops reading it after that.
    CLAIM_KEEP = 90,
    REQUEST_KEEP = 1800,
    NOTE_KEEP = 900,
    HEARD_KEEP = 900, -- raw name kept for a direct reply to a heard host
}

-- A guest who joins while one of these is on us rests for REST_FOR.
local SHORT_CC_AURAS = {}
for _, id in ipairs({
    1833,
    408,
    8643,
    1776,
    1777,
    8629,
    11285,
    11286,
    853,
    5588,
    5589,
    10308,
    7922,
    20253,
    20614,
    20615,
    12809,
    5116,
    1604,
    20549,
    5211,
    6798,
    8983,
    9005,
    9823,
    9827,
    5530,
    12355,
    18425,
    18469,
    23694,
    12798,
    15269,
    20170,
}) do
    SHORT_CC_AURAS[id] = true
end

-- Lines that mean an invite will not be answered. ERR_INVITE_PLAYER_S is
-- the "You have invited" confirmation, so it is not one of them.
local REFUSAL_KEYS = {
    "ERR_ALREADY_IN_GROUP_S",
    "ERR_DECLINE_GROUP_S",
    "ERR_CHAT_PLAYER_NOT_FOUND_S",
    "ERR_PLAYER_BUSY_S",
}

local hosting = false
local hosted = {} -- [normName] = true
local lastInvite = {} -- [normName] = GetTime()
local pending = {} -- [normName] = GetTime()
local came = {} -- [normName] = true
local guestSince = {} -- [normName] = GetTime()
local quietNames = {} -- [normName] = GetTime()

local lastInviteAt = 0
local onTickAt = nil

local stats = { requests = 0, askers = 0, invites = 0, joined = 0, skipped = 0 }

local lastAsk = nil -- { name, entry }, the newest logged ask

-- One ask we will not serve. The reason goes on the ask's own log entry while
-- that is the newest ask, so a busy channel fills the log half as fast.
-- settle is the heard mark to send, or nil for none.
local function skip(name, why, where, settle)
    stats.skipped = stats.skipped + 1
    NS.lifetimeAdd("skipped")
    if lastAsk and lastAsk.name == name and lastAsk.entry then
        lastAsk.entry.d = "skipped: " .. tostring(why)
        lastAsk.entry = nil
    else
        log("skip", name, why, where)
    end
    if settle ~= nil then NS.hostSettleHeard(name, settle) end
end

local sentTimes = {} -- GetTime() of invites sent on restricted realms
local fighting = false
local foughtAt = nil
local bagSeen = nil
local bagStacks = nil

local movedBy = {} -- [normName] = GetTime()
local lastLeft = nil -- { name, at }
local hostWatch = nil -- { guest, how, from, zone, at, announced }

local lootGroup = nil -- { was, ffa, joined, back, askedAt, asks }
local lootSeen = false
local lootKept = nil
local lootAfter = nil
local lootAfterWas = nil -- the method the last swap group started with
local lootCallAt = nil
local lootBlocked = false
local onlyOurs = false
local quietEnd = nil

local claims = {} -- [askerName] = { by, at }
local notes = {} -- [askerName] = { want, avoid, at, zone, zoneAt, pos, posAt, from }
-- Raw names of hosts whose heard note arrived, for Request's direct reply.
NS.heardFrom = {} -- [normName] = { raw, at }
local requestedAt = {} -- [askerName] = GetTime()
local sameAt = {} -- [askerName] = GetTime() of our last "same layer" reply
local seenBy = {} -- [askerName] = { ids, at }, the other layers an asker has seen
local SEEN_IDS = 8 -- most layer ids kept from one note
local askers = {} -- [askerName] = true
local laterHeard = {} -- [askerName] = { where, tag, at }

local ownAskWaiting = function()
    return false
end
local onInviteSent = nil
-- Interop, the panel and the sound mute each follow Host on and off.
local hostingListeners = {}
local function onHostingChanged(on)
    for i = 1, #hostingListeners do
        hostingListeners[i](on)
    end
end

local function queuePaused()
    if type(C_LFGList) == "table" and type(C_LFGList.HasActiveEntryInfo) == "function" then
        local ok, v = pcall(C_LFGList.HasActiveEntryInfo)
        if ok and not isSecret(v) and v == true then return L["group finder"] end
    end
    if type(GetLFGMode) == "function" then
        local maxCat = (type(NUM_LE_LFG_CATEGORYS) == "number" and NUM_LE_LFG_CATEGORYS) or 0
        for cat = 1, maxCat do
            local ok, mode = pcall(GetLFGMode, cat)
            if ok and not isSecret(mode) and (mode == "queued" or mode == "listed" or mode == "rolecheck" or mode == "proposal") then return L["dungeon queue"] end
        end
    end
    if type(GetBattlefieldStatus) == "function" then
        local n = (GetMaxBattlefieldID and GetMaxBattlefieldID()) or 3
        if isSecret(n) or type(n) ~= "number" then n = 3 end
        for i = 1, n do
            local ok, status = pcall(GetBattlefieldStatus, i)
            if ok and not isSecret(status) and (status == "queued" or status == "confirm") then return L["battleground queue"] end
        end
    end
    return nil
end

-- One of our own auras by spell id, or nil when it is absent or unreadable.
local function ownAura(id)
    local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    if ok and not isSecret(a) and type(a) == "table" then return a end
    return nil
end

-- True while the bag still fills. Its age comes from the aura, or from when
-- this stack count was first seen if the client hides the times.
local function bagFilling(a)
    local n = not isSecret(a.applications) and a.applications or nil
    if type(n) == "number" and n >= CFG.BAG_FULL then return false end
    local now = GetTime()
    local dur, exp = a.duration, a.expirationTime
    local since
    if not isSecret(dur) and not isSecret(exp) and type(dur) == "number" and type(exp) == "number" and dur > 0 and exp > 0 then
        since = exp - dur
    else
        if bagSeen == nil or bagStacks ~= n then
            bagSeen, bagStacks = now, n
        end
        since = bagSeen
    end
    return now - since < CFG.BAG_PAUSE
end

local function campAuraScan()
    if not NS.FOREVER or type(C_UnitAuras) ~= "table" or type(C_UnitAuras.GetPlayerAuraBySpellID) ~= "function" then return nil end
    if ownAura(CFG.CAMP_AURA) then return CFG.CAMP_AURA end
    local bag = ownAura(CFG.BAG_AURA)
    if not bag then
        bagSeen, bagStacks = nil, nil
        return nil
    end
    return bagFilling(bag) and CFG.BAG_AURA or nil
end

-- Every view asks for the pause state, so the answer is kept for a second.
local campCache, campAt = nil, -100
local function campAura()
    local now = GetTime()
    if now - campAt < 1 then return campCache end
    campCache, campAt = campAuraScan(), now
    return campCache
end

local function inviteRateLeft(now)
    if not (NS.FOREVER and NS.sendRestricted()) then return nil end
    -- Pruned in place, since the panel and the mini bar ask every second.
    local n = #sentTimes
    local write = 0
    for i = 1, n do
        local t = sentTimes[i]
        if now - t < CFG.HOST_WINDOW then
            write = write + 1
            sentTimes[write] = t
        end
    end
    for i = write + 1, n do
        sentTimes[i] = nil
    end
    if write < CFG.HOST_CAP then return nil end
    return sentTimes[write - CFG.HOST_CAP + 1] + CFG.HOST_WINDOW - now
end

local function combatRest(now)
    if fighting or not foughtAt then return nil end
    local left = CFG.COMBAT_REST - ((now or GetTime()) - foughtAt)
    return left > 0 and left or nil
end

local function combatPaused()
    local db = LayerWeaverDB
    if type(db) == "table" and db.combatPause == false then return false end
    return NS.inCombat() or fighting == true or combatRest() ~= nil
end

local function pendingCount()
    local now, n = GetTime(), 0
    for name, at in pairs(pending) do
        if now - at > CFG.PENDING_TTL then
            pending[name] = nil
        else
            n = n + 1
        end
    end
    return n
end

-- One asker's note, updated in place so a burst of notes allocates nothing
-- after the first. Request reads it through NS.hostNotes.
local function noteFor(name)
    local note = notes[name]
    if not note then
        note = {}
        notes[name] = note
    end
    return note
end

local function nearFromTag(name, tag)
    if not (tag and tag.pos and tag.zone) then return end
    local w, h = NS.mapSize(tag.zone)
    if not w or not h then return end
    local now = GetTime()
    local note = noteFor(name)
    note.zone, note.zoneAt = tag.zone, now
    -- The position is replaced whole, since a reader may still hold the old one.
    note.pos = {
        kind = "posm",
        ref = tostring(tag.zone),
        x = math.floor(tag.pos.x / 100 * w + 0.5),
        y = math.floor(tag.pos.y / 100 * h + 0.5),
    }
    note.posAt = now
end

local function nearSkip(name, where)
    if not NS.FOREVER then return false end
    local db = LayerWeaverDB
    if type(db) ~= "table" or db.skipNear ~= true then return false end
    local note = notes[name]
    local p = note and note.pos
    if not (p and note.posAt and note.posAt >= (requestedAt[name] or 0) - 5) then
        skip(name, "no position in ask", where)
        return true
    end
    local here = NS.playerZoneId()
    if not here then
        skip(name, "own zone unknown", where)
        return true
    end
    if p.ref ~= tostring(here) then return false end
    local mine, why = NS.playerPos(p.kind == "posm" and "map" or "world")
    if not mine or mine.kind ~= p.kind then
        skip(name, "own position unknown: " .. tostring(why), where)
        return true
    end
    local thresh = tonumber(db.skipNearYards) or CFG.NEAR_DEFAULT
    thresh = math.max(CFG.NEAR_MIN, math.min(CFG.NEAR_MAX, math.floor(thresh / 10 + 0.5) * 10))
    local dist = NS.posDist(p, mine)
    if not dist then
        skip(name, "distance unknown", where)
        return true
    end
    local d = math.floor(dist + 0.5)
    log("spot", name, d .. " yards", where)
    if d < thresh then
        skip(name, "too close (" .. d .. " yards)", where)
        return true
    end
    return false
end

-- A guest who joined while we were stunned or trapped rests, so a trap
-- cannot pull us across layers.
local function hostIsResting(name)
    local list = LayerWeaverDB and LayerWeaverDB.rest
    local e = type(list) == "table" and list[name]
    if type(e) ~= "table" then return false end
    local now = time()
    if type(e.at) ~= "number" or now - e.at >= CFG.REST_FOR or now < e.at then
        list[name] = nil
        return false
    end
    return true
end

local function checkGuestAuras(name, joinedAt, invitedAgo)
    if not NS.FOREVER or type(invitedAgo) ~= "number" or invitedAgo > CFG.PENDING_TTL then return end
    local done = false
    local function look(first)
        if done then return end
        local unit
        for i = 1, CFG.PARTY_MAX - 1 do
            local u = "party" .. i
            if UnitExists(u) and normalizeName(NS.fullName(u)) == name then
                unit = u
                break
            end
        end
        if not unit then
            done = true
            return
        end
        for idx = 1, 40 do
            if type(C_UnitAuras) ~= "table" or type(C_UnitAuras.GetAuraDataByIndex) ~= "function" then break end
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, idx, "HARMFUL")
            if not ok or isSecret(a) or type(a) ~= "table" then break end
            local sid, dur, exp = a.spellId, a.duration, a.expirationTime
            if not isSecret(sid) and SHORT_CC_AURAS[sid] then
                local beforeJoin = false
                if not isSecret(dur) and not isSecret(exp) and type(dur) == "number" and type(exp) == "number" and dur > 0 then
                    beforeJoin = (exp - dur <= joinedAt - CFG.REST_MARGIN)
                elseif first then
                    beforeJoin = true
                end
                if beforeJoin then
                    done = true
                    -- A saved rest list of the wrong type is replaced, not indexed.
                    if type(LayerWeaverDB.rest) ~= "table" then LayerWeaverDB.rest = {} end
                    LayerWeaverDB.rest[name] = { at = time(), id = tostring(sid) }
                    log("guestRest", name, sid)
                    return
                end
            end
        end
    end
    look(true)
    NS.after(0.25, function()
        look(false)
    end)
    NS.after(0.50, function()
        look(false)
    end)
end

function NS.hostCanInvite()
    if ownAskWaiting() then return false, L["own ask waiting"] end
    if NS.inInstance() then return false, L["in an instance"] end
    local q = queuePaused()
    if q then return false, string.format(L["in %s"], q) end
    local camp = campAura()
    if camp then return false, camp == CFG.BAG_AURA and L["in sleeping bag"] or L["at a camp"] end
    if NS.FOREVER and combatPaused() then return false, fighting and L["in combat"] or L["after combat"] end
    local rateLeft = inviteRateLeft(GetTime())
    if rateLeft then return false, string.format(L["break (%s)"], NS.formatClock(rateLeft)) end
    local members = NS.groupMembers()
    if not members then return false, L["in a group"] end
    for _, raw in ipairs(members) do
        if not hosted[normalizeName(raw)] then return false, string.format(L["in a group with %s"], raw) end
    end
    if #members > 0 and not UnitIsGroupLeader("player") then return false, L["not group leader"] end
    if 1 + #members + pendingCount() >= CFG.PARTY_MAX then return false, L["group full (/lw kick)"] end
    return true
end

-- The panel, the mini bar and the minimap tooltip all ask in the same frame,
-- so the full check runs once per frame.
local pauseAt, pauseWhy
function NS.hostPauseReason()
    if not hosting or ownAskWaiting() or (NS.requestInGroup and NS.requestInGroup()) then return nil end
    local now = GetTime()
    if now ~= pauseAt then
        local ok, why = NS.hostCanInvite()
        pauseAt, pauseWhy = now, not ok and why or nil
    end
    return pauseWhy
end

function NS.hostIsQuietName(bare, now)
    local norm = normalizeName(bare)
    local at = quietNames[norm]
    if not at then return false end
    if guestSince[norm] or now - at <= CFG.QUIET_FOR then return true end
    quietNames[norm] = nil
    return false
end

function NS.hostInLootWindow(now)
    return (lootCallAt and now - lootCallAt <= CFG.QUIET_LEFT) or (lootGroup ~= nil and not lootGroup.back) or (now - (lastInviteAt or -1000) <= CFG.QUIET_LEFT)
end

function NS.hostWasOnlyOurs(now)
    return onlyOurs or (quietEnd ~= nil and now - quietEnd <= CFG.QUIET_LEFT)
end

local function invite(normName, rawTarget, source)
    if pending[normName] then return end
    local now = GetTime()
    if now - lastInviteAt < CFG.INVITE_SPACING then
        NS.after(CFG.INVITE_SPACING, function()
            if hosting then invite(normName, rawTarget, source) end
        end)
        return
    end
    local ok, why = NS.hostCanInvite()
    if not ok then
        skip(normName, why, source)
        return
    end
    lastInviteAt = now
    local inviteArg = rawTarget or (notes[normName] and notes[normName].from) or normName
    local called, err = NS.inviteUnit(inviteArg)
    log("invite", normName, called and "called" or ("error: " .. tostring(err)), source)
    -- A refused call leaves no guest, no slot and no cooldown behind.
    if not called then return end
    lastInvite[normName] = now
    pending[normName] = now
    hosted[normName] = true
    quietNames[normName] = now
    if NS.FOREVER and NS.sendRestricted() then sentTimes[#sentTimes + 1] = now end
    stats.invites = stats.invites + 1
    NS.lifetimeAdd("invites")
    if onInviteSent then onInviteSent(normName) end

    NS.after(0.5, function()
        local m = NS.groupMembers()
        if hosting and m and IsInGroup() and (#m > 0 or pendingCount() > 0) then NS.hostLootCheck(m, true) end
    end)
    if NS.onRefresh then NS.onRefresh() end
end

-- The claim goes where the ask was heard, so the other hosts who heard it
-- yield. A channel that refuses addon messages just means no claim.
local function sendClaim(normName, where)
    local kind, channel = NS.sendRouteTarget(where)
    if not kind or (kind == "CHANNEL" and not channel) then return end
    local res = NS.sendNote(kind, channel, "lw:claim " .. normName)
    if res ~= nil then log("claim", normName, tostring(res), where) end
    -- LayerSwap hosts hear layer and guild asks and yield only to their own
    -- claim word. General asks carry our tag alone, so they never see one.
    if where ~= "general" and NS.lsSendNote then NS.lsSendNote(kind, channel, "claim " .. normName) end
end

local function claimThenInvite(normName, rawTarget, where)
    if not NS.FOREVER or where == "whisper" then
        invite(normName, rawTarget, where)
        return
    end
    local heardAt = GetTime()
    local direct = NS.sendRestricted() and where ~= "guild"

    local function go()
        if not hosting then
            NS.hostSettleHeard(normName, false)
            return
        end
        if nearSkip(normName, where) then
            NS.hostSettleHeard(normName, "s")
            return
        end
        local c = claims[normName]
        if c and c.at >= heardAt - 0.5 then
            log("yield", normName, c.by, string.format("claimed %.1f s ago", GetTime() - c.at), where)
            NS.hostSettleHeard(normName, "s")
            return
        end
        if pending[normName] then
            NS.hostSettleHeard(normName, true)
            return
        end
        local ok, why = NS.hostCanInvite()
        if not ok then return skip(normName, why, where, false) end
        NS.hostSettleHeard(normName, true)
        sendClaim(normName, where)
        invite(normName, rawTarget, where)
        if NS.onRefresh then NS.onRefresh() end
    end

    local delay = direct and 0 or (CFG.NOTE_WAIT + math.random() * (CFG.CLAIM_WAIT - CFG.NOTE_WAIT))
    if delay > 0 then
        NS.after(delay, go)
    else
        go()
    end
end

function NS.hostSettleHeard(normName, host)
    local held = laterHeard[normName]
    if not held then return end
    laterHeard[normName] = nil
    NS.requestReplyHeard(held.where, held.raw or normName, held.tag, host, held.at)
end

function NS.hostOnRequest(where, msg, senderRaw, tag, scope, quiet)
    if not hosting and where == "whisper" then return end

    local sender = normalizeName(senderRaw)
    if not sender or sender == "" then return end

    -- A LayerSwap tag has the same fields, so the checks below read either.
    if not tag and NS.lsParseTag then tag = NS.lsParseTag(msg) end

    stats.requests = stats.requests + 1
    NS.lifetimeAdd("requests")
    if not askers[sender] then
        askers[sender] = true
        stats.askers = stats.askers + 1
    end
    requestedAt[sender] = GetTime()
    lastAsk = lastAsk or {}
    lastAsk.name, lastAsk.entry = sender, log("request", sender, string.sub(msg, 1, 120), where, (not hosting) and "host off" or nil)

    if tag and tag.pos then nearFromTag(sender, tag) end

    if NS.FOREVER and not quiet and (where == "layer" or where == "guild" or where == "direct" or where == "general") then
        if hosting then
            local held = { where = where, tag = tag, raw = senderRaw, at = GetTime() }
            laterHeard[sender] = held
            -- A repeat ask replaces the entry, and only its own timer settles it.
            NS.after(CFG.SETTLE_AFTER, function()
                if laterHeard[sender] == held then NS.hostSettleHeard(sender, "s") end
            end)
        else
            NS.requestReplyHeard(where, senderRaw or sender, tag, false)
        end
    end

    if not hosting then
        if NS.onRefresh then NS.onRefresh() end
        return
    end

    -- The asker hears "no host" for these two, as if we were not hosting.
    if NS.isBlacklisted(sender) then return skip(sender, "blacklisted", where, false) end
    if LayerWeaverDB and LayerWeaverDB.hostGuildOnly == true and not NS.isGuildMember(sender) then return skip(sender, "guild-only hosting", where, false) end

    if hostIsResting(sender) then return skip(sender, "guest resting (24h CC guard)", where, false) end

    local last = lastInvite[sender]
    if last and GetTime() - last < CFG.PLAYER_COOLDOWN then return skip(sender, "invited " .. math.floor(GetTime() - last) .. " s ago", where, "s") end

    -- A guest whose join or leave moved us waits MOVED_FOR.
    local movedAt = movedBy[sender]
    if movedAt and GetTime() - movedAt < CFG.MOVED_FOR then return skip(sender, "moved us " .. math.floor((GetTime() - movedAt) / 60) .. " min ago", where, "s") end

    if not NS.FOREVER then
        local hereTbc = NS.TBC and scope and scope ~= "0" and NS.playerZoneId()
        if hereTbc and tostring(hereTbc) ~= scope then
            skip(sender, "different TBC zone " .. scope, where)
            return
        end
        local numbers, invert = NS.parseNwbNumbers(msg)
        if #numbers > 0 then
            local mine = NS.nwbLayer()
            local listed = false
            for _, n in ipairs(numbers) do
                if n == mine then
                    listed = true
                    break
                end
            end
            local note = notes[sender]
            local noted = note and note.at and (GetTime() - note.at <= 10)
            if (mine and listed == invert) or (not mine and not noted) then
                skip(sender, "NWB layer mismatch", where)
                return
            end
        end
    end

    -- The host must stand in the zone a tag or AutoLayer header names. A Forever
    -- ask with no zone at all is still addressed to us, so it passes.
    local note = notes[sender]
    local scopeZone = (not isSecret(scope) and type(scope) == "string" and scope ~= "" and scope ~= "0") and scope or nil
    local reqZone = (tag and tag.zone) or scopeZone or (NS.FOREVER and note and note.zoneAt and GetTime() - note.zoneAt <= CFG.NOTE_FRESH and note.zone)
    if reqZone then
        local here = NS.playerZoneId()
        if not here then return skip(sender, "own zone unknown", where, "s") end
        if tostring(here) ~= tostring(reqZone) then return skip(sender, "asker in zone " .. tostring(reqZone) .. " we are in " .. tostring(here), where, "s") end
    elseif NS.FOREVER and where ~= "whisper" and where ~= "general" then
        return skip(sender, "no zone in ask", where, "s")
    end

    local avoid = (tag and tag.avoid) or (note and note.at and GetTime() - note.at <= CFG.NOTE_FRESH and note.avoid)
    local want = (tag and tag.want) or (note and note.at and GetTime() - note.at <= CFG.NOTE_FRESH and note.want)
    local cur = NS.layerCurrent()

    if want and not NS.layerOurs(want) then return skip(sender, "wants " .. want .. " we are on " .. (cur or "?"), where, "s") end
    if avoid and NS.layerOurs(avoid) then
        skip(sender, "leaves " .. avoid .. " same as us", where)
        -- One reply per asker per SAME_GAP, so repeated asks cannot spend
        -- the whisper budget.
        local now = GetTime()
        if reqZone and not (sameAt[sender] and now - sameAt[sender] < CFG.SAME_GAP) then
            sameAt[sender] = now
            local to = (note and note.from) or senderRaw
            if to and tag and tag.ls and NS.lsSendNote then
                NS.lsSendNote("WHISPER", to, "same")
            elseif to then
                NS.sendWhisper(to, "lw:same")
            end
        end
        NS.hostSettleHeard(sender, "s")
        return
    end
    -- A plain ask names the other layers it has seen in a note instead.
    local seen = not (tag and tag.avoids and #tag.avoids > 0) and seenBy[sender]
    if seen and cur and GetTime() - seen.at <= CFG.NOTE_FRESH then
        for i = 1, #seen.ids do
            if NS.layerOurs(seen.ids[i]) then return skip(sender, "already seen our layer " .. seen.ids[i], where, "s") end
        end
    end
    if tag and tag.avoids and cur then
        for i = 2, #tag.avoids do
            if NS.layerOurs(tag.avoids[i]) then return skip(sender, "already seen our layer " .. tag.avoids[i], where, "s") end
        end
    end

    local rawTarget = (note and note.from) or senderRaw
    claimThenInvite(sender, rawTarget, where)
    return true
end

-- An addon note from an asker or another host. chatType is nil for notes
-- translated from another protocol.
function NS.hostOnNote(text, sender, chatType)
    if isSecret(text) or isSecret(sender) then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end

    local name = normalizeName(sender)
    if not name or name == "" then return end

    local claimed = string.match(text, "^lw:claim (.+)$")
    if claimed then
        -- Hosts claim where the ask was heard. A whispered claim is not
        -- something a host sends, so it cannot make us yield.
        if chatType == "WHISPER" then return end
        -- Not logged. Every host on the channel claims, and a yield that
        -- matters to us logs itself.
        claims[normalizeName(claimed)] = { by = name, at = GetTime() }
        return
    end

    local target, layer, zone, mark = string.match(text, "^lw:heard (.-)|([^|]*)|([^|]*)|([^|]*)$")
    if target then
        if normalizeName(target) == NS.playerFullName() then
            NS.heardFrom[name] = { raw = sender, at = GetTime() }
            NS.requestOnHeard(name, layer ~= "-" and layer or nil, zone ~= "-" and zone or nil, mark == "h", mark == "s", mark)
        end
        return
    end

    if text == "lw:same" then
        NS.requestOnSame(name)
        return
    end

    local seenList = string.match(text, "^lw:seen (.+)$")
    if seenList then
        local ids = {}
        for id in string.gmatch(seenList, "%d+%-%d+") do
            if #ids >= SEEN_IDS then break end
            ids[#ids + 1] = id
        end
        seenBy[name] = { ids = ids, at = GetTime() }
        return
    end

    local pKind, pRef, px, py = string.match(text, "^lw:(pos%a?) (%d+) (%-?%d+) (%-?%d+)$")
    if pKind then
        local x, y = tonumber(px), tonumber(py)
        local note = noteFor(name)
        note.from = sender
        -- An unreadable position keeps the last good one.
        if (pKind == "pos" or pKind == "posm") and x and y and math.abs(x) <= 100000 and math.abs(y) <= 100000 then
            note.pos, note.posAt = { kind = pKind, ref = pRef, x = x, y = y }, GetTime()
        end
        return
    end

    local kind, id = string.match(text, "^lw:(%a+)%s*(%S*)$")
    id = (id ~= "" and id) or nil
    if not kind then return end

    if kind == "zone" then
        local note = noteFor(name)
        note.zone, note.zoneAt, note.from = id, GetTime(), sender
        return
    end

    if kind ~= "want" and kind ~= "not" and kind ~= "any" then return end
    local note = noteFor(name)
    note.want = kind == "want" and id or nil
    note.avoid = kind == "not" and id or nil
    note.at, note.from = GetTime(), sender
end

-- A refusal line frees its invite slot at once. Send builds and caches the
-- localized patterns that the chat filter shares.
function NS.hostFreePending(text)
    -- With nothing pending, skip the pattern work.
    if next(pending) == nil then return end
    if isSecret(text) or type(text) ~= "string" then return end
    local who = NS.sysMatchAny(REFUSAL_KEYS, NS.plainSysText(text))
    if not who or who == "" then return end
    who = NS.stripBrackets(who)
    local whoNorm, whoBase = normalizeName(who), stripRealm(who)
    for normName in pairs(pending) do
        if normName == whoNorm or stripRealm(normName) == whoBase then
            pending[normName] = nil
            lastInvite[normName] = nil
            hosted[normName] = nil
            log("freed", normName, "system refusal")
            if NS.onRefresh then NS.onRefresh() end
        end
    end
end

-- A guest whose join or leave pulled us to another layer is rested.
function NS.hostOnShardTransfer(announced)
    hostWatch = nil
    if NS.requestInGroup and NS.requestInGroup() then return end
    if NS.borderAt and GetTime() - NS.borderAt < 5 then return end

    local now, who, how, when = GetTime(), nil, nil, nil
    if IsInGroup() and UnitIsGroupLeader("player") then
        for name, since in pairs(guestSince) do
            if now - since <= CFG.WATCH_FOR and (not when or since > when) then
                who, how, when = name, "join", since
            end
        end
    end
    if lastLeft and now - lastLeft.at <= CFG.WATCH_FOR and (not when or lastLeft.at > when) then
        who, how = lastLeft.name, "leave"
    end
    local from = who and NS.layerCurrent()
    local zone = from and NS.layers[from] and NS.layers[from].zone
    if not (from and zone) then return end
    hostWatch = { guest = who, how = how, from = from, zone = zone, at = now, announced = announced }
end

function NS.hostOnLayerChanged(id, zone)
    local w = hostWatch
    if not w then return end
    hostWatch = nil
    if NS.requestInGroup and NS.requestInGroup() then return end
    local now = GetTime()
    if now - w.at > CFG.JUDGE_FOR or zone ~= w.zone then return end
    if NS.layerSame(id, w.from) then return end
    if not w.announced then
        movedBy[w.guest] = now
        log("hostMoved", w.guest, w.from .. " -> " .. id, w.how)
    end
end

function NS.hostOnRoster()
    local members = NS.groupMembers()
    if not members then return end
    local present, now = {}, GetTime()

    for _, raw in ipairs(members) do
        local name = normalizeName(raw)
        present[name] = true
        if hosted[name] and not came[name] and not (lastInvite[name] and now - lastInvite[name] <= CFG.LATE_ACCEPT) then
            hosted[name], pending[name] = nil, nil
            log("guestForgot", name, "expired, player's own guest")
        end
        if not hosting and hosted[name] and not came[name] and lastInvite[name] and now - lastInvite[name] <= CFG.LATE_ACCEPT and UnitIsGroupLeader("player") then
            pending[name], hosted[name] = nil, nil
            NS.uninviteUnit(raw)
            log("kick", name, "accepted with Host off")
            NS.say(string.format(L["Removed %s, who accepted an old invite while Host was off."], raw))
        elseif hosted[name] and not came[name] then
            pending[name], came[name] = nil, true
            stats.joined = stats.joined + 1
            NS.lifetimeAdd("joined")
            guestSince[name] = now
            quietNames[name] = now
            log("joined", name, string.format("%.1f s after invite", now - (lastInvite[name] or now)))
            checkGuestAuras(name, now, now - (lastInvite[name] or now))
            NS.layerScanVisible("guest join")
        end
    end

    for name, since in pairs(guestSince) do
        if not present[name] then
            guestSince[name] = nil
            hosted[name] = nil
            came[name] = nil
            pending[name] = nil
            if quietNames[name] then quietNames[name] = now end
            lastLeft = { name = name, at = now }
            log("guestLeft", name, string.format("%d s after joining", math.floor(now - since + 0.5)))
        end
    end

    if IsInGroup() then
        local only = #members > 0 or pendingCount() > 0 or (now - lastInviteAt <= 1)
        for _, raw in ipairs(members) do
            if not hosted[normalizeName(raw)] then
                only = false
                break
            end
        end
        onlyOurs = only
    elseif onlyOurs then
        onlyOurs, quietEnd = false, now
    end

    NS.hostLootCheck(members, false)
    if NS.onRefresh then NS.onRefresh() end
end

function NS.hostLootCheck(members, early)
    if not IsInGroup() then
        local g = lootGroup
        if g and g.ffa and not g.back then
            lootAfter, lootAfterWas = GetTime(), g.was
        end
        lootGroup, lootSeen, lootKept = nil, false, nil
        return
    end
    local first = not lootSeen
    lootSeen = true
    local after = first and lootAfter and GetTime() - lootAfter <= CFG.LOOT_AFTER
    local was = lootAfterWas
    if first then
        lootAfter, lootAfterWas = nil, nil
    end

    if lootKept then
        local k = lootKept
        lootKept = nil
        if UnitIsGroupLeader("player") and not lootGroup and type(k) == "table" and type(k.guests) == "table" then
            local here = {}
            for _, raw in ipairs(members) do
                here[normalizeName(raw)] = true
            end
            for _, guestName in ipairs(k.guests) do
                if here[guestName] then
                    hosted[guestName], came[guestName] = true, true
                    guestSince[guestName] = guestSince[guestName] or GetTime()
                end
            end
            lootGroup = { was = k.was, ffa = true, joined = true }
            log("loot", "kept over reload", NS.lootMethodName(k.was))
        end
    end

    if not UnitIsGroupLeader("player") then return end

    local foreign = false
    for _, raw in ipairs(members) do
        if not hosted[normalizeName(raw)] then
            foreign = true
            break
        end
    end
    local g = lootGroup
    local ours = not foreign and (#members > 0 or early == true or g ~= nil or (pendingCount() > 0 and GetTime() - lastInviteAt <= CFG.LOOT_FRESH))

    if ours and not g and hosting and not lootBlocked then
        local before = NS.getLootMethod()
        lootGroup = { was = before, ffa = true, joined = #members > 0 }
        if before ~= NS.LOOT_FFA then
            lootCallAt = GetTime()
            lootGroup.askedAt, lootGroup.asks = lootCallAt, 1
            NS.setLootMethod(NS.LOOT_FFA)
            log("loot", "set free for all")
        end
        if #members > 0 then NS.hostLootLook(lootGroup) end
    elseif g and not g.joined and not g.back and not foreign and #members > 0 then
        g.joined = true
        local curLoot = NS.getLootMethod()
        if curLoot ~= NS.LOOT_FFA and hosting and not lootBlocked and (g.asks or 0) < 3 then
            lootCallAt = GetTime()
            g.askedAt, g.asks = lootCallAt, (g.asks or 0) + 1
            NS.setLootMethod(NS.LOOT_FFA)
        end
        NS.hostLootLook(g)
    elseif g and foreign and not g.back then
        g.back = true
        if g.was ~= nil and g.was ~= NS.LOOT_FFA and NS.getLootMethod() == NS.LOOT_FFA then
            lootCallAt = GetTime()
            NS.setLootMethod(g.was)
            log("loot", "reverted to " .. NS.lootMethodName(g.was))
        end
    elseif not g and not ours and after and pendingCount() == 0 then
        local curLoot = NS.getLootMethod()
        if curLoot == NS.LOOT_FFA then
            -- Restore what the player used before the swap group, not a fixed method.
            local back = (was ~= nil and was ~= NS.LOOT_FFA) and was or NS.LOOT_GROUP
            lootCallAt = GetTime()
            NS.setLootMethod(back)
            log("loot", "reverted post-swap group to " .. NS.lootMethodName(back))
        end
    end
end

function NS.hostLootLook(g)
    NS.after(CFG.LOOT_LOOK, function()
        if lootGroup ~= g or g.back or not IsInGroup() or not UnitIsGroupLeader("player") then return end
        local curLoot = NS.getLootMethod()
        if curLoot == NS.LOOT_FFA or curLoot == nil then return end
        if hosting and not lootBlocked and (g.asks or 0) < 3 then
            lootCallAt = GetTime()
            g.askedAt, g.asks = lootCallAt, (g.asks or 0) + 1
            NS.setLootMethod(NS.LOOT_FFA)
        end
    end)
end

local function removeHosted(why)
    local members = NS.groupMembers() or {}
    if #members == 0 or not UnitIsGroupLeader("player") then return 0 end
    local n = 0
    for _, raw in ipairs(members) do
        local name = normalizeName(raw)
        if hosted[name] then
            NS.uninviteUnit(raw)
            hosted[name], came[name], pending[name] = nil, nil, nil
            n = n + 1
            log("kick", name, why)
        end
    end
    return n
end

function NS.hostKick()
    local n = removeHosted("/lw kick")
    NS.say(n == 0 and L["Nobody to remove."] or string.format(L["Removed %d guest(s)."], n))
end

function NS.hostSetHosting(on, quiet)
    hosting = on and true or false
    if LayerWeaverDB then
        LayerWeaverDB.hosting = hosting
        LayerWeaverDB.hostOn = nil -- manual choice cancels post-swap countdown
    end
    log("hosting", hosting and "on" or "off")
    if not hosting then
        local n = removeHosted("host off")
        if n > 0 and not quiet then NS.say(string.format(L["Host off. Removed %d guest(s) LayerWeaver invited."], n)) end
    end
    if NS.sendJoins then NS.sendJoins() end
    if NS.onRefresh then NS.onRefresh() end
    onHostingChanged(hosting)
end

-- Host for ON_FOR after a swap when hosting was off before it.
function NS.hostOnAfterSwap()
    if hosting then return end
    hosting = true
    if LayerWeaverDB then
        LayerWeaverDB.hosting = true
        LayerWeaverDB.hostOn = { who = NS.fullName("player"), left = CFG.ON_FOR }
    end
    onTickAt = nil
    log("hosting", "on", "auto for " .. CFG.ON_FOR .. " s after swap")
    if NS.onRefresh then NS.onRefresh() end
    onHostingChanged(true)
end

function NS.hostAutoClock()
    local o = hosting and LayerWeaverDB and LayerWeaverDB.hostOn
    if type(o) ~= "table" or o.who ~= NS.playerFullName() or type(o.left) ~= "number" or o.left <= 0 then return nil end
    return NS.formatClock(math.min(o.left, CFG.ON_FOR))
end

-- Runs every second. Names go once they can no longer decide anything, or a
-- long session keeps every name it has seen.
local function pruneHostState(now)
    for name, at in pairs(sameAt) do
        if now - at >= CFG.SAME_GAP then sameAt[name] = nil end
    end
    for name, e in pairs(seenBy) do
        if now - e.at > CFG.NOTE_FRESH then seenBy[name] = nil end
    end
    for name, claim in pairs(claims) do
        local at = type(claim) == "table" and claim.at
        if type(at) ~= "number" or now - at > CFG.CLAIM_KEEP then claims[name] = nil end
    end
    for name, h in pairs(NS.heardFrom) do
        if type(h) ~= "table" or type(h.at) ~= "number" or now - h.at > CFG.HEARD_KEEP then NS.heardFrom[name] = nil end
    end
    -- laterHeard is not swept. Each entry has its own SETTLE_AFTER timer.
    for name, at in pairs(quietNames) do
        if not guestSince[name] and now - at > CFG.QUIET_FOR * 2 then quietNames[name] = nil end
    end
    for name, at in pairs(lastInvite) do
        if now - at > CFG.LATE_ACCEPT then lastInvite[name] = nil end
    end
    -- A player invited who never joined or refused leaves once the invite is old.
    for name in pairs(hosted) do
        if not guestSince[name] and not pending[name] and not (lastInvite[name] and now - lastInvite[name] <= CFG.LATE_ACCEPT) then
            hosted[name], came[name] = nil, nil
        end
    end
    for name, at in pairs(movedBy) do
        if now - at > CFG.MOVED_FOR then movedBy[name] = nil end
    end
    for name, at in pairs(requestedAt) do
        if now - at > CFG.REQUEST_KEEP then
            requestedAt[name] = nil
            -- A player who asks again later counts as a new asker.
            askers[name] = nil
        end
    end
    for name, note in pairs(notes) do
        if type(note) ~= "table" then
            notes[name] = nil
        else
            local stamp = note.at or 0
            if (note.zoneAt or 0) > stamp then stamp = note.zoneAt end
            if (note.posAt or 0) > stamp then stamp = note.posAt end
            if now - stamp > CFG.NOTE_KEEP then notes[name] = nil end
        end
    end
end

function NS.hostTick()
    local now = GetTime()
    pruneHostState(now)
    local o = LayerWeaverDB and LayerWeaverDB.hostOn
    if type(o) ~= "table" then
        onTickAt = nil
        return
    end
    local last = onTickAt
    onTickAt = now
    if o.who ~= NS.playerFullName() or type(o.left) ~= "number" then return end
    if not hosting then
        LayerWeaverDB.hostOn = nil
        return
    end
    if o.left > CFG.ON_FOR then o.left = CFG.ON_FOR end
    if last and o.left > 0 and NS.hostCanInvite() then o.left = o.left - math.min(now - last, 5) end
    if o.left > 0 then return end
    if IsInGroup() or pendingCount() > 0 or ownAskWaiting() then return end
    hosting = false
    LayerWeaverDB.hosting = false
    LayerWeaverDB.hostOn = nil
    log("hosting", "off", "post-swap timer complete")
    if NS.requestSetNotice then NS.requestSetNotice(L["Host is off again, as before your swap."], 10) end
    if NS.onRefresh then NS.onRefresh() end
    onHostingChanged(false)
end

function NS.hostIsHosting()
    return hosting
end

-- One reading of the host state for every view, in priority order.
-- Returns "off", "paused" with the reason, "auto" with the clock, or "on".
function NS.hostState()
    if not hosting then return "off" end
    local why = NS.hostPauseReason()
    if why then return "paused", why end
    local clock = NS.hostAutoClock()
    if clock then return "auto", clock end
    return "on"
end
function NS.hostStats()
    return stats
end
function NS.hostNotes()
    return notes
end
function NS.hostSetLootBlocked()
    lootBlocked = true
end

function NS.hostSetOwnAskWaiting(fn)
    ownAskWaiting = fn
end

-- Hooks for Anarchy and the panel, called after an invite and when hosting
-- toggles. Host still owns every invite.
function NS.hostSetInviteSent(fn)
    onInviteSent = fn
end
function NS.hostAddHostingListener(fn)
    hostingListeners[#hostingListeners + 1] = fn
end

function NS.hostOnCombat(event)
    local now = GetTime()
    local inFight = NS.inCombat()
    if event == "PLAYER_REGEN_DISABLED" then
        inFight = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inFight = false
    end
    if inFight then
        fighting, foughtAt = true, now
    elseif fighting then
        fighting, foughtAt = false, now
    end
end

function NS.hostKeep()
    if not LayerWeaverDB then return end
    local now = GetTime()
    local k = { who = NS.fullName("player"), at = time(), sent = {}, invited = {}, movedBy = {} }
    for _, t in ipairs(sentTimes) do
        if now - t < CFG.HOST_WINDOW then k.sent[#k.sent + 1] = now - t end
    end
    for name, t in pairs(lastInvite) do
        if now - t < CFG.PLAYER_COOLDOWN then k.invited[name] = now - t end
    end
    for name, t in pairs(movedBy) do
        if now - t < CFG.MOVED_FOR then k.movedBy[name] = now - t end
    end
    local g = lootGroup
    if g and g.ffa and not g.back and IsInGroup() then
        local guests = {}
        for name in pairs(guestSince) do
            guests[#guests + 1] = name
        end
        k.loot = { was = g.was, guests = guests }
    end
    LayerWeaverDB.hostKept = k
end

function NS.hostUnkeep()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    local k = db.hostKept
    db.hostKept = nil
    if type(k) ~= "table" or k.who ~= NS.fullName("player") or type(k.at) ~= "number" then return end
    local now, gone = GetTime(), time() - k.at
    if gone < 0 then return end
    -- Every field is saved data, so ages must be non-negative numbers and names
    -- non-empty strings.
    local function age(v)
        return type(v) == "number" and v >= 0
    end
    local function named(v)
        return type(v) == "string" and v ~= ""
    end
    for _, a in ipairs(type(k.sent) == "table" and k.sent or {}) do
        if age(a) and a + gone < CFG.HOST_WINDOW then sentTimes[#sentTimes + 1] = now - a - gone end
    end
    table.sort(sentTimes)
    for name, a in pairs(type(k.invited) == "table" and k.invited or {}) do
        if named(name) and age(a) and a + gone < CFG.PLAYER_COOLDOWN then lastInvite[name] = now - a - gone end
    end
    for name, a in pairs(type(k.movedBy) == "table" and k.movedBy or {}) do
        if named(name) and age(a) and a + gone < CFG.MOVED_FOR then movedBy[name] = now - a - gone end
    end
    local l = k.loot
    if type(l) == "table" and type(l.guests) == "table" and gone <= CFG.HOST_KEPT_TTL then
        -- The old method is restored later through SetLootMethod, so it must be
        -- one of the known method numbers.
        local was = NS.isLootMethod(l.was) and l.was or nil
        local guests = {}
        for _, g in ipairs(l.guests) do
            if named(g) then guests[#guests + 1] = g end
        end
        lootKept = { was = was, guests = guests }
    end
end

function NS.hostLoadDB()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    hosting = db.hosting ~= false
    -- A rest is only checked when that guest asks again, so expired ones are
    -- dropped here or they stay in the saved file for good.
    if type(db.rest) == "table" then
        for name, e in pairs(db.rest) do
            if type(e) ~= "table" then
                db.rest[name] = nil
            else
                hostIsResting(name)
            end
        end
    elseif db.rest ~= nil then
        db.rest = nil
    end
    NS.hostUnkeep()
end

function NS.hostOnEnterWorld(isInitialLogin)
    if isInitialLogin then
        if LayerWeaverDB then LayerWeaverDB.hostOn = nil end
        -- "host off" lasts one session. A fresh login hosts again.
        if not hosting then
            hosting = true
            if LayerWeaverDB then LayerWeaverDB.hosting = true end
            log("hosting", "on", "new login")
            onHostingChanged(true)
        end
    end
    if lootKept then NS.after(1.5, function()
        NS.hostOnRoster()
    end) end
end
