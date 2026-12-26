-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Player settings that are more than an on/off flag read in place: the word
-- and player lists, the auto-leave delay and the lifetime counters. Saved data
-- is untrusted, so every field is checked on load and on every change.

local _, NS = ...
local isSecret = NS.isSecret
local stripRealm = NS.stripRealm
local surnameSep = NS.surnameSep
local strlower, strmatch, strgsub, strfind, strsub = string.lower, string.match, string.gsub, string.find, string.sub
local tinsert, tremove = table.insert, table.remove
local floor = math.floor

-- Saved flags. Each reader owns its default, so only the type is checked.
local FLAGS = { "hostGuildOnly", "tooltipLayer", "alertToast", "alertSound", "muteGroupSounds" }

NS.LEAVE_DELAYS = { 2, 4, 6, 8, 10, 15, 20 }
local LEAVE_DEFAULT = 4

-- Each list keeps its order for display and rebuilds a lookup on change.
local LIST_MAX = { ask = 50, block = 50, player = 100 }
local LIST_FIELD = { ask = "askWords", block = "blockWords", player = "blacklist" }

-- Stable tables, wiped and refilled, so Events can hold them as upvalues.
NS.userAskWords = {} -- [word] = true
NS.userAskList = {} -- words in order, for the cheap plain-find prefilter
NS.userAskLoose = {} -- words with non-Latin letters, matched as plain text
NS.userBlockWords = {} -- [word] = true
NS.userBlockPhrases = {} -- entries with a space, a digit or a non-Latin letter, matched as plain text
local blacklisted = {} -- [lowercase name] = true

-- The clean form of a list entry, or nil when it does not belong on the list.
local function cleanEntry(kind, value)
    if isSecret(value) or type(value) ~= "string" then return nil end
    value = strlower(strgsub(strgsub(value, "^%s+", ""), "%s+$", ""))
    if kind == "ask" then
        -- One word. Latin words match whole, so "hop" never fires on "shop".
        -- A word in another script is UTF-8 and matches as plain text.
        if strmatch(value, "^%a+$") then
            if #value < 2 or #value > 24 then return nil end
        elseif not strfind(value, "[\128-\255]") or not strmatch(value, "^[^%s%c%p%d]+$") or #value < 2 or #value > 48 then
            return nil
        end
    elseif kind == "block" then
        value = strgsub(value, "%s+", " ")
        if strmatch(value, "[%c%p]") or #value < 2 or #value > 40 then return nil end
    elseif kind == "player" then
        -- Names may hold accented letters, so only spaces and controls are refused.
        if not strmatch(value, "^[^%s%c]+$") or #value < 2 or #value > 48 then return nil end
    else
        return nil
    end
    return value
end

