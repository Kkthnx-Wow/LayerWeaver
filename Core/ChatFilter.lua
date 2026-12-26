-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- What the chat windows hide. Route tags of other players, the traffic of
-- LayerAnarchy's channels, and the system lines a swap or a hosted guest causes.

local _, NS = ...
local isSecret = NS.isSecret
local strfind, strmatch = string.find, string.match

function NS.filterChatLine(_, ev, msg, author, _, _, _, _, _, _, channelBase)
    -- LayerAnarchy protocol channels are hidden. The bare "layer" channel is chat.
    -- A secret key would throw on the index, so it is checked first.
    if not isSecret(channelBase) and type(channelBase) == "string" and NS.anarchyChannels then
        local entry = NS.anarchyChannels[channelBase]
        if entry and not entry.chat then return true end
    end
    -- Hide other players' route tags, never in a whisper addressed to us.
    if ev == "CHAT_MSG_WHISPER" then return false end
    if isSecret(msg) or type(msg) ~= "string" then return false end
    -- Most lines carry no tag, so a plain find rejects them first.
    if not strfind(msg, "<LayerWeaver", 1, true) then return false end
    -- Most asks carry the LayerSwap tag after ours.
    local body = strmatch(msg, "<LayerWeaver([^<>]*)>%s*$") or strmatch(msg, "<LayerWeaver([^<>]*)>%s*<LS[^<>]*>%s*$")
    if not body then return false end
    if not (body == "" or strfind(body, "^ %d") or strfind(body, "^ want %d") or strfind(body, "^ not %d")) then return false end
    if isSecret(author) or type(author) ~= "string" or author == "" then return true end
    return NS.normalizeName(author) ~= NS.playerFullName()
end

-- Each localized system string becomes a pattern once.
local patterns = {}
-- Links keep their text. Colors, textures and atlases go.
local function stripMarkup(t)
    t = string.gsub(t, "|H.-|h(.-)|h", "%1")
    t = string.gsub(t, "|c%x%x%x%x%x%x%x%x", "")
    t = string.gsub(t, "|r", "")
    t = string.gsub(t, "|T.-|t", "")
    return (string.gsub(t, "|A.-|a", ""))
end

