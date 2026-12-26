-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Reads a chat line and says whether it asks for a layer invite. Also strips
-- the headers NovaWorldBuffs and AutoLayer put before an ask.

local _, NS = ...
local isSecret = NS.isSecret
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

function NS.isRequest(msg, where)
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
function NS.stripHeader(msg)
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

function NS.isDirectAddonAsk(text)
    if type(text) ~= "string" then return false end
    if string.sub(text, 1, 3) == "lw:" then return false end
    return strfind(strlower(text), "inv layer", 1, true) ~= nil or strfind(text, "<LayerWeaver", 1, true) ~= nil
end
