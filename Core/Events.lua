-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The addon's one event frame. Events are registered through pcall, since a
-- name one client lacks would otherwise stop the file from loading.

local ADDON, NS = ...
local isSecret = NS.isSecret
local normalizeName = NS.normalizeName
local strfind, strlower, strgmatch, strgsub = string.find, string.lower, string.gmatch, string.gsub
local strbyte, strmatch = string.byte, string.match

local REQUEST_WORDS = {
    inv = true,
    invite = true,
    hop = true,
    swap = true,
    switch = true,
    change = true,
    pls = true,
    plz = true,
    please = true,
    need = true,
    lf = true,
}
local BLOCK_WORDS = {
    wts = true,
    wtb = true,
    wtt = true,
    lfm = true,
    lfg = true,
    guild = true,
    raid = true,
    enchant = true,
    enchanting = true,
    recruiting = true,
    selling = true,
    buying = true,
    worldbuffs = true,
    autoinv = true,
}
local BLOCK_PHRASES = {
    "what layer",
    "which layer",
    "how many layer",
    "auto inv",
    "pst for",
}
local ASK_MAX_WORDS = 10

-- The player's own lists. Settings refills these tables in place.
local userAsk, userAskList, userAskLoose = NS.userAskWords, NS.userAskList, NS.userAskLoose
local userBlock, userPhrases = NS.userBlockWords, NS.userBlockPhrases

-- True when a word of the player's own appears anywhere in lower. Plain finds
-- only, so a chat line costs no allocation when the list is in use.
local function hasUserWord(lower)
    for i = 1, #userAskList do
        if strfind(lower, userAskList[i], 1, true) then return true end
    end
    return false
end

local function isRequest(msg, where)
    if isSecret(msg) or type(msg) ~= "string" then return false, "unreadable" end
    local lower = strlower(msg)
    local general = (where == "general" or where == "guild")
    -- Every ask says "layer", "inv" or one of the player's own words, so a few
    -- plain finds drop ordinary chat. General and guild asks need more than "inv".
    local layerFound = strfind(lower, "layer", 1, true)
    if not layerFound and not (not general and strfind(lower, "inv", 1, true)) and not hasUserWord(lower) then return false, "no layer word" end
    -- One pass with no word table, since this runs on every say, yell and whisper.
    local saysLayer, asks, invWord = false, false, false
    for w in strgmatch(lower, "%a+") do
        if BLOCK_WORDS[w] or userBlock[w] then return false, "blocked word" end
        if w == "layer" or w == "layers" then saysLayer = true end
        if REQUEST_WORDS[w] then asks = true end
        if w == "inv" or w == "invite" then invWord = true end
        -- A word of the player's own is a whole ask by itself.
        if userAsk[w] then
            saysLayer, asks = true, true
        end
    end
    for i = 1, #BLOCK_PHRASES do
        if strfind(lower, BLOCK_PHRASES[i], 1, true) then return false, "blocked phrase" end
    end
    for i = 1, #userPhrases do
        if strfind(lower, userPhrases[i], 1, true) then return false, "blocked phrase" end
    end
    for i = 1, #userAskLoose do
        if strfind(lower, userAskLoose[i], 1, true) then
            saysLayer, asks = true, true
            break
        end
    end
    if general then
        if saysLayer and asks then
            if select(2, strgsub(lower, "%S+", "")) > ASK_MAX_WORDS then return false, "too long" end
            return true
        end
        return false, saysLayer and "no request word" or "no layer word"
    end
    if saysLayer or invWord then return true end
    return false, "no layer word"
end

-- Strip an NWB or AutoLayer header and return its zone as the scope.
-- "<AZ> <ALZabcd> inv layer" carries a base 26 zone code (A is 0), and
-- "<AL2V1_9_7Z42>" a plain zone id. Both become the zone Host checks.
local function stripHeader(msg)
    if type(msg) ~= "string" then return msg, nil end
    if strbyte(msg, 1) ~= 60 then return msg, nil end -- '<'
    local rest, scope = msg, nil
    for _ = 1, 3 do
        local tag, following = strmatch(rest, "^<([^<>]*)>%s*(.*)$")
        if not tag then break end
        local code = strmatch(tag, "^[Aa][Ll][Zz](%a%a%a%a)$")
        if code then
            local zone = NS.anarchyZoneCode and NS.anarchyZoneCode(code)
            if zone and not scope then scope = tostring(zone) end
            rest = following
        elseif strmatch(tag, "^%a%a$") then
            rest = following
        else
            break
        end
    end
    if scope then return rest, scope end
    local zone, body = strmatch(msg, "^<AL%d+V%d+_%d+_%d+Z(%d+)>%s*(.*)$")
    if zone then return body, zone end
    local stripped = strgsub(msg, "^<AZ>%s*", "")
    return stripped, nil