local function sysPattern(key)
    local g = _G[key]
    if isSecret(g) or type(g) ~= "string" or g == "" then return nil end
    local c = patterns[key]
    if c and c.from == g then return c.pat, c.first end
    -- Captures come out in text order. A locale may write "%2$s ... %1$s",
    -- so remember which capture holds the first argument.
    -- Counted after markup goes, since a player link drops one capture.
    local plain = stripMarkup(g)
    local first, n, found = 1, 0, false
    for d in string.gmatch(plain, "%%(%d*)%$?s") do
        n = n + 1
        if d == "1" and not found then
            first, found = n, true
        end
    end
    local t = string.gsub(plain, "%.$", "")
    t = string.gsub(t, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    t = string.gsub(t, "%%%%s", "(.-)")
    -- Some locales use positional specifiers such as %1$s.
    t = string.gsub(t, "%%%%%d%%%$s", "(.-)")
    t = "^" .. string.gsub(t, "^%s+", "") .. "%.?$"
    patterns[key] = { from = g, pat = t, first = first }
    return t, first
end

local function plainSysText(t)
    -- Most system lines carry no markup.
    if strfind(t, "|", 1, true) then t = stripMarkup(t) end
    return (string.gsub(t, "^%s+", ""))
end
NS.plainSysText = plainSysText

-- The first capture of the first key in keys whose line matches plain, so
-- each group of system lines is one loop.
local function sysMatchAny(keys, plain)
    for i = 1, #keys do
        local p, first = sysPattern(keys[i])
        local name = p and select(first, string.match(plain, p))
        if name then return name end
    end
    return nil
end
NS.sysMatchAny = sysMatchAny

local QUIET_INVITED = {
    "ERR_INVITED_TO_GROUP_SS",
    "ERR_INVITED_TO_GROUP_S",
}
-- Late invites that bounced because we already joined a host. Any host that
-- heard the ask can send one, not only the players we whispered.
local QUIET_BOUNCED = {
    "ERR_INVITED_ALREADY_IN_GROUP_SS",
    "ERR_INVITED_ALREADY_IN_GROUP_S",
}
local QUIET_NAMED = {
    "ERR_INVITE_PLAYER_S",
    "ERR_JOINED_GROUP_S",
    "ERR_LEFT_GROUP_S",
    "ERR_DECLINE_GROUP_S",
    "ERR_ALREADY_IN_GROUP_S",
}
local QUIET_LOOTS = {
    "ERR_SET_LOOT_GROUP",
    "ERR_SET_LOOT_FREEFORALL",
    "ERR_SET_LOOT_MASTER",
    "ERR_SET_LOOT_NBG",
    "ERR_SET_LOOT_PERSONAL",
    "ERR_SET_LOOT_ROUNDROBIN",
    "ERR_SET_LOOT_THRESHOLD_S",
}

function NS.filterSystemLine(_, _, text)
    local db = LayerWeaverDB
    if type(db) == "table" and db.quietChat == false then return false end
    if isSecret(text) or type(text) ~= "string" then return false end

    local plain = plainSysText(text)
    local now = GetTime()

    local name = sysMatchAny(QUIET_INVITED, plain)
    if name then
        local bare = NS.stripBrackets(name)
        if NS.isFriendOrGuild(bare) then return false end
        if NS.FOREVER and NS.requestWasAsked then return NS.requestWasAsked(bare, now) end
        return NS.requestIsAskingOrSwapGroup and NS.requestIsAskingOrSwapGroup() or false
    end

    name = sysMatchAny(QUIET_BOUNCED, plain)
    if name then
        local bare = NS.stripBrackets(name)
        if NS.isFriendOrGuild(bare) then return false end
        local asking = NS.requestIsAskingOrSwapGroup and NS.requestIsAskingOrSwapGroup()
        local inSwapGrp = NS.requestInSwapWindow and NS.requestInSwapWindow(now)
        return (asking or inSwapGrp or (NS.FOREVER and NS.requestWasAsked and NS.requestWasAsked(bare, now))) and true or false
    end

    name = sysMatchAny(QUIET_NAMED, plain)
    if name then
        local bare = NS.stripBrackets(name)
        if NS.isFriendOrGuild(bare) then return false end
        local hostedRecent = NS.hostIsQuietName and NS.hostIsQuietName(bare, now)
        local inSwapGrp = NS.requestInSwapWindow and NS.requestInSwapWindow(now)
        return (hostedRecent or inSwapGrp) and true or false
    end

    -- The loot lines name nobody, so any match counts.
    if sysMatchAny(QUIET_LOOTS, plain) then
        local activeLoot = NS.hostInLootWindow and NS.hostInLootWindow(now)
        local inSwapGrp = NS.requestInSwapWindow and NS.requestInSwapWindow(now)
        return (activeLoot or inSwapGrp) and true or false
    end

    local pLeft = sysPattern("ERR_LEFT_GROUP_YOU")
    if pLeft and string.match(plain, pLeft) then return (NS.requestInSwapWindow and NS.requestInSwapWindow(now)) and true or false end

    local pDisband = sysPattern("ERR_GROUP_DISBANDED")
    if pDisband and string.match(plain, pDisband) then
        local onlyOurs = NS.hostWasOnlyOurs and NS.hostWasOnlyOurs(now)
        local inSwapGrp = NS.requestInSwapWindow and NS.requestInSwapWindow(now)
        return (onlyOurs or inSwapGrp) and true or false
    end

    local pGone, goneFirst = sysPattern("ERR_CHAT_PLAYER_NOT_FOUND_S")
    name = pGone and select(goneFirst, string.match(plain, pGone))
    if name and NS.FOREVER and NS.requestWasAsked then return NS.requestWasAsked(NS.stripBrackets(name), now) end

    return false
end
