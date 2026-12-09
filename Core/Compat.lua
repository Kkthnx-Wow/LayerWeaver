-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- LayerSwap interop, so its users and ours can ask and host for each other.
-- Notes on the "LayerSwap" prefix
--   "inv layer <LS 1429 not 7088-2 r3 48.2,42.5>"  an ask
--   "heard <asker>|<layer>|<zone>|<h|s|p|o|->"      a host's reply
--   "claim <asker>"                                 the sender invites that asker
--   "same"                                          the sender shares the asker's layer
--   "pos <map> <x> <y>" and "posm ..."             the asker's position in yards
-- Both addons read layer ids from creature GUIDs, so the ids compare directly.
-- This file only translates. Host and Request still decide every invite, and
-- a tag marked ls gets its replies back in LayerSwap's own words.

local _, NS = ...

NS.LS_PREFIX = "LayerSwap"
NS.LS_RULES = 3 -- rule generation LayerSwap's hosts require in a tag

NS.registerPrefix(NS.LS_PREFIX)

-- The <LS ...> tag has our tag's grammar, so Send.parseTagWith reads both.
-- ls marks an asker who reads only LayerSwap's prefix.
function NS.lsParseTag(msg)
    local tag = NS.parseTagWith(msg, "LS")
    if tag then tag.ls = true end
    return tag
end

-- One note on LayerSwap's prefix. CHANNEL and GUILD follow our own route.
function NS.lsSendNote(kind, channel, text)
    return NS.sendAddon(NS.LS_PREFIX, text, kind, channel)
end

-- A LayerSwap host refuses a hidden-whisper ask without its rules field.
function NS.lsBuildTag(zone, want, avoid, more, fx, fy)
    return NS.buildTagWith("LS", NS.LS_RULES, zone, want, avoid, more, fx, fy)
end

-- LayerSwap hosts read only their own prefix, so the same ask goes out again
-- under it.
function NS.lsSendAsk(toName, text)
    if not NS.FOREVER then return nil end
    return NS.lsSendNote("WHISPER", toName, text)
end

-- Returns true when the note was LayerSwap's and has been handled.
function NS.lsOnNote(text, sender, chatType)
    if NS.isSecret(text) or NS.isSecret(sender) then return false end
    if type(text) ~= "string" or type(sender) ~= "string" or sender == "" then return false end

    local asker, layer, zone, mark = string.match(text, "^heard%s+(.-)|([^|]*)|([^|]*)|([^|]*)$")
    if asker then
        -- h invites, s skips, p and o are host on and off, - is an older client
        NS.hostOnNote("lw:heard " .. asker .. "|" .. layer .. "|" .. zone .. "|" .. mark, sender)
        return true
    end

    local claimed = string.match(text, "^claim%s+(.+)$")
    if claimed then
        NS.hostOnNote("lw:claim " .. claimed, sender, chatType)
        return true
    end

    if text == "same" then
        NS.requestOnSame(NS.normalizeName(sender))
        return true
    end

    if string.find(text, "^posm? ") then
        NS.hostOnNote("lw:" .. text, sender)
        return true
    end

    -- A LayerSwap ask by hidden whisper is the ask line itself. Only a
    -- whisper counts, as on our own prefix, since a direct ask is never claimed.
    if NS.FOREVER and chatType == "WHISPER" and string.find(text, "inv layer", 1, true) then
        -- Our own askers send this copy beside the one on our prefix, which
        -- the host already read.
        if NS.parseRouteTag(text) then return true end
        local tag = NS.lsParseTag(text)
        NS.log("lsAsk", NS.normalizeName(sender), tag and tostring(tag.zone) or nil)
        NS.hostOnRequest("direct", text, sender, tag, nil)
        return true
    end

    return false
end
