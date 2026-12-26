-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Shared guards, name and zone helpers, the saved log and small caches.

local _, NS = ...

NS.CAP_TOTAL = 10

NS.MEDIA = "Interface\\AddOns\\LayerWeaver\\Media\\"

-- FRIZQT__.TTF is missing on zhCN and koKR, so the client's own font wins.
NS.FONT = "Fonts\\FRIZQT__.TTF"
if type(GameFontNormal) == "table" and type(GameFontNormal.GetFont) == "function" then
    local path = GameFontNormal:GetFont()
    if type(path) == "string" and path ~= "" then NS.FONT = path end
end

local TOC = (type(GetBuildInfo) == "function" and select(4, GetBuildInfo())) or 16001
NS.FOREVER = TOC >= 16000 and TOC < 20000
NS.TBC = TOC >= 20000 and TOC < 30000
NS.CLASSIC = TOC < 16000

-- From this Forever build each creature GUID is unique per login.
NS.PRIVATE_BUILD = 71037

-- A secret value must never be compared, indexed or used in arithmetic.
local issecretvalue = issecretvalue
local function isSecret(v)
    if type(issecretvalue) ~= "function" then return false end
    local ok, s = pcall(issecretvalue, v)
    return ok and s == true
end
NS.isSecret = isSecret

-- A guarded call's error still reaches the error handler.
function NS.reportError(err)
    local handler = type(geterrorhandler) == "function" and geterrorhandler()
    if type(handler) == "function" then handler(err) end
end

-- CHAT_MSG_ADDON delivers only registered prefixes, so each is registered at load.
function NS.registerPrefix(prefix)
    local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    if type(reg) == "function" then pcall(reg, prefix) end
end

-- The chat filter API has two names across clients.
function NS.addChatFilter(event, fn)
    local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
    if type(add) ~= "function" then return false end
    return (pcall(add, event, fn))
end

-- System lines can wrap a name in brackets.
function NS.stripBrackets(name)
    return (string.gsub(name, "^%[(.*)%]$", "%1"))
end

-- fn(...) through pcall, or nil when it fails or returns a secret.
local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or isSecret(v) then return nil end
    return v
end
NS.safeCall = safeCall

local function safeNum(fn, ...)
    local v = safeCall(fn, ...)
    return (type(v) == "number") and v or nil
end
NS.safeNum = safeNum

local function safeStr(fn, ...)
    local v = safeCall(fn, ...)
    return (type(v) == "string" and v ~= "") and v or nil
end
NS.safeStr = safeStr

-- The realm cannot change while logged in, and every Classic chat sender
-- passes through withRealm, so it is read once.
local cachedRealm
local function realmName()
    if cachedRealm == nil then cachedRealm = safeStr(GetNormalizedRealmName) end
    return cachedRealm
end

-- Classic and TBC names carry "-Realm". Forever names never do.
local function withRealm(name)
    if NS.FOREVER then return name end
    if type(name) ~= "string" or name == "" then return name end
    if string.find(name, "-", 1, true) then return name end
    local realm = realmName()
    return realm and (name .. "-" .. realm) or name
end

-- Forever's first name and surname separator is a client constant.
local cachedSep
local function surnameSep()
    if cachedSep == nil then
        local c = Constants and Constants.CharacterNameSeparatorConsts
        local sep = c and c.CHARACTERNAME_SURNAME_SEPARATOR
        cachedSep = (type(sep) == "string" and sep ~= "") and sep or " "
    end
    return cachedSep
end

-- Most Forever names have no hyphen, so a plain find skips the pattern.
local function stripRealm(name)
    if type(name) ~= "string" then return name end
    if not string.find(name, "-", 1, true) then return name end
    return string.match(name, "^([^%-]+)") or name
end
NS.stripRealm = stripRealm
NS.surnameSep = surnameSep

-- Match fullName("player") on this client. Forever drops the realm that chat
-- and /who add, Classic and TBC add it.
local function normalizeName(name)
    if type(name) ~= "string" or name == "" then return name end
    if NS.FOREVER then return stripRealm(name) end
    return withRealm(name)
end
NS.normalizeName = normalizeName

-- "First Surname" on Forever, "Name-Realm" on Classic and TBC.
local function fullName(unit)
    local first, extra = UnitName(unit)
    if isSecret(first) or type(first) ~= "string" or first == "" then return nil end
    if NS.FOREVER then
        if not isSecret(extra) and type(extra) == "string" and extra ~= "" then return first .. surnameSep() .. extra end
        return first
    end
    -- On Classic the second return is the realm.
    if not isSecret(extra) and type(extra) == "string" and extra ~= "" then return first .. "-" .. extra end
    return withRealm(first)