local function wipeTable(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

local function rebuild()
    wipeTable(NS.userAskWords)
    wipeTable(NS.userAskList)
    wipeTable(NS.userAskLoose)
    wipeTable(NS.userBlockWords)
    wipeTable(NS.userBlockPhrases)
    wipeTable(blacklisted)
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    for _, w in ipairs(db.askWords or {}) do
        if strmatch(w, "^%a+$") then
            NS.userAskWords[w] = true
        else
            tinsert(NS.userAskLoose, w)
        end
        tinsert(NS.userAskList, w)
    end
    -- The matcher splits words on Latin letters, so anything else is a phrase.
    for _, w in ipairs(db.blockWords or {}) do
        if not strmatch(w, "^%a+$") then
            tinsert(NS.userBlockPhrases, w)
        else
            NS.userBlockWords[w] = true
        end
    end
    for _, n in ipairs(db.blacklist or {}) do
        blacklisted[n] = true
    end
end

-- A saved list keeps only clean, unique entries up to its cap.
local function loadList(db, kind)
    local field = LIST_FIELD[kind]
    local saved = db[field]
    if type(saved) ~= "table" then
        db[field] = nil
        return
    end
    local out, seen = {}, {}
    for i = 1, #saved do
        local v = cleanEntry(kind, saved[i])
        if v and not seen[v] and #out < LIST_MAX[kind] then
            seen[v] = true
            out[#out + 1] = v
        end
    end
    db[field] = (#out > 0) and out or nil
end

local LIFETIME_KEYS = { "requests", "invites", "joined", "skipped", "asks", "swaps" }
local LIFETIME_MAX = 2 ^ 31

function NS.settingsLoadDB()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    for _, k in ipairs(FLAGS) do
        if db[k] ~= nil and type(db[k]) ~= "boolean" then db[k] = nil end
    end
    local delay, known = db.autoLeaveDelay, false
    for _, d in ipairs(NS.LEAVE_DELAYS) do
        if delay == d then known = true end
    end
    if not known then db.autoLeaveDelay = nil end
    for kind in pairs(LIST_FIELD) do
        loadList(db, kind)
    end
    local life = db.lifetime
    if type(life) ~= "table" then life = {} end
    local clean = {}
    for _, k in ipairs(LIFETIME_KEYS) do
        local n = life[k]
        -- NaN fails n == n, and a count is a whole number in range.
        clean[k] = (type(n) == "number" and n == n and n >= 0 and n < LIFETIME_MAX and n == floor(n)) and n or 0
    end
    local since = life.since
    clean.since = (type(since) == "number" and since == since and since > 0 and since < LIFETIME_MAX) and floor(since) or time()
    db.lifetime = clean
    rebuild()
end

-- Seconds to wait before leaving a host's group after the move.
function NS.autoLeaveDelay()
    local db = LayerWeaverDB
    local d = type(db) == "table" and db.autoLeaveDelay
    return (type(d) == "number") and d or LEAVE_DEFAULT
end

-- Steps the delay to the next value, wrapping at the end.
function NS.autoLeaveDelayNext()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return LEAVE_DEFAULT end
    local cur, list = NS.autoLeaveDelay(), NS.LEAVE_DELAYS
    local nextValue = list[1]
    for i = 1, #list do
        if list[i] == cur then
            nextValue = list[i % #list + 1]
            break
        end
    end
    db.autoLeaveDelay = (nextValue ~= LEAVE_DEFAULT) and nextValue or nil
    return nextValue
end

-- The saved list for kind ("ask", "block" or "player"). Read only.
function NS.listGet(kind)
    local db, field = LayerWeaverDB, LIST_FIELD[kind]
    local list = field and type(db) == "table" and db[field]
    return type(list) == "table" and list or {}
end

-- Adds value to the list. Returns the clean entry, or nil and "bad", "dup"
-- or "full".
function NS.listAdd(kind, value)
    local db, field = LayerWeaverDB, LIST_FIELD[kind]
    if not field or type(db) ~= "table" then return nil, "bad" end
    local v = cleanEntry(kind, value)
    if not v then return nil, "bad" end
    local list = db[field] or {}
    for i = 1, #list do
        if list[i] == v then return nil, "dup" end
    end
    if #list >= LIST_MAX[kind] then return nil, "full" end
    list[#list + 1] = v
    db[field] = list
    rebuild()
    return v
end

-- Removes value from the list. Returns the clean entry or nil.
function NS.listDel(kind, value)
    local db, field = LayerWeaverDB, LIST_FIELD[kind]
    if not field or type(db) ~= "table" or type(db[field]) ~= "table" then return nil end
    local v = cleanEntry(kind, value)
    if not v then return nil end
    local list = db[field]
    for i = 1, #list do
        if list[i] == v then
            tremove(list, i)
            if #list == 0 then db[field] = nil end
            rebuild()
            return v
        end
    end
    return nil
end

-- True when the player's full or bare name is on the blacklist.
function NS.isBlacklisted(name)
    if isSecret(name) or type(name) ~= "string" or next(blacklisted) == nil then return false end
    local lower = strlower(name)
    if blacklisted[lower] or blacklisted[strlower(stripRealm(name))] then return true end
    -- Forever names arrive as "First Surname"; the list holds the first name.
    if NS.FOREVER then
        local cut = strfind(lower, surnameSep(), 1, true)
        if cut and cut > 1 and blacklisted[strsub(lower, 1, cut - 1)] then return true end
    end
    return false
end

function NS.lifetimeAdd(key)
    local life = type(LayerWeaverDB) == "table" and LayerWeaverDB.lifetime
    if type(life) ~= "table" or type(life[key]) ~= "number" then return end
    if life[key] < LIFETIME_MAX - 1 then life[key] = life[key] + 1 end
end

-- The lifetime totals table. Read only.
function NS.lifetimeStats()
    local life = type(LayerWeaverDB) == "table" and LayerWeaverDB.lifetime
    return type(life) == "table" and life or nil
end

function NS.lifetimeReset()
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    db.lifetime = nil
    NS.settingsLoadDB()
end
