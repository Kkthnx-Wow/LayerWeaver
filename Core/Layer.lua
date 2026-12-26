-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Layer detection and the zone move cap.
-- A creature GUID carries the server and zone UID of its layer. From
-- PRIVATE_BUILD on Forever only the server part is shared between players.
-- Two creatures must agree before a reading counts, except in the calm
-- windows and the forced nameplate read, where one is enough.
-- The cap allows CAP_TOTAL moves per zone per hour, kept as wall-clock
-- timestamps per zone name.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local strsplit, strmatch, strbyte, GetTime = strsplit, string.match, string.byte, GetTime

-- The first bytes of "Creature" and "Vehicle", the only GUIDs that carry a layer.
local BYTE_C, BYTE_V = 67, 86

-- The part of a layer id that players on one layer share.
local function layerKey(id)
    if not NS.FOREVER or type(id) ~= "string" then return id end
    return strmatch(id, "^(%d+)%-") or id
end

local function layerSame(a, b)
    if a == nil or b == nil then return false end
    return a == b or layerKey(a) == layerKey(b)
end

-- The "server-zoneUID" layer id a creature GUID carries, or nil for any
-- other GUID. Player GUIDs are common, so they leave before the split.
local function guidLayerId(guid)
    if isSecret(guid) or type(guid) ~= "string" then return nil end
    local first = strbyte(guid, 1)
    if first ~= BYTE_C and first ~= BYTE_V then return nil end
    local kind, _, server, _, zoneUID = strsplit("-", guid)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not server or not zoneUID then return nil end
    return server .. "-" .. zoneUID
end

local _isPrivate
local function isPrivate()
    if _isPrivate == nil then
        _isPrivate = false
        if NS.FOREVER and type(GetBuildInfo) == "function" then
            local ok, _, build = pcall(GetBuildInfo)
            _isPrivate = ok and (tonumber(build) or 0) >= NS.PRIVATE_BUILD
        end
    end
    return _isPrivate
end

-- A to Z, then plain numbers from 27.
local function letterFor(n)
    if n <= 26 then return string.char(64 + n) end
    return tostring(n)
end

-- layers[id] = { id, key, n, letter, zone, first, last, nwb }
-- id is "server-zoneUID", n orders the letters, first and last are time()
-- stamps and nwb is the NovaWorldBuffs number on Classic.

local LAYER_TTL = 3600 -- a layer unseen this long is pruned
local LAYER_N_MAX = 999 -- a saved layer number above this is corrupt

local layers = {}
local layerCount = 0
local listRev = 0 -- bumps when the known-layer set changes
local function bumpList()
    listRev = listRev + 1
end

-- Reuse a known id with the same key and zone, so its letter stays stable.
local function canonId(id)
    if not NS.FOREVER or id == nil or layers[id] then return id end
    local zone = NS.playerZoneName()
    local key = layerKey(id)
    for other, l in pairs(layers) do
        if l.zone == zone and l.key == key then return other end
    end
    return id
end

local function entryFor(id)
    id = canonId(id)
    local l = layers[id]
    if not l then
        layerCount = layerCount + 1
        l = { id = id, key = layerKey(id), n = layerCount, letter = letterFor(layerCount), zone = NS.playerZoneName(), first = time(), last = time() }
        layers[id] = l
        bumpList()
    end
    return l, id
end

local function pruneOld()
    local now = time()
    local removed = false
    for id, l in pairs(layers) do
        if now - l.last > LAYER_TTL then
            layers[id] = nil
            removed = true
        end
    end
    if removed then bumpList() end
end

local current = nil -- full id, nil while unknown
local currentSince = 0 -- GetTime() when current was set
local loginAt = 0 -- GetTime() at ADDON_LOADED
local joinedGroupAt = -1000 -- last group join, for the NWB cooldown
local evictAt = nil -- when the server's announced eviction lands
local keptLayer = nil -- the layer saved across a /reload, until applied

-- On a private build, the layer a host just moved us to, for the "(new)" mark.
local taken = nil

local NWB_WAIT, NWB_JOIN_COOLDOWN = 20, 180

-- Two of the last VOTES creature ids must agree, or one inside a calm window.
local VOTES = 5
local votes = {}
local voted = {} -- [guid] = layer id; each creature counts once
local VOTED_MAX = 400 -- creature GUIDs are unique per login, so the set is capped