end

local function isDirectAddonAsk(text)
    if type(text) ~= "string" then return false end
    if string.sub(text, 1, 3) == "lw:" then return false end
    return strfind(strlower(text), "inv layer", 1, true) ~= nil or strfind(text, "<LayerWeaver", 1, true) ~= nil
end

local frame = CreateFrame("Frame")
local enteredWorldOnce = false

local EVENTS_ALWAYS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_LOGOUT",
    "PLAYER_ENTERING_WORLD",
    "NAME_PLATE_UNIT_ADDED",
    "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_TARGET_CHANGED",
    "ZONE_CHANGED",
    "ZONE_CHANGED_INDOORS",
    "ZONE_CHANGED_NEW_AREA",
    "GROUP_ROSTER_UPDATE",
    "GROUP_JOINED",
    "GROUP_LEFT",
    "PARTY_INVITE_REQUEST",
    "PARTY_LOOT_METHOD_CHANGED",
    "CHAT_MSG_ADDON",
    "CHAT_MSG_CHANNEL",
    "CHAT_MSG_SAY",
    "CHAT_MSG_YELL",
    "CHAT_MSG_WHISPER",
    "CHAT_MSG_GUILD",
    "CHAT_MSG_SYSTEM",
    "UI_ERROR_MESSAGE",
    "CHANNEL_COUNT_UPDATE",
    "WHO_LIST_UPDATE",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD",
    "PLAYER_ALIVE",
    "PLAYER_UNGHOST",
    "ADDON_ACTION_FORBIDDEN",
    "ADDON_ACTION_BLOCKED",
    "GUILD_ROSTER_UPDATE",
}

local EVENTS_FOREVER = {
    "SHARD_TRANSFER_IMMINENT",
    "SHARD_TRANSFER",
    "SHARD_TRANSFER_CANCELLED",
    "CHAT_MSG_MONSTER_SAY",
    "CHAT_MSG_MONSTER_YELL",
    "CHAT_MSG_MONSTER_EMOTE",
}

for _, ev in ipairs(EVENTS_ALWAYS) do
    pcall(frame.RegisterEvent, frame, ev)
end
if NS.FOREVER then
    for _, ev in ipairs(EVENTS_FOREVER) do
        pcall(frame.RegisterEvent, frame, ev)
    end
end

-- Pressing Enter on a prepared guild ask sends its notes first.
if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
    pcall(EventRegistry.RegisterCallback, EventRegistry, "ChatFrame.OnEditBoxPreSendText", function(_, box)
        if NS.sendPreSend then NS.sendPreSend(box) end
    end, ADDON)
end

local function installFilters()
    local function chatFilter(cf, ev, msg, author, a5, a6, a7, a8, a9, a10, channelBase)
        return NS.filterChatLine(cf, ev, msg, author, a5, a6, a7, a8, a9, a10, channelBase)
    end
    for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_WHISPER" }) do
        NS.addChatFilter(ev, chatFilter)
    end
    -- Every chat frame that shows system lines asks about the same line in
    -- the same frame, so the first answer is reused for the rest.
    local sysText, sysAt, sysHide
    -- xpcall takes no arguments in Lua 5.1, so the line waits in an upvalue
    -- and no closure is made per line.
    local runText
    local function runSystemFilter()
        return NS.filterSystemLine(nil, nil, runText)
    end
    NS.addChatFilter("CHAT_MSG_SYSTEM", function(_, _, text)
        if isSecret(text) or type(text) ~= "string" then return false end
        local now = GetTime()
        if text == sysText and now == sysAt then return sysHide end
        runText = text
        local ok, hide = xpcall(runSystemFilter, NS.reportError)
        sysText, sysAt, sysHide = text, now, ok and hide == true
        return sysHide
    end)
end

-- One ticker for every once-a-second job. Each job runs on its own, so an
-- error in one is still reported but cannot stop the others or the ticker.
local report = NS.reportError

local TICK_JOBS = {
    function()
        NS.hostOnCombat(nil)
    end,
    function()
        NS.hostTick()
    end,
    function()
        NS.layerTick()
    end,
    function()
        NS.requestTick()
    end,
    function()
        NS.sendTick()
    end,
    function()
        if NS.onTickRefresh then NS.onTickRefresh() end
    end,
}

