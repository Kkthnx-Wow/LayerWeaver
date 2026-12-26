-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The chat channels of the LayerAnarchy networks: their names, which change by
-- hour and day, and joining, hiding and leaving them. Anarchy.lua decides when
-- and speaks on them.

local _, NS = ...

local log, isSecret = NS.log, NS.isSecret
local strlower, strmatch, strsub, strbyte = string.lower, string.match, string.sub, string.byte

local CFG = {
    HOUR = 3600,
    JOIN_SPACING = 0.35,
    JOIN_RETRY = 900,
    JOIN_SETTLE = 1,
    GENERAL_WAIT = 15,
}

NS.anarchyChannels = {} -- [exact channel name] = { name, id, at, kind }
local channels = NS.anarchyChannels

-- What Anarchy.lua calls. It also sets onJoined and onSlotMoved here.
local joins = {}
NS.anarchyJoins = joins

-- Refused channels are remembered apart from the hourly job list.
local failed = {} -- [name] = GetTime()

-- AutoLayer uses "layer" and three Adler-32 day channels, one per date
-- format. VoidNet uses an hourly channel per faction, slot 0 until refused
-- or voted onward.
local ALPHA = "bcdfghjkmnpqrstvwxz23456789"
local ADLER_MOD = 65521

local function adlerHex(text)
    local a, b = 1, 0
    for i = 1, #text do
        a = (a + strbyte(text, i)) % ADLER_MOD
        b = (b + a) % ADLER_MOD
    end
    return ("%04x%04x"):format(b, a)
end

local function calendar()
    local api = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
    if type(api) ~= "function" then return nil end
    local ok, t = pcall(api)
    if not ok or isSecret(t) or type(t) ~= "table" then return nil end
    local d, m, y = t.monthDay, t.month, t.year
    if type(d) ~= "number" or type(m) ~= "number" or type(y) ~= "number" then return nil end
    return d, m, y
end