-- Creatures in view at a shard transfer may carry the old layer's id for
-- STALE_FOR seconds.
local STALE_FOR = 10
local SHARD_QUIET = 3 -- after this, one creature not seen at the transfer is enough

local stale = nil -- { untilAt, guid }
local shardSeen = nil
local borderSeen = nil

local lastShardAt = -1000
local readBy = nil
local currentZone = nil

-- Built once so a scan never concatenates unit tokens.
local NAMEPLATES = {}
for i = 1, 40 do
    NAMEPLATES[i] = "nameplate" .. i
end

local EXTRA_UNITS = { "target", "mouseover" }

local voteCount = 0
local function resetVotes()
    votes, voted, voteCount = {}, {}, 0
end

-- Every GUID in view now plus every one counted this session.
local function visibleGuids()
    local guids = {}
    for guid in pairs(voted) do
        guids[guid] = true
    end
    for i = 1, 40 do
        local g = UnitGUID(NAMEPLATES[i])
        if g and not isSecret(g) and type(g) == "string" then guids[g] = true end
    end
    for i = 1, #EXTRA_UNITS do
        local g = UnitGUID(EXTRA_UNITS[i])
        if g and not isSecret(g) and type(g) == "string" then guids[g] = true end
    end
    return guids
end

local function markStale(secs)
    if not current then return end
    stale = { untilAt = GetTime() + (secs or STALE_FOR), guid = visibleGuids() }
end

local function markShard()
    shardSeen = visibleGuids()
end
NS.Layer_markShard = markShard

local CAP_MOVES = NS.CAP_TOTAL
local CAP_WINDOW = 3600

-- cap[zoneName] = time() stamps of the moves in that zone
local cap = {}

local function capKey()
    return NS.playerZoneName() or "?"
end

local function pruneCapList(list, now)
    local write = 0
    for i = 1, #list do
        local t = list[i]
        if type(t) == "number" and now - t < CAP_WINDOW then
            write = write + 1
            list[write] = t
        end
    end
    for i = write + 1, #list do
        list[i] = nil
    end
    return write
end