local function housekeeping()
    for i = 1, #TICK_JOBS do
        xpcall(TICK_JOBS[i], report)
    end
end

if NS.newTicker then NS.newTicker(1, housekeeping) end

local function chatWhere(event, channelBase)
    if event == "CHAT_MSG_GUILD" then return "guild" end
    if event == "CHAT_MSG_WHISPER" then return "whisper" end
    if event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" then return "say" end
    if event == "CHAT_MSG_CHANNEL" then
        if not isSecret(channelBase) and type(channelBase) == "string" and strlower(channelBase) == NS.LAYER_CHANNEL then return "layer" end
        -- Any other channel the player sits in counts as general chat.
        return "general"
    end
    return nil
end

-- One handler per event, so a busy chat event costs one table lookup instead
-- of a walk down a chain of name comparisons.
local handlers = {}

local function refresh()
    if NS.onRefresh then NS.onRefresh() end
end

-- One failing load, login or logout step must not skip the others.
local function step(fn, arg)
    if type(fn) ~= "function" then return end
    xpcall(function()
        fn(arg)
    end, NS.reportError)
end

handlers.ADDON_LOADED = function(name)
    if name ~= ADDON then return end
    -- Every later addon load would otherwise run through this dispatcher.
    frame:UnregisterEvent("ADDON_LOADED")
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    -- A retired setting. The window look is fixed now.
    LayerWeaverDB.look = nil
    -- The radius button steps through these four values only.
    local yards = LayerWeaverDB.skipNearYards
    if not (yards == 50 or yards == 100 or yards == 150 or yards == 200) then LayerWeaverDB.skipNearYards = nil end
    installFilters()
    step(NS.settingsLoadDB)
    step(NS.layerLoadDB)
    step(NS.hostLoadDB)
    NS.log("loaded", NS.FOREVER and "Forever" or NS.TBC and "TBC" or "Classic")
end

handlers.PLAYER_LOGIN = function()
    NS.requestGuildRoster()
    if NS.anarchyOnLogin then NS.anarchyOnLogin() end
    if NS.minimapInit then NS.minimapInit() end
    if NS.tooltipInit then NS.tooltipInit() end
    if NS.miniBarInit then NS.miniBarInit() end
    NS.log("login", NS.fullName("player") or "?")
end

handlers.PLAYER_ENTERING_WORLD = function(isInitialLogin, isReloadingUi)
    -- A loading screen can move us, so the zone cache goes.
    NS.invalidateZoneCache()
    -- A reload inside a forced read must put the plates back first.
    if NS.Layer_forceRestore then NS.Layer_forceRestore() end
    if not enteredWorldOnce then
        enteredWorldOnce = true
        step(NS.hostOnEnterWorld, isInitialLogin == true)
        -- Hosting restored from the save notifies no one, and logout undid
        -- the mute, so put it back here.
        step(NS.noticeSyncSounds)
        step(NS.anarchyOnEnterWorld, isReloadingUi == true)
        if isReloadingUi == true then
            step(NS.layerMarkReload)
            step(NS.layerRestoreOwn)
        else
            step(NS.layerDropKept, "login")
        end
    end
    NS.layerScanVisible("entering world")
    -- Friendly nameplates are off by default, so read once with them on.
    if NS.layerForceSoon then NS.layerForceSoon("login") end
end

handlers.PLAYER_LOGOUT = function()
    step(NS.noticeRestoreSounds)
    -- Put the plates back before the save.
    step(NS.Layer_forceRestore)
    step(NS.hostKeep)
    step(NS.layerSaveDB)
end

handlers.GUILD_ROSTER_UPDATE = function()
    NS.invalidateGuildCache()
end

handlers.NAME_PLATE_UNIT_ADDED = function(unit)
    NS.layerObserve(unit)
end

handlers.UPDATE_MOUSEOVER_UNIT = function()
    NS.layerObserve("mouseover")
end

handlers.PLAYER_TARGET_CHANGED = function()
    NS.layerObserve("target")
end

-- A monster chat line carries the speaker's GUID twelfth.
local function onMonsterChat(_, _, _, _, _, _, _, _, _, _, _, guid)
    if not isSecret(guid) and type(guid) == "string" then NS.layerObserve("npc chat", guid) end
end
handlers.CHAT_MSG_MONSTER_SAY = onMonsterChat
handlers.CHAT_MSG_MONSTER_YELL = onMonsterChat
handlers.CHAT_MSG_MONSTER_EMOTE = onMonsterChat