end
NS.fullName = fullName

-- Every chat filter compares each line against the player's name, so it is
-- read once per session.
local playerFull

function NS.playerFullName()
    if playerFull == nil then playerFull = fullName("player") end
    return playerFull
end

function NS.invalidatePlayerName()
    playerFull = nil
end

-- Zone ids and names are cached until a zone change or a loading screen.
local ZONE_MAP_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
local cachedZoneId, cachedZoneName

function NS.invalidateZoneCache()
    cachedZoneId, cachedZoneName = nil, nil
end

-- Climb any map id to its zone map, the level every zone comparison uses.
local function zoneOfMap(mapId)
    if type(mapId) ~= "number" then mapId = safeNum(tonumber, mapId) end
    if not mapId or mapId <= 0 or not (C_Map and C_Map.GetMapInfo) then return nil end
    local zone = mapId
    for _ = 1, 6 do
        local info = safeCall(C_Map.GetMapInfo, zone)
        if type(info) ~= "table" or isSecret(info.mapType) or type(info.mapType) ~= "number" then break end
        if info.mapType == ZONE_MAP_TYPE then return zone end
        local up = info.parentMapID
        if isSecret(up) or type(up) ~= "number" or up <= 0 then break end
        if info.mapType < ZONE_MAP_TYPE then break end
        zone = up
    end
    return mapId -- the deepest map known when the climb stops early
end
NS.zoneOfMap = zoneOfMap

local function zoneOf(unit)
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local id = safeNum(C_Map.GetBestMapForUnit, unit)
    if not id or id <= 0 then return nil end
    return zoneOfMap(id)
end

local function zoneName(mapId)
    local info = safeCall(C_Map.GetMapInfo, mapId)
    local name = info and info.name
    return (not isSecret(name) and type(name) == "string" and name ~= "") and name or nil
end
NS.zoneName = zoneName

function NS.playerZoneId()
    if cachedZoneId == nil then
        local z = zoneOf("player")
        if z then cachedZoneId = z end
        return z
    end
    return cachedZoneId
end

-- The map name, or GetRealZoneText when the map has none.
function NS.playerZoneName()
    if cachedZoneName == nil then
        local map = NS.playerZoneId()
        local name = (map and zoneName(map)) or (type(GetRealZoneText) == "function" and safeStr(GetRealZoneText)) or nil
        if name then cachedZoneName = name end
        return name
    end
    return cachedZoneName
end

-- The instance name while inside one, otherwise nil.
function NS.inInstance()
    if type(IsInInstance) ~= "function" then return nil end
    local ok, inside = pcall(IsInInstance)
    if not ok or isSecret(inside) or not inside then return nil end
    local name = type(GetInstanceInfo) == "function" and safeStr(GetInstanceInfo)
    return name or NS.L["Instance"]
end

-- Forever only. Returns { kind, ref, x, y } in yards, or nil and a reason.
-- frame is "world" (kind "pos") or "map" (kind "posm").
function NS.playerPos(frame)
    if not NS.FOREVER then return nil, "not Forever" end
    local zone = zoneOf("player")
    if not zone then return nil, "zone unknown" end
    frame = frame or "world"
    if frame == "world" then
        if type(UnitPosition) ~= "function" then return nil, "no UnitPosition" end
        local ok, a, b = pcall(UnitPosition, "player")
        if not ok or isSecret(a) or isSecret(b) or type(a) ~= "number" or type(b) ~= "number" then return nil, "unreadable" end
        return { kind = "pos", ref = tostring(zone), x = math.floor(a + 0.5), y = math.floor(b + 0.5) }
    end
    if not (C_Map and C_Map.GetPlayerMapPosition) then return nil, "no map API" end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, zone, "player")
    if not ok or isSecret(pos) or type(pos) ~= "table" then return nil, "no map pos" end
    local px, py = pos.x, pos.y
    if type(pos.GetXY) == "function" then
        local okXY, gx, gy = pcall(pos.GetXY, pos)
        if okXY then
            px, py = gx, gy
        end
    end
    if isSecret(px) or isSecret(py) or type(px) ~= "number" or type(py) ~= "number" then return nil, "unreadable" end
    if px < 0 or px > 1 or py < 0 or py > 1 then return nil, "off map" end
    local w, h = NS.mapSize(zone)
    if not w then return nil, "size unknown" end
    return { kind = "posm", ref = tostring(zone), x = math.floor(px * w + 0.5), y = math.floor(py * h + 0.5), fx = px, fy = py }