local function autoNames(realmKey, out)
    -- The undated fallback their clients ask on.
    out[#out + 1] = { name = "layer", kind = "auto" }
    local d, m, y = calendar()
    if not d then return end
    local days = {
        ("%02d-%02d-%04d"):format(d, m, y),
        ("%04d-%02d-%02d"):format(y, m, d),
        ("%02d-%02d-%04d"):format(m, d, y),
    }
    for i = 1, #days do
        out[#out + 1] = { name = "layer" .. adlerHex(realmKey .. "-" .. days[i]), kind = "auto" }
    end
end

local VN_MOD, VN_SALT, VN_NAME_LEN, VN_PW_LEN = 2147483629, 52817, 6, 8
local VN_SALT_PRIME, VN_CODE_PRIME, VN_PW_PRIME, VN_HASH_MUL = 97, 7919, 104729, 31
local VN_HORDE, VN_ALLIANCE, VN_NEUTRAL = 1, 2, 3
local VN_SLOTS, VN_VOTES = 3, 2

-- The slot only holds for the hour it was chosen in.
local vnSlot, vnSlotHour = 0, nil
local vnVotes = {} -- [slot] = { [voterKey] = true, n }, for vnSlotHour only

local function vnHour()
    local now = NS.safeNum(GetServerTime)
    return now and math.floor(now / CFG.HOUR) or nil
end

local function vnSlotFor(hour)
    return (hour and hour == vnSlotHour) and vnSlot or 0
end

local function vnMix(h, n)
    return (h * VN_HASH_MUL + n) % VN_MOD
end

local function vnCode(seed, len)
    local h, out = seed, {}
    for i = 1, len do
        h = vnMix(vnMix(h, i), VN_CODE_PRIME)
        local at = h % #ALPHA + 1
        out[i] = strsub(ALPHA, at, at)
    end
    return table.concat(out)
end

local function vnNames(out)
    local hour = vnHour()
    if not hour then return end
    local faction = NS.safeStr(UnitFactionGroup, "player")
    local side = (faction == "Horde" and VN_HORDE) or (faction == "Alliance" and VN_ALLIANCE) or VN_NEUTRAL
    local salt = VN_SALT + vnSlotFor(hour)
    local seed = vnMix(vnMix(vnMix(salt, hour), salt % VN_SALT_PRIME), side)
    out[#out + 1] = {
        name = "Vn" .. vnCode(seed, VN_NAME_LEN),
        pw = vnCode(vnMix(seed, VN_PW_PRIME), VN_PW_LEN),
        kind = "void",
    }
end

-- Decodes "<ALZabcd>", base 26 with A as 0. Codes repeat on every line, so
-- the last 256 are kept.
local zoneCodes, zoneCodeCount = {}, 0

function NS.anarchyZoneCode(code)
    if type(code) ~= "string" or #code ~= 4 then return nil end
    local hit = zoneCodes[code]
    if hit then return hit end
    local low, v = strlower(code), 0
    for i = 1, 4 do
        local digit = strbyte(low, i) - 97
        if digit < 0 or digit > 25 then return nil end
        v = v * 26 + digit
    end
    if v <= 0 then return nil end
    if zoneCodeCount >= 256 then
        zoneCodes, zoneCodeCount = {}, 0
    end
    zoneCodes[code] = v
    zoneCodeCount = zoneCodeCount + 1
    return v
end

-- The names change only with the hour or day, so one set is cached until then.
local cachedNames, cachedStamp

local function nameStamp()
    local hour = NS.safeNum(GetServerTime)
    if not hour then return nil end
    -- A realm offset of a partial hour puts midnight inside a server hour.
    local d, m, y = calendar()
    if not d then return nil end
    local realmKey = NS.safeStr(GetRealmName) or ""
    local side = NS.safeStr(UnitFactionGroup, "player") or ""
    hour = math.floor(hour / CFG.HOUR)
    return ("%d|%d|%d|%d|%s|%s|%d"):format(hour, y, m, d, realmKey, side, vnSlotFor(hour))
end

-- Move VoidNet to a later slot this hour and rejoin. Their clients do the
-- same when the game refuses a channel or two peers vote for the move.
local function vnMoveSlot(hour, slot, why)
    if not hour or hour ~= vnHour() or slot <= vnSlotFor(hour) or slot > VN_SLOTS then return end
    if hour ~= vnSlotHour then vnVotes = {} end
    vnSlot, vnSlotHour = slot, hour
    cachedNames = nil
    log("anarchy", "voidnet slot", slot, why)
    if joins.onSlotMoved then joins.onSlotMoved() end
end
NS.anarchyVoidSlot = function()
    return vnSlotFor(vnHour())
end

-- Two different peers asking for the same later slot this hour move us too.
function joins.vote(text, key)
    local slot, hour = strmatch(text, "^M:(%d+):(%d+)$")
    slot, hour = tonumber(slot), tonumber(hour)
    if not slot or not hour or hour ~= vnHour() or slot <= vnSlotFor(hour) or slot > VN_SLOTS then return end
    if hour ~= vnSlotHour then
        vnVotes, vnSlotHour, vnSlot = {}, hour, 0
    end
    local v = vnVotes[slot]
    if not v then
        v = { n = 0 }
        vnVotes[slot] = v
    end
    if v[key] then return end
    v[key], v.n = true, v.n + 1
    if v.n >= VN_VOTES then vnMoveSlot(hour, slot, "votes") end
end

function NS.anarchyNames()
    local stamp = nameStamp()
    if stamp and cachedNames and stamp == cachedStamp then return cachedNames end
    local out = {}
    vnNames(out)
    autoNames(NS.safeStr(GetRealmName) or "", out)
    -- Cache only a complete set of five, never one a failed calendar read cut.
    if stamp and #out >= 5 then
        cachedNames, cachedStamp = out, stamp
    end
    return out
end

-- Joins go one at a time. Each joined channel leaves every chat window and
-- its notices are filtered.
local queue, joinAt, pumping = {}, 0, false
-- A custom channel joined before the zone's General takes /1 and keeps it at
-- later logins (Forever, measured 2026-10-07), so the first join waits.
local generalSeen, generalWaitUntil = false, nil
local queued = {} -- [name] = true while a join job for it waits in the queue
local MAX_WINDOWS = (Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatWindows) or 10

local function channelId(name)
    if type(GetChannelName) ~= "function" then return nil end
    local ok, id = pcall(GetChannelName, name)
    if not ok or isSecret(id) or type(id) ~= "number" or id <= 0 then return nil end
    return id
end

local function channelKind(name)
    if strsub(name, 1, 5) == "layer" then return "auto" end
    if strsub(name, 1, 2) == "Vn" then return "void" end
    return "auto"
end

local function newEntry(name, kind, owned)
    owned = owned and true or false
    return {
        name = name,
        at = time(),
        kind = kind or channelKind(name),
        owned = owned,
        -- Hide only channels we joined, never the chat channel "layer".
        chat = (name == "layer") or not owned,
    }
end

local function hideChannel(name)
    local low = strlower(name)
    for i = 1, MAX_WINDOWS do
        local frame = _G["ChatFrame" .. i]
        local list = type(frame) == "table" and frame.channelList
        if type(list) == "table" then
            for _, listed in pairs(list) do
                if type(listed) == "string" and strlower(listed) == low then
                    -- Older chat frames may only have the global form.
                    local remove = frame.RemoveChannel or _G.ChatFrame_RemoveChannel
                    if type(remove) == "function" then pcall(remove, frame, name) end
                    break
                end
            end
        end
    end
end

local function remember(name)
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    -- Saved data of the wrong type is replaced, not indexed.
    if type(db.anarchyChannels) ~= "table" then db.anarchyChannels = {} end
    db.anarchyChannels[name] = true
end

local function forget(name)
    local db = LayerWeaverDB
    if type(db) ~= "table" or type(db.anarchyChannels) ~= "table" then return end
    db.anarchyChannels[name] = nil
    if not next(db.anarchyChannels) then db.anarchyChannels = nil end
end

-- Joins we started that have not settled yet. A join is asynchronous, so a
-- stop in the meantime clears the entry before the channel exists.
local joining = {} -- [name] = true

local function settle(name)
    local ours = joining[name]
    joining[name] = nil
    local entry = channels[name]
    if not entry then
        -- No longer wanted. The join may still have landed, so leave it.
        if ours and channelId(name) and type(LeaveChannelByName) == "function" then pcall(LeaveChannelByName, name) end
        return
    end
    local id = channelId(name)
    if not id then
        channels[name] = nil
        failed[name] = GetTime()
        if entry.kind == "void" then
            local hour = vnHour()
            vnMoveSlot(hour, vnSlotFor(hour) + 1, "refused")
        end
        return
    end
    failed[name] = nil
    entry.id = id
    entry.owned = true
    if name ~= "layer" then hideChannel(name) end
    remember(name)
    if joins.onJoined then joins.onJoined(name) end
end

local function pump()
    local now = GetTime()
    if joinAt > now then
        pumping = true
        NS.after(joinAt - now, pump)
        return
    end
    if not generalSeen then
        if NS.generalChannelId() then
            generalSeen = true
        else
            generalWaitUntil = generalWaitUntil or (now + CFG.GENERAL_WAIT)
            if now < generalWaitUntil then
                pumping = true
                NS.after(1, pump)
                return
            end
            generalSeen = true
        end
    end
    pumping = false
    local job = table.remove(queue, 1)
    if not job then return end
    queued[job.name] = nil
    if not channels[job.name] then
        local id = channelId(job.name)
        if id and joining[job.name] then
            -- Our earlier join landed after a stop. It is still ours, and its
            -- pending settle finishes the bookkeeping.
            channels[job.name] = newEntry(job.name, job.kind, true)
        elseif id then
            -- Joined by someone else. Read its traffic, never hide or leave it.
            local entry = newEntry(job.name, job.kind, false)
            entry.id = id
            channels[job.name] = entry
        elseif not (failed[job.name] and now - failed[job.name] < CFG.JOIN_RETRY) then
            local api = JoinTemporaryChannel or JoinChannelByName or JoinPermanentChannel
            if type(api) == "function" then
                channels[job.name] = newEntry(job.name, job.kind, true)
                local ok = pcall(api, job.name, job.pw)
                if not ok then
                    channels[job.name] = nil
                    failed[job.name] = now
                else
                    joining[job.name] = true
                    NS.after(CFG.JOIN_SETTLE, function()
                        settle(job.name)
                    end)
                end
            end
        end
    end
    joinAt = now + CFG.JOIN_SPACING
    if queue[1] then
        pumping = true
        NS.after(CFG.JOIN_SPACING, pump)
    end
end

function joins.leave()
    local leave = LeaveChannelByName
    for name, entry in pairs(channels) do
        -- An adopted channel waits for anarchyOnEnterWorld to settle its owner.
        if not entry.adopted then
            if entry.owned and type(leave) == "function" and channelId(name) then pcall(leave, name) end
            channels[name] = nil
            forget(name)
        end
    end
    queue = {}
    for name in pairs(queued) do
        queued[name] = nil
    end
end

function joins.join()
    local wanted = NS.anarchyNames()
    if next(failed) then
        local now = GetTime()
        for name, at in pairs(failed) do
            if now - at >= CFG.JOIN_RETRY then failed[name] = nil end
        end
    end
    local keep = {}
    for i = 1, #wanted do
        keep[wanted[i].name] = true
    end
    local leave = LeaveChannelByName
    for name, entry in pairs(channels) do
        if not keep[name] and not entry.adopted then
            if entry.owned and type(leave) == "function" and channelId(name) then pcall(leave, name) end
            channels[name] = nil
            queued[name] = nil
            forget(name)
        end
    end
    for i = 1, #wanted do
        local job = wanted[i]
        if not channels[job.name] then
            local id = channelId(job.name)
            if id and joining[job.name] then
                -- Our own join, still settling.
                channels[job.name] = newEntry(job.name, job.kind, true)
            elseif id then
                local entry = newEntry(job.name, job.kind, false)
                entry.id = id
                channels[job.name] = entry
            elseif not queued[job.name] then
                queued[job.name] = true
                queue[#queue + 1] = job
            end
        end
    end
    if not pumping and queue[1] then
        pumping = true
        pump()
    end
end

-- Hides the join and leave notices of protocol channels.
function joins.hideNotices()
    if NS.anarchyNotice then return end
    local function filter(_, _, ...)
        local base = select(9, ...)
        return not isSecret(base) and type(base) == "string" and channels[base] ~= nil
    end
    if NS.addChatFilter("CHAT_MSG_CHANNEL_NOTICE", filter) then NS.anarchyNotice = filter end
end

-- Channels an earlier session recorded and this one is still in.
function joins.adopt()
    local db = LayerWeaverDB
    local saved = type(db) == "table" and db.anarchyChannels
    if type(saved) ~= "table" then return end
    for name, on in pairs(saved) do
        if type(name) == "string" and on == true then
            local id = channelId(name)
            if id then
                -- Read-only until anarchyOnEnterWorld: PLAYER_LOGIN cannot tell a
                -- reload (which keeps our own joins) from a fresh login.
                local entry = newEntry(name, nil, false)
                entry.id = id
                entry.adopted = true
                channels[name] = entry
            else
                db.anarchyChannels[name] = nil
            end
        end
    end
end

-- Membership survives /reload, so a recorded channel still joined is ours: hide
-- and leave it as usual. After a fresh login the player or another addon joined
-- it. True when there was an adopted channel to settle.
function joins.settleAdopted(isReloadingUi)
    local settled = false
    for name, entry in pairs(channels) do
        if entry.adopted then
            entry.adopted = nil
            settled = true
            if isReloadingUi then
                entry.owned = true
                if name ~= "layer" then hideChannel(name) end
            else
                forget(name)
            end
        end
    end
    return settled
end