local function onZoneChanged(event)
    -- An indoor subzone move keeps the zone, so only real changes drop the cache.
    if event ~= "ZONE_CHANGED_INDOORS" then NS.invalidateZoneCache() end
    if event == "ZONE_CHANGED_NEW_AREA" then
        NS.layerOnBorder()
        if NS.anarchyOnZone then NS.anarchyOnZone() end
        -- A read started before the border would land on the old layer.
        if NS.layerForceSoon then NS.layerForceSoon("border") end
    end
    NS.layerRestoreOwn()
    NS.layerScanVisible("zone change")
    refresh()
end

local function evictionLeft()
    return type(GetEvictionTimeRemaining) == "function" and NS.safeNum(GetEvictionTimeRemaining) or nil
end

handlers.SHARD_TRANSFER_IMMINENT = function()
    local left = evictionLeft()
    NS.layerOnEvict(left)
    NS.Layer_markShard()
    NS.log("shard", "imminent", left)
    refresh()
end

handlers.SHARD_TRANSFER_CANCELLED = function()
    local left = evictionLeft()
    if left and left > 0 then
        NS.layerOnEvict(left)
    else
        NS.layerClearEvict()
    end
    NS.log("shard", "cancelled", left)
    refresh()
end

handlers.SHARD_TRANSFER = function()
    NS.hostOnShardTransfer(NS.layerEvictLeft() ~= nil)
    NS.layerOnShardTransfer()
    NS.requestOnShardTransfer()
    refresh()
end

-- Arg 6 is the Forever shard flag (docs call it allowMultipleRoles): saved logs
-- show false for a host on the asker's shard, true for one that moves them.
handlers.PARTY_INVITE_REQUEST = function(inviter, _, _, _, _, shardArg)
    NS.requestOnInvite(inviter, shardArg)
end

-- The party leader is the host who invited us; party1 is only a fallback.
local PARTY_UNITS = { "party1", "party2", "party3", "party4" }
local function partyLeader()
    if type(UnitIsGroupLeader) == "function" then
        for i = 1, #PARTY_UNITS do
            local ok, lead = pcall(UnitIsGroupLeader, PARTY_UNITS[i])
            if ok and not isSecret(lead) and lead == true then return PARTY_UNITS[i] end
        end
    end
    return "party1"
end

-- Roster events repeat in any party, so a join counts only on entering a
-- group or while an ask waits for its host.
local wasGrouped = false
local function onRoster()
    NS.hostOnRoster()
    local grouped = IsInGroup()
    if not NS.requestInGroup() and grouped and not IsInRaid() then
        if not wasGrouped or NS.requestIsActive() then
            local inviter = NS.fullName(partyLeader())
            if inviter then NS.requestOnGroupJoin(inviter) end
        end
    elseif not grouped then
        NS.requestOnGroupLeft()
    end
    wasGrouped = grouped and true or false
end
handlers.GROUP_ROSTER_UPDATE = onRoster
handlers.GROUP_JOINED = onRoster
handlers.GROUP_LEFT = onRoster
handlers.PARTY_LOOT_METHOD_CHANGED = onRoster

-- Every addon's traffic arrives here, so a foreign prefix leaves before any
-- other check.
handlers.CHAT_MSG_ADDON = function(prefix, text, chatType, sender)
    if isSecret(prefix) then return end
    if prefix ~= NS.ADDON_PREFIX and prefix ~= NS.LS_PREFIX and not (NS.ANARCHY_PREFIXES and NS.ANARCHY_PREFIXES[prefix]) then return end
    if isSecret(chatType) or isSecret(text) or isSecret(sender) then return end
    -- Our own channel and guild notes come back to us on every prefix.
    if normalizeName(sender) == NS.playerFullName() then return end
    if NS.ANARCHY_PREFIXES and NS.ANARCHY_PREFIXES[prefix] then
        NS.anarchyOnAddon(prefix, text, chatType, sender)
        return
    end
    -- LayerSwap notes carry their own prefix and go through Compat.
    if prefix == NS.LS_PREFIX then
        NS.lsOnNote(text, sender, chatType)
        return
    end
    if prefix ~= NS.ADDON_PREFIX then return end
    if chatType == "WHISPER" and isDirectAddonAsk(text) then
        local cleanMsg, scope = stripHeader(text)
        local tag = NS.parseRouteTag(cleanMsg)
        NS.hostOnRequest("direct", cleanMsg, sender, tag, scope)
    else
        NS.hostOnNote(text, sender, chatType)
    end
end