end

-- Map size in yards, or nil.
function NS.mapSize(zone)
    if not (C_Map and C_Map.GetMapWorldSize) then return nil end
    local ok, w, h = pcall(C_Map.GetMapWorldSize, tonumber(zone) or zone)
    if not ok or isSecret(w) or isSecret(h) or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
    return w, h
end

-- Distance in yards, or nil when the two records use different maps or kinds.
function NS.posDist(a, b)
    if not (a and b and a.ref == b.ref and a.kind == b.kind) then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local PARTY_MAX = 5

-- Party member names without the player, or nil in a raid or when a name
-- cannot be read.
function NS.groupMembers()
    if not IsInGroup() then return {} end
    if IsInRaid() then return nil end
    local list = {}
    for i = 1, PARTY_MAX - 1 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local name = fullName(unit)
            if not name then return nil end
            list[#list + 1] = name
        end
    end
    return list
end

NS.PARTY_MAX = PARTY_MAX

-- When this addon last touched the group, so a refusal right after it can be
-- logged with its exact text.
local groupActionAt = nil

function NS.groupActionRecent(now, within)
    return groupActionAt ~= nil and now - groupActionAt <= within
end

function NS.leaveParty()
    groupActionAt = GetTime()
    local fn = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    if fn then pcall(fn) end
end

function NS.inviteUnit(name)
    groupActionAt = GetTime()
    return pcall((C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit, name)
end

function NS.uninviteUnit(name)
    groupActionAt = GetTime()
    return pcall((C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit, name)
end

-- The invite popup declines in its OnHide unless its own Accept ran, so
-- closing it after AcceptGroup would send a stray decline.
local function invitePopup()
    if type(StaticPopup_FindVisible) ~= "function" then return nil end
    local ok, dialog = pcall(StaticPopup_FindVisible, "PARTY_INVITE")
    return ok and type(dialog) == "table" and dialog or nil
end

local function hideInvitePopup()
    if type(StaticPopup_Hide) == "function" then pcall(StaticPopup_Hide, "PARTY_INVITE") end
end

-- Forever has no C_PartyInfo.AcceptInvite, so AcceptGroup is the usual path.
function NS.acceptGroup()
    groupActionAt = GetTime()
    local fn = (C_PartyInfo and C_PartyInfo.AcceptInvite) or AcceptGroup
    local ok = false
    if type(fn) == "function" then ok = pcall(fn) end
    local dialog = invitePopup()
    if dialog then
        -- The flag the popup's own Accept sets, so its OnHide stays quiet.
        if ok then dialog.inviteAccepted = 1 end
        hideInvitePopup()
    end
    return ok
end

-- A shown popup declines as it closes, so the API is only called without one.
function NS.declineGroup()
    groupActionAt = GetTime()
    if invitePopup() then
        hideInvitePopup()
        return true
    end
    local fn = (C_PartyInfo and C_PartyInfo.DeclineInvite) or DeclineGroup
    local ok = false
    if type(fn) == "function" then ok = pcall(fn) end
    return ok
end

function NS.sendChatMessage(msg, chatType, target)
    local fn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(fn) ~= "function" then return false, "no SendChatMessage" end
    return pcall(fn, msg, chatType, nil, target)
end

function NS.inCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, v = pcall(InCombatLockdown)
    return ok and not isSecret(v) and v == true
end

function NS.inFlight()
    if type(UnitOnTaxi) ~= "function" then return false end
    local ok, v = pcall(UnitOnTaxi, "player")
    return ok and not isSecret(v) and v == true
end

function NS.isDeadOrGhost()
    if type(UnitIsDeadOrGhost) ~= "function" then return false end
    local ok, v = pcall(UnitIsDeadOrGhost, "player")
    return ok and not isSecret(v) and v == true
end

-- The guild roster is cached for a minute, since system lines check it often.
-- An empty read is not cached, since the roster may not have arrived yet.
local guildCache, guildCacheAt = {}, -1000

function NS.invalidateGuildCache()
    guildCacheAt = -1000
end

-- Asks the server for the roster. GUILD_ROSTER_UPDATE then clears the cache.
function NS.requestGuildRoster()
    if type(IsInGuild) ~= "function" or not IsInGuild() then return end
    local fn = (type(C_GuildInfo) == "table" and C_GuildInfo.GuildRoster) or GuildRoster
    if type(fn) == "function" then pcall(fn) end
end

function NS.isGuildMember(name)
    if isSecret(name) or type(name) ~= "string" or name == "" then return false end
    if not (type(IsInGuild) == "function" and IsInGuild() and type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function") then return false end
    local now = GetTime()
    if now - guildCacheAt > 60 then
        for k in pairs(guildCache) do
            guildCache[k] = nil
        end
        local okN, count = pcall(GetNumGuildMembers)
        count = (okN and type(count) == "number" and not isSecret(count)) and count or 0
        if count > 0 then guildCacheAt = now end
        for i = 1, count do
            local okG, gName = pcall(GetGuildRosterInfo, i)
            if okG and type(gName) == "string" and not isSecret(gName) then
                guildCache[gName] = true
                guildCache[stripRealm(gName)] = true
            end
        end
    end
    local full = NS.stripBrackets(name)
    return (guildCache[full] or guildCache[stripRealm(full)]) == true
end

function NS.isFriendOrGuild(name)
    if isSecret(name) or type(name) ~= "string" or name == "" then return false end
    local full = NS.stripBrackets(name)
    local base = stripRealm(full)
    local gf = type(C_FriendList) == "table" and C_FriendList.GetFriendInfo
    if type(gf) == "function" then
        local ok, info = pcall(gf, full)
        if ok and info ~= nil and not isSecret(info) then return true end
        if base ~= full then
            ok, info = pcall(gf, base)
            if ok and info ~= nil and not isSecret(info) then return true end
        end
    end
    return NS.isGuildMember(full)
end

-- A saved window position is untrusted, and SetPoint errors on an unknown
-- anchor name or a NaN offset. Returns point, x, y or nil.
local ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
local POS_LIMIT = 10000
function NS.savedAnchor(saved)
    if type(saved) ~= "table" or not ANCHORS[saved.point] then return nil end
    local x, y = saved.x, saved.y
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then return nil end
    if math.abs(x) > POS_LIMIT or math.abs(y) > POS_LIMIT then return nil end
    return saved.point, x, y
end

-- A countdown as m:ss. Rounding up first keeps 119.5 s from showing as 1:60
-- and a running timer from showing 0:00.
function NS.formatClock(seconds)
    local s = math.ceil(tonumber(seconds) or 0)
    if s ~= s or s < 0 or s == math.huge then s = 0 end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local ADDON_COLOR = "|cff7ecfff"

function NS.say(msg)
    print(ADDON_COLOR .. "LayerWeaver|r: " .. tostring(msg))
end

-- The saved log is a ring trimmed in batches, so an append is cheap on average.
local LOG_MAX = 400
local LOG_SLACK = 100
local LOG_CAP = LOG_MAX + LOG_SLACK

-- A trim leaves LOG_MAX entries after the next append. The ring never holds
-- more than LOG_CAP.
NS.LOG_MAX = LOG_MAX
NS.LOG_CAP = LOG_CAP

-- Only the write path repairs a corrupt log field. Readers leave it alone.
local function logRing(repair)
    local db = LayerWeaverDB
    if type(db) ~= "table" then return nil end
    local entryLog = db.log
    if type(entryLog) ~= "table" then
        if not repair then return nil end
        entryLog = {}
        db.log = entryLog
    end
    return entryLog
end

-- Only plain values reach the saved file. A secret or a table never does.
local function logValue(v)
    if v == nil or isSecret(v) then return nil end
    local t = type(v)
    if t == "string" or t == "boolean" then return v end
    if t == "number" then return (v == v and v ~= math.huge and v ~= -math.huge) and v or nil end
    return nil
end

-- Returns the new entry, so a caller can complete it later.
function NS.log(kind, a, b, c, d)
    if isSecret(kind) or type(kind) ~= "string" then return end
    local entryLog = logRing(true)
    if not entryLog then return end
    local count = #entryLog
    if count >= LOG_CAP then
        -- Keep the newest LOG_MAX - 1. The append below fills the last slot.
        local keep = LOG_MAX - 1
        local first = count - keep + 1
        for i = 1, keep do
            entryLog[i] = entryLog[first + i - 1]
        end
        for i = keep + 1, count do
            entryLog[i] = nil
        end
        count = keep
    end
    local entry = {
        t = date("%H:%M:%S"),
        g = math.floor(GetTime() * 100) / 100,
        kind = kind,
        a = logValue(a),
        b = logValue(b),
        c = logValue(c),
        d = logValue(d),
    }
    entryLog[count + 1] = entry
    return entry
end

-- Newest entries first. A corrupt saved entry is skipped, not printed.
function NS.logRecent(limit)
    local entryLog = logRing(false)
    if not entryLog then return {}, 0 end
    local max = limit or 5
    local out = {}
    for i = #entryLog, 1, -1 do
        if #out >= max then break end
        local entry = entryLog[i]
        if type(entry) == "table" and type(entry.kind) == "string" then out[#out + 1] = entry end
    end
    return out, #entryLog
end

function NS.after(seconds, fn)
    C_Timer.After(seconds, fn)
end

function NS.newTicker(seconds, fn)
    if C_Timer.NewTicker then return C_Timer.NewTicker(seconds, fn) end
    return nil
end

-- NovaWorldBuffs layer numbers, Classic only.
-- The highest NovaWorldBuffs layer number trusted, live or saved.
NS.NWB_MAX = 50

function NS.nwbLayer()
    if NS.FOREVER then return nil end
    -- Another addon's global is untrusted input.
    if isSecret(NWB_CurrentLayer) then return nil end
    local n = tonumber(NWB_CurrentLayer)
    if n and n > 0 and n <= NS.NWB_MAX and n == math.floor(n) then return n end
end

function NS.nwbLayerCount()
    if NS.FOREVER or not LibStub then return nil end
    local ok, ace = pcall(LibStub, "AceAddon-3.0", true)
    if not ok or type(ace) ~= "table" or type(ace.GetAddon) ~= "function" then return nil end
    local found, nwb = pcall(ace.GetAddon, ace, "NovaWorldBuffs", true)
    local known = found and type(nwb) == "table" and type(nwb.data) == "table" and nwb.data.layers
    if type(known) ~= "table" then return nil end
    local count = 0
    for _ in pairs(known) do
        count = count + 1
    end
    return count > 0 and count or nil
end

-- AutoLayer's zone code is four letters, base 26 with A as 0.
local ZONE_CODE_MAX = 26 * 26 * 26 * 26 - 1
function NS.autoLayerCode(zone)
    if type(zone) ~= "number" or zone < 1 or zone > ZONE_CODE_MAX then return nil end
    zone = math.floor(zone)
    local d4 = zone % 26
    zone = math.floor(zone / 26)
    local d3 = zone % 26
    zone = math.floor(zone / 26)
    local d2 = zone % 26
    local d1 = math.floor(zone / 26)
    return string.char(65 + d1, 65 + d2, 65 + d3, 65 + d4)
end

-- AutoLayer splits the world into segments by continent root.
local SEGMENT_ROOTS = { [947] = "AZ", [1945] = "OL" }

local function segmentOf(mapId)
    for _ = 1, 8 do
        if not mapId or mapId <= 0 then return nil end
        local seg = SEGMENT_ROOTS[mapId]
        if seg then return seg end
        local info = safeCall(C_Map.GetMapInfo, mapId)
        local up = type(info) == "table" and info.parentMapID
        if isSecret(up) or type(up) ~= "number" then return nil end
        mapId = up
    end
    return nil
end

-- A Forever channel ask that AutoLayer readers accept. They drop any line
-- with a digit after its headers, so the zone travels as a letter code.
function NS.autoLayerLine()
    local code = NS.autoLayerCode(NS.playerZoneId())
    if not code then return nil end
    local raw = C_Map and C_Map.GetBestMapForUnit and safeNum(C_Map.GetBestMapForUnit, "player")
    local seg = raw and segmentOf(raw)
    return (seg and ("<" .. seg .. "> ") or "") .. "<ALZ" .. code .. "> inv layer"
end

function NS.autoLayerHeader()
    local mapId = NS.playerZoneId()
    return string.format("<AL2V1_9_7Z%s>", mapId and tostring(mapId) or "0")
end

-- Layer numbers named in a chat line, sorted, and whether the line excludes them.
local INVERT_WORDS = { "not", "off", "except", "but", "out", "other than", "besides", "apart from" }
function NS.parseNwbNumbers(msg)
    if type(msg) ~= "string" then return {}, false end
    local lower, set, list = string.lower(msg), {}, {}
    for num in string.gmatch(lower, "%d+") do
        local n = tonumber(num)
        if n and n >= 1 and n <= 20 then set[n] = true end
    end
    for a, b in string.gmatch(lower, "(%d+)%-(%d+)") do
        a, b = tonumber(a), tonumber(b)
        if a and b then
            if a > b then
                a, b = b, a
            end
            for n = math.max(a, 1), math.min(b, 20) do
                set[n] = true
            end
        end
    end
    for n in pairs(set) do
        list[#list + 1] = n
    end
    table.sort(list)
    local invert = false
    for _, w in ipairs(INVERT_WORDS) do
        if string.find(lower, "%f[%w]" .. w .. "%f[%W]") then
            invert = true
            break
        end
    end
    return list, invert
end

-- Loot methods as Enum.LootMethod numbers, translated for the older word API.
local LOOT_METHOD_WORDS = { [0] = "freeforall", [1] = "roundrobin", [2] = "master", [3] = "group", [4] = "needbeforegreed", [5] = "personalloot" }
local LOOT_METHOD_NAMES = { [0] = "Free for All", [1] = "Round Robin", [2] = "Master Looter", [3] = "Group Loot", [4] = "Need Before Greed", [5] = "Personal" }
NS.LOOT_FFA = 0
NS.LOOT_GROUP = 3

function NS.getLootMethod()
    if type(C_PartyInfo) == "table" and type(C_PartyInfo.GetLootMethod) == "function" then
        local ok, m = pcall(C_PartyInfo.GetLootMethod)
        if ok and not isSecret(m) and type(m) == "number" then return m end
    elseif type(GetLootMethod) == "function" then
        local ok, m = pcall(GetLootMethod)
        if ok and not isSecret(m) then
            for n, w in pairs(LOOT_METHOD_WORDS) do
                if w == m then return n end
            end
        end
    end
end

function NS.setLootMethod(m)
    local fn, arg = type(C_PartyInfo) == "table" and C_PartyInfo.SetLootMethod, m
    if type(fn) ~= "function" then
        fn, arg = SetLootMethod, LOOT_METHOD_WORDS[m]
    end
    if type(fn) ~= "function" or arg == nil then return false end
    -- C_PartyInfo.SetLootMethod reports its own success. A blocked call
    -- raises ADDON_ACTION_BLOCKED, not an error, so pcall alone says nothing.
    local ok, res = pcall(fn, arg)
    return ok and res ~= false
end

function NS.isLootMethod(m)
    return type(m) == "number" and LOOT_METHOD_WORDS[m] ~= nil
end

function NS.lootMethodName(m)
    if m == nil then return "unknown" end
    return LOOT_METHOD_NAMES[m] or ("method " .. tostring(m))
end

-- A list that pops from the front without shifting.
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

function Queue:peek()
    return self[self.head]
end

function Queue:isEmpty()
    return self.head > self.tail
end

function Queue:size()
    return self.tail - self.head + 1
end

NS.Queue = Queue

-- GameTooltip does not wrap a custom SetText line, and keeps the last line's
-- width. Long lines wrap at TIP_MAX and short ones reset it.
local TIP_MAX = 260 -- 300 still ran off the screen beside the panel
local tipCapped = nil -- the shared line showTip narrowed, until the tip closes
function NS.showTip(owner, anchor, text, extra)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(owner, anchor)
    -- The sixth argument asks for wrapping. A client that rejects it gets a
    -- plain line.
    local ok = pcall(GameTooltip.SetText, GameTooltip, text, nil, nil, nil, nil, true)
    if not ok then GameTooltip:SetText(text) end
    if extra and type(GameTooltip.AddLine) == "function" then GameTooltip:AddLine(extra, 1, 1, 1, true) end
    local line = _G.GameTooltipTextLeft1
    if type(line) == "table" then
        -- Some clients accept the sixth argument and ignore it.
        if type(line.SetWordWrap) == "function" then line:SetWordWrap(true) end
        if type(line.GetStringWidth) == "function" and type(line.SetWidth) == "function" then
            -- The shared line may keep the last tooltip's width, so reset first.
            line:SetWidth(0)
            local width = line:GetStringWidth()
            if type(width) == "number" and width > TIP_MAX then
                line:SetWidth(TIP_MAX)
                tipCapped = line
            end
        end
    end
    GameTooltip:Show()
end

-- Hide our tip and give the shared first line back its automatic width, so
-- the next item or unit tooltip does not wrap at TIP_MAX.
function NS.hideTip()
    if tipCapped then
        tipCapped:SetWidth(0)
        tipCapped = nil
    end
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end