local function capRecord()
    local key = capKey()
    local now = time()
    local list = cap[key]
    if not list then
        list = {}
        cap[key] = list
    else
        pruneCapList(list, now)
    end
    list[#list + 1] = now
    NS.log("capMove", key, #list .. " of " .. CAP_MOVES)
end

-- Moves left in this zone, and the seconds until one frees up when none are.
function NS.capStatus()
    local key = capKey()
    local list = cap[key]
    if not list or #list == 0 then return CAP_MOVES, nil end
    local now = time()
    -- Nothing expired while the oldest move is still inside the window.
    if now - list[1] >= CAP_WINDOW then
        if pruneCapList(list, now) == 0 then
            cap[key] = nil
            return CAP_MOVES, nil
        end
    end
    local remaining = math.max(0, CAP_MOVES - #list)
    local resetIn
    -- With extra stamps stored, a slot frees when the cap's own oldest expires.
    if remaining <= 0 then resetIn = CAP_WINDOW - (now - list[#list - CAP_MOVES + 1]) end
    return remaining, resetIn
end

function NS.capAtLimit()
    local remaining = NS.capStatus()
    return remaining <= 0
end

function NS.capZoneName()
    return capKey()
end

function NS.layerCurrent()
    return current
end
function NS.layerIsPrivate()
    return isPrivate()
end

function NS.layerSame(a, b)
    return layerSame(a, b)
end

function NS.layerOurs(id)
    return layerSame(id, current)
end

-- The letter, or the NovaWorldBuffs number on Classic, that names a layer.
function NS.layerMark(id)
    local l = id and (layers[id] or layers[canonId(id)])
    if not l then return nil end
    if l.nwb and not NS.FOREVER then return tostring(l.nwb) end
    return l.letter
end

function NS.layerLabel(id)
    local mark = NS.layerMark(id)
    if not mark then return L["Unknown layer"] end
    return string.format(L["Layer %s"], mark)
end

-- On a private build a fresh swap's letter means nothing until the next read,
-- so the layer is marked new. The second result says whether it is.
function NS.layerTitle(id)
    local label = NS.layerLabel(id)
    if isPrivate() and taken and id and current and layerSame(id, current) then return string.format(L["%s (new)"], label), true end
    return label, false
end

-- Text, state, the new-layer flag and the bare mark that every view shows,
-- so they agree. The state is "instance", "flight", "layer", "nwb" or "none".
function NS.layerStatusText(empty)
    local inst = NS.inInstance()
    if inst then return inst, "instance", false end
    if NS.inFlight() then return L["In flight"], "flight", false end
    local cur = NS.layerCurrent()
    if cur then
        local text, isNew = NS.layerTitle(cur)
        return text, "layer", isNew, NS.layerMark(cur)
    end
    -- NWB's number reads better than "Detecting..." until a real read lands.
    local nwb = NS.nwbLayer()
    if nwb then return string.format(L["Layer %s"], nwb), "nwb", false, tostring(nwb) end
    return empty or L["Detecting..."], "none", false
end

-- The tooltip line for a creature, and whether it shares our layer. Nil for
-- anything that carries no layer.
function NS.layerTooltipText(guid)
    local id = guidLayerId(guid)
    if not id or NS.inInstance() then return nil end
    if current and layerSame(id, current) then return string.format(L["%s (yours)"], NS.layerLabel(current)), true end
    local mark = NS.layerMark(id)
    if mark then return string.format(L["Layer %s"], mark), false end
    return current and L["Another layer"] or L["Unknown layer"], false
end

-- Changes whenever the layer set does. The panel re-sorts only then.
function NS.layerRevision()
    return listRev
end

-- A new list in letter order. The entries themselves are shared.
function NS.layerList()
    local out = {}
    for _, l in pairs(layers) do
        out[#out + 1] = l
    end
    table.sort(out, function(a, b)
        return a.n < b.n
    end)
    return out
end

-- Classic only. Tag the current layer with NWB's number once we have stood
-- on it NWB_WAIT seconds and NWB's own post-join delay has passed.
local function noteNwb()
    if NS.FOREVER then return end
    local n = NS.nwbLayer()
    local l = n and current and layers[current]
    if not l or l.nwb == n then return end
    local now = GetTime()
    if now - currentSince < NWB_WAIT or now - joinedGroupAt < NWB_JOIN_COOLDOWN then return end
    -- One layer per number in a zone.
    for id, other in pairs(layers) do
        if not layerSame(id, current) and other.nwb == n and other.zone == l.zone then other.nwb = nil end
    end
    l.nwb = n
end

function NS.layerOnJoinedGroup()
    joinedGroupAt = GetTime()
    if not NS.FOREVER then resetVotes() end
end

function NS.layerOnEvict(secs)
    evictAt = (type(secs) == "number" and secs > 0) and (GetTime() + secs) or nil
end

function NS.layerEvictLeft()
    if not evictAt then return nil end
    local left = evictAt - GetTime()
    if left <= 0 then return 0 end
    return left
end

function NS.layerClearEvict()
    evictAt = nil
end

-- After a login or zone change the plates go on for a moment, since friendly
-- NPCs show none by default. The player's own settings come straight back.
local PLATES_FOR, PLATES_RETRY = 0.35, 10
local forcing, forceAt = false, -1000
local wasFlight = false
local savedFriends, savedEnemies

local function cvarGet(name)
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    if type(getter) ~= "function" then return nil end
    local ok, value = pcall(getter, name)
    if not ok or isSecret(value) or type(value) ~= "string" then return nil end
    return value
end

local function cvarSet(name, value)
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    if type(setter) ~= "function" then return false end
    return pcall(setter, name, value) and true or false
end

-- A restore combat held back. LayerWeaverDB.platesSaved keeps it across a reload.
local restoreWaiting = false

local function putPlatesBack()
    local ok = true
    if savedFriends and not cvarSet("nameplateShowFriends", savedFriends) then ok = false end
    if savedEnemies and not cvarSet("nameplateShowEnemies", savedEnemies) then ok = false end
    -- A refused write keeps the saved copy, so the next login tries again.
    if not ok then
        NS.log("plates", "restore failed")
        return
    end
    savedFriends, savedEnemies = nil, nil
    restoreWaiting = false
    if type(LayerWeaverDB) == "table" then LayerWeaverDB.platesSaved = nil end
end

-- Logout and login both call this, so forced plates never outlive a session.
-- Nameplate settings may refuse a change in combat, so it waits for the end.
function NS.Layer_forceRestore()
    if not forcing and not restoreWaiting then return end
    forcing = false
    if NS.inCombat() then
        restoreWaiting = true
        -- The tick calls this every second in combat, so the saved copy is written once.
        if type(LayerWeaverDB) == "table" and type(LayerWeaverDB.platesSaved) ~= "table" then LayerWeaverDB.platesSaved = { friends = savedFriends, enemies = savedEnemies } end
        return
    end
    putPlatesBack()
end

local function scanPlates()
    NS.layerScanVisible("plates")
end

local function forceScan(why)
    -- A new read would save the forced state over a held restore.
    if forcing or restoreWaiting or current ~= nil then return end
    if NS.inCombat() or NS.inInstance() or NS.inFlight() then return end
    local now = GetTime()
    if now - forceAt < PLATES_RETRY then return end
    forceAt = now

    savedFriends = cvarGet("nameplateShowFriends")
    savedEnemies = cvarGet("nameplateShowEnemies")
    if not savedFriends and not savedEnemies then
        NS.log("plates", "no cvar access")
        return
    end

    -- Saved first, so a disconnect during the read still restores at login.
    if type(LayerWeaverDB) == "table" then LayerWeaverDB.platesSaved = { friends = savedFriends, enemies = savedEnemies } end
    local shown = false
    if savedFriends and savedFriends ~= "1" then shown = cvarSet("nameplateShowFriends", "1") or shown end
    if savedEnemies and savedEnemies ~= "1" then shown = cvarSet("nameplateShowEnemies", "1") or shown end
    if not shown then
        savedFriends, savedEnemies = nil, nil
        if type(LayerWeaverDB) == "table" then LayerWeaverDB.platesSaved = nil end
        return
    end

    forcing = true
    NS.log("plates", why or "scan")
    NS.after(PLATES_FOR, function()
        if not forcing then return end
        -- A read error must not leave the plates forced.
        xpcall(scanPlates, NS.reportError)
        NS.Layer_forceRestore()
    end)
end

NS.layerForceScan = forceScan

function NS.layerForceSoon(why)
    NS.after(1, function()
        forceScan(why)
    end)
end

local onLayerChanged -- set by LayerWeaver.lua

local function setCurrent(id)
    local zoneNow = NS.playerZoneName()
    if layerSame(id, current) then
        local l = current and layers[current]
        if l then
            -- Standing on a layer keeps it fresh, or a long stay would let
            -- the hourly prune drop it on the next change.
            l.last = time()
            if zoneNow and currentZone ~= zoneNow then
                l.zone = zoneNow
                currentZone = zoneNow
                bumpList() -- the zone field is part of the display sort
            end
        end
        return
    end
    taken = nil -- callers that set it do so after this call

    pruneOld()

    local now = GetTime()
    local l, canonicId = entryFor(id)
    id = canonicId
    l.last = time()
    if l.zone ~= zoneNow then
        l.zone = zoneNow
        bumpList() -- the zone field is part of the display sort
    end

    local from = current
    current = id
    currentSince = now
    currentZone = zoneNow

    NS.log("layer", id, l.letter, from, readBy or "?")

    if onLayerChanged then onLayerChanged(id, l, from) end
end

local BORDER_QUIET = 15 -- seconds after a zone border to trust new creatures

-- The scan that is running, so the log names it instead of "event".
local scanLabel = nil

-- The log label, built only when a sighting changes the layer.
local function sightLabel(unit, one)
    local by = (type(unit) == "string" and string.find(unit, "^nameplate") and "nameplate" or tostring(unit or "?")) .. " " .. (scanLabel or "event")
    if one then by = by .. ", one creature" end
    return by
end

-- Count one creature sighting. given is a GUID already read from chat.
function NS.layerObserve(unit, given)
    if not given and (isSecret(unit) or type(unit) ~= "string") then return end
    local guid = given or UnitGUID(unit)
    if isSecret(guid) or type(guid) ~= "string" then return end
    -- A counted creature keeps its parsed id, so repeat sightings skip the split.
    local id = voted[guid]
    if not id then
        id = guidLayerId(guid)
        if not id then return end
    end
    -- Dungeon and battleground creatures carry the instance's ids, not a layer.
    if NS.inInstance() then return end

    -- Skip totems and guardians. A counted GUID passed this check already.
    local alreadyVoted = voted[guid] ~= nil
    if not given and not alreadyVoted and type(UnitPlayerControlled) == "function" then
        local ok, pc = pcall(UnitPlayerControlled, unit)
        if ok and not isSecret(pc) and pc == true then return end
    end

    if stale and GetTime() < stale.untilAt and stale.guid[guid] then return end

    local now = GetTime()
    local sinceShard = now - lastShardAt
    local sinceBorder = now - (NS.borderAt or -1000)
    -- A forced read trusts one creature, since a quiet zone may hold only one.
    local calm = (forcing or ((sinceShard >= STALE_FOR or (sinceShard >= SHARD_QUIET and not (shardSeen and shardSeen[guid]))) and sinceBorder >= BORDER_QUIET))
        and not (stale and now < stale.untilAt and stale.guid[guid])
        and not (borderSeen and borderSeen[guid])

    if voted[guid] then
        -- A second sighting of one creature is enough while calm and unknown.
        if current == nil and calm then
            readBy = sightLabel(unit, true)
            setCurrent(canonId(id))
            readBy = nil
        end
        return
    end

    voted[guid] = id
    voteCount = voteCount + 1
    if voteCount > VOTED_MAX then
        -- Forget who voted but keep the votes, so a read halfway to agreement survives.
        voted, voteCount = { [guid] = id }, 1
    end
    votes[#votes + 1] = id
    if #votes > VOTES then table.remove(votes, 1) end

    local count = 0
    for _, v in ipairs(votes) do
        if layerSame(v, id) then count = count + 1 end
    end

    local enough = count >= 2 or (count >= 1 and calm and current == nil)
    if enough then
        -- Most agreeing sightings confirm the layer we already have.
        if not layerSame(id, current) then readBy = sightLabel(unit) end
        setCurrent(canonId(id))
        readBy = nil
    end
end

-- Returns true when it read or restored a layer.
function NS.layerTick()
    if restoreWaiting then NS.Layer_forceRestore() end
    noteNwb()
    if keptLayer and keptLayer.reload then NS.layerRestoreOwn() end
    local flight = NS.inFlight()
    if wasFlight and not flight and current == nil then
        -- A zone change on a taxi skipped the forced read, so read on landing.
        wasFlight = false
        forceScan("landing")
        return true
    end
    wasFlight = flight
    if current == nil and not NS.inCombat() and not NS.inInstance() and not flight then
        local sinceBorder = GetTime() - (NS.borderAt or -1000)
        if sinceBorder >= BORDER_QUIET then
            NS.layerScanVisible("poll")
            return true
        end
    end
    return false
end

function NS.layerScanVisible(scanBy)
    scanLabel = scanBy or "scan"
    for i = 1, 40 do
        NS.layerObserve(NAMEPLATES[i])
    end
    NS.layerObserve("target")
    NS.layerObserve("mouseover")
    scanLabel = nil
end

NS.borderAt = nil

function NS.layerOnBorder()
    local now = GetTime()
    local zone = NS.playerZoneName()
    -- Ignore the login's own zone events and same-zone moves.
    if now - loginAt < 5 or (currentZone and zone and currentZone == zone) then return end
    NS.borderAt = now
    borderSeen = visibleGuids()
    resetVotes()
    current = nil
    currentZone = nil
    NS.log("border", zone or "?")
    -- Each border earns its own read, outside the retry gate.
    forceAt = -1000
end

function NS.layerOnShardTransfer()
    lastShardAt = GetTime()
    evictAt = nil
    markShard()
    markStale()
    resetVotes()
    current = nil
    currentZone = nil
    NS.log("shard", "transfer")
end

-- Called by Request once a move is confirmed.
function NS.layerOnSwapWorked(newId, fromId, joinedAt, _, wantId)
    capRecord()
    taken = current or newId
    NS.lifetimeAdd("swaps")
    NS.log("swapped", fromId, newId, string.format("%.1f s after joining%s", GetTime() - (joinedAt or GetTime()), wantId and (", asked for " .. NS.layerLabel(wantId)) or ""))
end

-- On a private build the current layer cannot be read back after a /reload,
-- so it is kept briefly in SavedVariables.
local KEPT_MAX_AGE = 120 -- longest a /reload may take
local KEPT_FOR = 15 -- seconds after login the kept layer may still apply

function NS.layerKeepOwn()
    if not (current and isPrivate()) then
        LayerWeaverDB.ownLayer = nil
        return
    end
    LayerWeaverDB.ownLayer = {
        id = current,
        zone = NS.playerZoneName(),
        who = NS.fullName("player"),
        at = time(),
        taken = (taken and layerSame(taken, current)) and true or nil,
    }
end

function NS.layerDropKept(why)
    if not keptLayer then return end
    keptLayer = nil
    if why then NS.log("kept", "dropped", why) end
end

function NS.layerRestoreOwn()
    local k = keptLayer
    if not k or not k.reload then return end
    if GetTime() - loginAt > KEPT_FOR then
        NS.layerDropKept("too late")
        return
    end
    local zone = NS.playerZoneName()
    if not zone or zone ~= k.zone then return end
    if layerSame(k.id, current) then
        keptLayer = nil
        return
    end
    keptLayer = nil
    readBy = "kept across reload"
    setCurrent(canonId(k.id))
    taken = k.taken and current or nil
    readBy = nil
end

function NS.layerMarkReload()
    if keptLayer then keptLayer.reload = true end
end

function NS.layerLoadDB()
    loginAt = GetTime()
    NS.invalidatePlayerName()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end

    -- Saved data is untrusted. Keep only zone names with stamps from the last
    -- hour, so zones left long ago drop out of the file.
    if type(db.cap) == "table" then
        local now = time()
        local kept = {}
        for zone, list in pairs(db.cap) do
            if type(zone) == "string" and type(list) == "table" then
                local moves = {}
                for i = 1, #list do
                    local t = list[i]
                    if type(t) == "number" and t <= now and now - t < CAP_WINDOW then moves[#moves + 1] = t end
                end
                if #moves > 0 then kept[zone] = moves end
            end
        end
        cap = kept
    end

    -- A restore left by a reload in combat. Only "0" and "1" are valid values.
    local plates = db.platesSaved
    if type(plates) == "table" then
        local f = (plates.friends == "0" or plates.friends == "1") and plates.friends or nil
        local e = (plates.enemies == "0" or plates.enemies == "1") and plates.enemies or nil
        if f or e then
            savedFriends, savedEnemies, restoreWaiting = f, e, true
        else
            db.platesSaved = nil
        end
    elseif plates ~= nil then
        db.platesSaved = nil
    end

    -- Consume the kept layer. Entering the world marks it valid only on a reload.
    local own = db.ownLayer
    db.ownLayer = nil
    if type(own) == "table" and type(own.id) == "string" and type(own.at) == "number" and own.who == NS.fullName("player") and time() - own.at <= KEPT_MAX_AGE and time() >= own.at then
        keptLayer = own
    end

    -- Repair every field the UI reads, since a saved file can hold anything.
    if type(db.layers) == "table" then
        local now = time()
        local function fresh(id, l)
            return type(id) == "string" and type(l) == "table" and type(l.last) == "number" and l.last <= now and now - l.last <= LAYER_TTL
        end
        local function savedN(l)
            return (type(l.n) == "number" and l.n > 0 and l.n <= LAYER_N_MAX) and math.floor(l.n) or nil
        end
        -- New numbers start above every saved one, so a renumbered entry
        -- never takes a letter another entry still holds.
        for id, l in pairs(db.layers) do
            local n = fresh(id, l) and savedN(l)
            if n and n > layerCount then layerCount = n end
        end
        local used = {}
        for id, l in pairs(db.layers) do
            if fresh(id, l) then
                local n = savedN(l)
                local renumbered = not n or used[n]
                if renumbered then
                    layerCount = layerCount + 1
                    n = layerCount
                end
                used[n] = true
                l.id = id
                l.key = layerKey(id)
                l.n = n
                -- A renumbered entry gets the letter of its new number.
                l.letter = (not renumbered and type(l.letter) == "string" and l.letter ~= "" and #l.letter <= 3) and l.letter or letterFor(n)
                l.zone = (type(l.zone) == "string" and l.zone ~= "") and l.zone or nil
                l.nwb = (type(l.nwb) == "number" and l.nwb >= 1 and l.nwb <= NS.NWB_MAX) and math.floor(l.nwb) or nil
                layers[id] = l
            end
        end
        bumpList()
    end
end

function NS.layerSaveDB()
    if current and layers[current] then layers[current].last = time() end
    NS.layerKeepOwn()
    LayerWeaverDB.layers = layers
    LayerWeaverDB.cap = cap
end

function NS.layerSetChangedCallback(fn)
    onLayerChanged = fn
end

-- Read-only for other modules.
NS.layers = layers