-- CHAT_MSG_CHANNEL puts the channel base name ninth.
local function onChat(event, msg, sender, _, _, _, _, _, _, channelBase)
    if isSecret(msg) or isSecret(sender) then return end
    local where = chatWhere(event, channelBase)
    if not where then return end

    if
        type(msg) == "string"
        and strbyte(msg, 1) == 91 -- '['
        and (strfind(msg, "^%[NWB%]") or strfind(msg, "^%[AutoLayer%]"))
    then
        return
    end

    local cleanMsg, scope = stripHeader(msg)
    if normalizeName(sender) == NS.playerFullName() then
        NS.requestOnEcho(where, cleanMsg)
        return
    end

    if not isRequest(cleanMsg, where) then return end

    local tag = NS.parseRouteTag(cleanMsg)
    -- A restricted realm answers only whispers, guild and General.
    if NS.FOREVER and NS.sendRestricted() and where ~= "whisper" and where ~= "guild" and where ~= "general" then return end

    NS.hostOnRequest(where, cleanMsg, sender, tag, scope)
end

local function onSystemText(text, isError, errorType)
    if isSecret(text) or type(text) ~= "string" then return end
    NS.hostFreePending(text)
    -- Errors near our own group actions or asks go to the log with their
    -- text, since the game's error sound alone does not say which it was.
    if isError and (NS.groupActionRecent(GetTime(), 5) or NS.requestIsActive()) then NS.log("uiError", text, not isSecret(errorType) and tostring(errorType) or nil) end
end

handlers.CHAT_MSG_SYSTEM = function(text)
    onSystemText(text, false, nil)
end

handlers.UI_ERROR_MESSAGE = function(errorType, text)
    onSystemText(text, true, errorType)
end

handlers.WHO_LIST_UPDATE = function()
    -- The player's own /who needs nothing from us, so skip building the list.
    if not NS.requestWhoSearching() then return end
    local fl = C_FriendList
    if type(fl) ~= "table" or type(fl.GetNumWhoResults) ~= "function" then return end
    local ok, n = pcall(fl.GetNumWhoResults)
    if not ok or isSecret(n) or type(n) ~= "number" then return end
    -- An empty list still ends the search, instead of waiting for the timeout.
    local entries = {}
    for i = 1, (n > 0 and n or 0) do
        local okI, info = pcall(fl.GetWhoInfo, i)
        if okI and not isSecret(info) and type(info) == "table" and not isSecret(info.fullName) and type(info.fullName) == "string" and info.fullName ~= "" then
            entries[#entries + 1] = {
                fullName = info.fullName,
                area = (not isSecret(info.area) and type(info.area) == "string") and info.area or nil,
                fullGuildName = (not isSecret(info.fullGuildName) and type(info.fullGuildName) == "string") and info.fullGuildName or nil,
            }
        end
    end
    NS.requestOnWhoResults(entries)
end

local function onBlocked(addon, fn)
    if addon == ADDON and type(fn) == "string" and not isSecret(fn) and strfind(fn, "LootMethod", 1, true) then NS.hostSetLootBlocked() end
end
handlers.ADDON_ACTION_BLOCKED = onBlocked
handlers.ADDON_ACTION_FORBIDDEN = onBlocked

handlers.PLAYER_REGEN_DISABLED = function()
    NS.hostOnCombat("PLAYER_REGEN_DISABLED")
    refresh()
end

handlers.PLAYER_REGEN_ENABLED = function()
    NS.hostOnCombat("PLAYER_REGEN_ENABLED")
    -- Finish a restore combat held back, then retry the skipped read.
    if NS.Layer_forceRestore then NS.Layer_forceRestore() end
    if NS.layerForceSoon then NS.layerForceSoon("combat end") end
    refresh()
end

handlers.CHANNEL_COUNT_UPDATE = refresh
handlers.PLAYER_DEAD = refresh
handlers.PLAYER_ALIVE = refresh
handlers.PLAYER_UNGHOST = refresh

-- These handlers read the event name, so it is passed first.
local WITH_EVENT = {
    ZONE_CHANGED = onZoneChanged,
    ZONE_CHANGED_INDOORS = onZoneChanged,
    ZONE_CHANGED_NEW_AREA = onZoneChanged,
    CHAT_MSG_CHANNEL = onChat,
    CHAT_MSG_SAY = onChat,
    CHAT_MSG_YELL = onChat,
    CHAT_MSG_WHISPER = onChat,
    CHAT_MSG_GUILD = onChat,
}

frame:SetScript("OnEvent", function(_, event, ...)
    local withEvent = WITH_EVENT[event]
    if withEvent then return withEvent(event, ...) end
    local handler = handlers[event]
    if handler then return handler(...) end
end)
