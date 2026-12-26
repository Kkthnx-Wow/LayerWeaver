-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Outgoing routes, the addon prefix, the chat box fallback and chat filters.
-- A Forever realm that restricts addon chat gets the ask by hidden whisper.
-- Classic and TBC use the "layer" channel, then General.
-- Wire format on prefix "LayerWeaver1" is "lw:<kind> <payload>", and a direct
-- ask is "inv layer <LayerWeaver ...>". On Forever an ask for any other layer
-- goes to the layer channel as "<AZ> <ALZcode> inv layer" and to guild as
-- "inv layer", with the details in notes beside it.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local strfind, strmatch = string.find, string.match

NS.LAYER_CHANNEL = "layer"
NS.ADDON_PREFIX = "LayerWeaver1"

local KIND_RULES = 3 -- protocol rules version in our tag
local ECHO_WAIT = 3 -- seconds to wait for our echo after the chat box clears
local BOX_TTL = 600 -- longest a prepared ask may wait unread
local REPEAT_WAIT = 60 -- seconds before the same route may ask again without an invite

NS.registerPrefix(NS.ADDON_PREFIX)

function NS.sendRestricted()
    if not NS.FOREVER then return false end
    local f = C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
    if type(f) ~= "function" then return false end
    local ok, v = pcall(f)
    return ok and not isSecret(v) and v == true
end

-- A transient refusal holds only its own target for REFUSAL_WAIT, so one
-- offline player or an unjoined channel never silences the rest.
local REFUSAL_WAIT = 60

-- Enum.SendAddonMessageResult, the same on all three clients.
-- 3 and 8 are throttles on the whole send type, so they pause it briefly.
-- 7 and 10 mean not joined yet, 11 is a lockdown and 12 an offline target.
-- Only 1 and 4 say this type can never work. Any other code fails that one
-- message and holds nothing.
local THROTTLE = { [3] = true, [8] = true }
local THROTTLE_WAIT = 2
local TRANSIENT = { [7] = true, [10] = true, [11] = true, [12] = true }
local PERMANENT = { [1] = true, [4] = true }
local comms = {} -- [kind] = { off = true, [key] = at seconds }
local throttledUntil = {} -- [kind] = GetTime() the throttle pause ends

local function commsKey(kind, channel)
    if kind == "CHANNEL" then return tostring(channel) end
    if kind == "WHISPER" then return NS.normalizeName(channel) or tostring(channel) end
    return "guild"
end

-- Drop transient marks older than the window, so the table stays small.
function NS.sendTick()
    local now = GetTime()
    for kind, marks in pairs(comms) do
        for key, at in pairs(marks) do
            if key ~= "off" and type(at) == "number" and now - at >= REFUSAL_WAIT then marks[key] = nil end
        end
        if not next(marks) then comms[kind] = nil end
    end
end

-- Returns true and "off" for a permanent hold, true, "wait" and the seconds
-- left while the whole send type is throttled, or true, "hold" and the
-- seconds left while only this target is held after a refusal.
local function gate(kind, key, now)
    local pause = throttledUntil[kind]
    if pause then
        if now < pause then return true, "wait", pause - now end
        throttledUntil[kind] = nil
    end
    local marks = comms[kind]
    if not marks then return false end
    if marks.off then return true, "off" end
    local at = marks[key]
    if type(at) ~= "number" then return false end
    local left = REFUSAL_WAIT - (now - at)
    if left > 0 then return true, "hold", left end
    return false
end

-- Returns the result code, nil and the gate's reason, or "error:<...>" when
-- the call itself failed.
local function sendNote(kind, channel, text)
    if not kind or not text then return nil, "off" end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return nil, "off" end
    if kind == "CHANNEL" and (not channel or channel == 0) then return nil, "off" end
    if kind == "WHISPER" and (type(channel) ~= "string" or channel == "") then return nil, "off" end
    if kind == "GUILD" and not IsInGuild() then return nil, "off" end

    local key = commsKey(kind, channel)
    local now = GetTime()
    local held, why, wait = gate(kind, key, now)
    if held then return nil, why, wait end

    local ok, res = pcall(C_ChatInfo.SendAddonMessage, NS.ADDON_PREFIX, text, kind, channel)
    if not ok then return "error:" .. tostring(res) end
    if isSecret(res) then return "secret" end

    if THROTTLE[res] then
        if not throttledUntil[kind] then NS.log("comms", kind, "throttled", tostring(res)) end
        throttledUntil[kind] = now + THROTTLE_WAIT
        return res
    end

    local marks = comms[kind]
    if res == 0 then
        if marks and marks[key] then
            marks[key] = nil
            if not next(marks) then comms[kind] = nil end
            NS.log("comms", kind, "ok", "0")
        end
        return 0
    end

    if not marks then
        marks = {}
        comms[kind] = marks
    end
    if TRANSIENT[res] then
        if marks[key] == nil then NS.log("comms", kind, "refused", tostring(res)) end
        marks[key] = now
        NS.sendTick()
    elseif PERMANENT[res] then
        if not marks.off then NS.log("comms", kind, "off", tostring(res)) end
        marks.off = true
    else
        NS.log("comms", kind, "failed", tostring(res))
        if not next(marks) then comms[kind] = nil end
    end
    return res
end
NS.sendNote = sendNote

function NS.sendWhisper(toName, text)
    return sendNote("WHISPER", toName, text)
end

function NS.sendGuild(text)
    return sendNote("GUILD", nil, text)
end

function NS.sendChannel(text)
    local id = NS.layerChannelId()
    if not id then return nil end
    return sendNote("CHANNEL", id, text)
end

function NS.sendGeneral(text)
    local id = NS.generalChannelId()
    if not id then return nil end
    return sendNote("CHANNEL", id, text)
end

-- Another addon's protocol, with our pcall and secret checks but no gate.
function NS.sendAddon(prefix, text, chatType, target)
    if type(prefix) ~= "string" or prefix == "" or type(text) ~= "string" then return nil end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return nil end
    if chatType == "WHISPER" and (type(target) ~= "string" or target == "") then return nil end
    if chatType == "CHANNEL" and (type(target) ~= "number" or target == 0) then return nil end
    if chatType == "GUILD" and type(IsInGuild) == "function" and not IsInGuild() then return nil end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, prefix, text, chatType, target)
    if not ok or isSecret(result) then return nil end
    return result
end

-- The chat type and channel that reach the place an ask was heard, or nil
-- for a route with no shared channel. The channel is nil until it is joined.
function NS.sendRouteTarget(where)
    if where == "guild" then return "GUILD", nil end
    if where == "layer" then return "CHANNEL", NS.layerChannelId() end
    if where == "general" then return "CHANNEL", NS.generalChannelId() end
    return nil
end

function NS.sendAskChat(text, route)
    if route == "guild" and not IsInGuild() then return false, "not in guild" end
    local kind, channel = NS.sendRouteTarget(route)
    if not kind then return false, "unknown route" end
    if kind == "CHANNEL" and not channel then return false, route .. " channel not joined" end
    return NS.sendChatMessage(text, kind, channel)
end

function NS.layerChannelId()
    local id = GetChannelName(NS.LAYER_CHANNEL)
    if isSecret(id) or type(id) ~= "number" or id == 0 then return nil end
    return id
end

function NS.layerChannelListed()
    if type(GetNumDisplayChannels) ~= "function" then return false end
    local ok, n = pcall(GetNumDisplayChannels)
    if not ok or isSecret(n) or type(n) ~= "number" then return false end
    for i = 1, n do
        local okI, name = pcall(GetChannelDisplayInfo, i)
        if okI and not isSecret(name) and type(name) == "string" and string.lower(name) == NS.LAYER_CHANNEL then return true end
    end
    return false
end

function NS.layerChannelDisabled()
    if type(GetChannelList) ~= "function" then return false end
    local ok, list = pcall(function()
        return { GetChannelList() }
    end)
    if not ok or type(list) ~= "table" then return false end
    for i = 1, #list, 3 do
        local name, disabled = list[i + 1], list[i + 2]
        if not isSecret(name) and type(name) == "string" and string.lower(name) == NS.LAYER_CHANNEL then return not isSecret(disabled) and disabled == true end
    end
    return false
end

function NS.layerChannelState()
    local id = NS.layerChannelId()
    if not id then return "not joined", 0 end
    if NS.layerChannelDisabled() then return "disabled", id end
    if not NS.layerChannelListed() then return "not listed", id end
    return "ok", id
end

-- Needs a hardware event.
function NS.joinLayerChannel()
    if type(JoinChannelByName) == "function" then
        local ok = pcall(JoinChannelByName, NS.LAYER_CHANNEL)
        if not ok then return false end
        -- Clear transient channel marks so the new id is tried at once.
        local marks = comms.CHANNEL
        if marks then
            for key in pairs(marks) do
                if key ~= "off" then marks[key] = nil end
            end
            if not next(marks) then comms.CHANNEL = nil end
        end
        return true
    end
    return false
end

function NS.generalChannelId()
    local f = C_ChatInfo and C_ChatInfo.GetGeneralChannelLocalID
    if type(f) == "function" then
        local ok, id = pcall(f)
        if ok and not isSecret(id) and type(id) == "number" and id > 0 then return id end
    end
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    if type(info) ~= "function" then return nil end
    local max = (Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatChannels) or 20
    for i = 1, max do
        local ok, id, name = pcall(GetChannelName, i)
        if ok and not isSecret(id) and type(id) == "number" and id > 0 and not isSecret(name) and type(name) == "string" then
            local okI, c = pcall(info, name)
            if okI and type(c) == "table" and not isSecret(c) and not isSecret(c.zoneChannelID) and c.zoneChannelID == 1 then return id end
        end
    end
    return nil
end

-- Returns "direct", "layer", "join_layer", "general" or nil.
function NS.sendRoute()
    if NS.FOREVER and NS.sendRestricted() then
        local fl = C_FriendList
        if type(fl) == "table" and type(fl.SendWho) == "function" and type(fl.GetNumWhoResults) == "function" and type(fl.GetWhoInfo) == "function" then return "direct" end
        if NS.generalChannelId() then return "general" end
        if NS.layerChannelId() then return "layer" end
        return nil
    end

    -- Prefer the layer channel over General.
    local state = NS.layerChannelState()
    if state == "ok" then return "layer" end
    if state == "not joined" then return "join_layer" end
    if NS.generalChannelId() then return "general" end
    if state == "not listed" then return "layer" end
    return nil
end

function NS.sendRouteName(route)
    if route == "direct" then return L["players in your zone (hidden whisper)"] end
    if route == "general" then return L["General"] end
    if route == "guild" then return L["your guild"] end
    if route == "layer" then return L["the layer channel"] end
    if route == "join_layer" then return L["layer channel (joining)"] end
    return L["nowhere"]
end

-- <prefix zone [want id | not id ...] r<n> [x,y]>. LayerSwap's tag uses the
-- same grammar, so one builder and one parser serve both.
function NS.buildTagWith(prefix, rules, zone, want, avoid, more, fx, fy)
    local parts = { "<" .. prefix }
    if zone then parts[#parts + 1] = tostring(zone) end
    if want then
        parts[#parts + 1] = "want " .. want
    elseif avoid then
        parts[#parts + 1] = "not " .. avoid
        if more then
            for _, id in ipairs(more) do
                parts[#parts + 1] = "not " .. id
            end
        end
    end
    if zone then parts[#parts + 1] = "r" .. rules end
    if zone and fx and fy then parts[#parts + 1] = string.format("%.1f,%.1f", fx * 100, fy * 100) end
    return table.concat(parts, " ") .. ">"
end

function NS.buildRouteTag(zone, want, avoid, more, fx, fy)
    return NS.buildTagWith("LayerWeaver", KIND_RULES, zone, want, avoid, more, fx, fy)
end

-- One pattern per tag prefix, built on first use.
local tagPatterns = {}

function NS.parseTagWith(msg, prefix)
    if not NS.FOREVER or isSecret(msg) or type(msg) ~= "string" then return nil end
    local pat = tagPatterns[prefix]
    if not pat then
        pat = "<" .. string.gsub(prefix, "%W", "%%%0") .. "([^<>]*)>"
        tagPatterns[prefix] = pat
    end
    local body = string.match(msg, pat)
    if not body then return nil end

    local px, py = string.match(body, "(%d+%.?%d*),(%d+%.?%d*)%s*$")
    local pos
    if px and py then
        local x, y = tonumber(px), tonumber(py)
        if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then pos = { x = x, y = y } end
    end

    local avoids = {}
    for id in string.gmatch(body, "not%s+(%d+%-%d+)") do
        avoids[#avoids + 1] = id
    end

    return {
        zone = string.match(body, "^%s*(%d+)%s") or string.match(body, "^%s*(%d+)%s*$"),
        want = string.match(body, "want%s+(%d+%-%d+)"),
        avoid = string.match(body, "not%s+(%d+%-%d+)"),
        avoids = avoids,
        pos = pos,
        rules = tonumber(string.match(" " .. body .. " ", "%sr(%d+)%s")),
    }
end

function NS.parseRouteTag(msg)
    return NS.parseTagWith(msg, "LayerWeaver")
end

local ASK_MAX = 240 -- 255 less room for "/g " or "/12 " on the chat box route

function NS.buildAskText(wantId, fromId, more, pos, route)
    local text = "inv layer"
    if not NS.FOREVER then
        local numbers = {}
        if wantId then
            local l = NS.layers[wantId]
            if l and l.nwb then numbers = { l.nwb } end
        else
            local mine, count = NS.nwbLayer(), NS.nwbLayerCount()
            if mine and count then
                for n = 1, count do
                    if n ~= mine then numbers[#numbers + 1] = n end
                end
            end
        end
        if #numbers > 0 then text = "inv layer " .. table.concat(numbers, ",") end
        if NS.TBC then text = NS.autoLayerHeader() .. " " .. text end
        return text
    end
    -- AutoLayer readers drop a line with any digit after its headers. A
    -- named layer still needs our tag, since they cannot ask for one.
    if not wantId and route == "guild" then return text end
    if not wantId and route == "layer" then
        local line = NS.autoLayerLine()
        if line then return line end
    end
    local zone = NS.playerZoneId()
    local fx, fy
    if pos then
        fx, fy = pos.fx, pos.fy
    end
    local avoid = (not wantId) and fromId or nil
    -- LayerSwap hosts skip an ask without their own tag. Here that is the
    -- hidden whisper and a named-layer ask. General keeps our tag alone.
    local withLs = (route == "layer" or route == "direct" or route == "guild") and NS.lsBuildTag
    local count = more and #more or 0

    local function line(n)
        local extra
        if n > 0 then
            extra = {}
            for i = 1, n do
                extra[i] = more[i]
            end
        end
        local tag = NS.buildRouteTag(zone, wantId, avoid, extra, fx, fy)
        if withLs then tag = tag .. " " .. NS.lsBuildTag(zone, wantId, avoid, extra, fx, fy) end
        return "inv layer " .. tag
    end

    text = line(count)
    -- The client drops a line over 255 bytes (see ASK_MAX). Trim trailing avoid
    -- ids until it fits, never the zone, want or rules mark.
    while #text > ASK_MAX and count > 0 do
        count = count - 1
        text = line(count)
    end
    return text
end

-- The notes that go beside a Forever chat ask. A plain ask carries no tag,
-- so our hosts read the zone, the layers and the position from these.
function NS.sendAskNotes(sendFn, posText, wantId, fromId, seenText)
    if posText then sendFn(posText) end
    local z = NS.playerZoneId()
    if z then sendFn("lw:zone " .. tostring(z)) end
    sendFn((wantId and ("lw:want " .. wantId)) or (fromId and ("lw:not " .. fromId)) or "lw:any")
    if seenText then sendFn(seenText) end
end

-- On a restricted realm the ask waits in the chat box for the player's Enter.
local boxSeq = 0
local boxPending = nil
local boxTicker = nil
local boxDropCb = nil

local function activeEditBox()
    local f = ChatFrameUtil and ChatFrameUtil.GetActiveWindow
    local box = type(f) == "function" and select(2, pcall(f)) or nil
    if type(box) ~= "table" then box = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox end
    if type(box) ~= "table" then box = _G.ChatFrame1EditBox end
    return type(box) == "table" and box or nil
end

local function readBoxText()
    local box = activeEditBox()
    if not (box and type(box.GetText) == "function") then return nil end
    local ok, s = pcall(box.GetText, box)
    if ok and not isSecret(s) and type(s) == "string" then return s end
    return nil
end

function NS.sendBoxPending()
    return boxPending
end

function NS.sendDropBox(why, noticeText)
    local p = boxPending
    if not p then return false end
    boxPending = nil
    if boxTicker then
        boxTicker:Cancel()
        boxTicker = nil
    end
    local s = readBoxText()
    if s and string.find(s, p.body, 1, true) then
        local box = activeEditBox()
        if box and type(box.SetText) == "function" then pcall(box.SetText, box, "") end
    end
    NS.log("ask", "box dropped", NS.layerCurrent(), p.want, why)
    if boxDropCb then boxDropCb(why, noticeText) end
    return true
end

function NS.sendSetBoxDropCallback(fn)
    boxDropCb = fn
end

local function tickBox()
    local p = boxPending
    if not p then
        if boxTicker then
            boxTicker:Cancel()
            boxTicker = nil
        end
        return
    end
    local now = GetTime()
    local s = readBoxText()
    if s == nil then
        if now - p.at > BOX_TTL then NS.sendDropBox("box unreadable", L["Request not sent. Click Swap Layer and press Enter."]) end
        return
    end
    if string.find(s, p.body, 1, true) then
        p.seen, p.goneAt = true, nil
        return
    end
    if not p.seen then
        if now - p.at >= 2 then NS.sendDropBox("never in box", L["Open the chat box, then click Swap Layer again."]) end
        return
    end
    p.goneAt = p.goneAt or now
    if now - p.goneAt >= ECHO_WAIT then NS.sendDropBox("no echo", L["Request not sent. Click Swap Layer and press Enter."]) end
end

function NS.sendOpenBox(line, kind, channel, where, fromId, wantId, posText, seenText)
    local prefix = kind == "GUILD" and (SLASH_GUILD1 or "/g") or ("/" .. tostring(channel))
    local fullText = prefix .. " " .. line
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    -- Without a chat box to open, the player types the line; its tag still
    -- starts the ask when it comes back.
    if type(open) ~= "function" then return false, string.format(L["Type in chat: %s"], fullText) end
    boxSeq = boxSeq + 1
    local id = boxSeq
    boxPending = {
        id = id,
        body = line,
        text = fullText,
        where = where,
        kind = kind,
        channel = channel,
        from = fromId,
        want = wantId,
        posText = posText,
        seenText = seenText,
        at = GetTime(),
    }
    NS.log("ask", "in chat box", fromId, wantId, where)
    NS.after(0, function()
        if not (boxPending and boxPending.id == id) then return end
        pcall(open, fullText, DEFAULT_CHAT_FRAME)
    end)
    if not boxTicker and NS.newTicker then boxTicker = NS.newTicker(1, tickBox) end
    return true
end

function NS.sendPreSend(box)
    local p = boxPending
    if not (p and box and type(box.GetText) == "function") then return end
    local ok, s = pcall(box.GetText, box)
    if ok and not isSecret(s) and type(s) == "string" and string.find(s, p.body, 1, true) then
        p.seen = true
        if p.kind == "GUILD" and not p.notesAt then
            p.notesAt = GetTime()
            -- A failed note must not stop the chat box from sending the ask.
            xpcall(function()
                NS.sendAskNotes(NS.sendGuild, p.posText, p.want, p.from, p.seenText)
            end, NS.reportError)
        end
    end
end

function NS.sendClearBox()
    boxPending = nil
    if boxTicker then
        boxTicker:Cancel()
        boxTicker = nil
    end
end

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

-- One ask per route and zone within REPEAT_WAIT, unless it drew an invite.
local lastAsks = {} -- [route] = { zone, at, invited }

function NS.sendRepeatLeft(route)
    local l = lastAsks[route]
    if not l or l.invited then return nil end
    if l.zone ~= tostring(NS.playerZoneId() or "?") then return nil end
    local left = REPEAT_WAIT - (GetTime() - l.at)
    return left > 0 and left or nil
end

function NS.sendRecordAsk(route)
    lastAsks[route] = { zone = tostring(NS.playerZoneId() or "?"), at = GetTime() }
end

-- An ask that never went out must not hold the route.
function NS.sendForgetAsk(route)
    lastAsks[route] = nil
end

function NS.sendRecordInvite(route)
    if route and lastAsks[route] then lastAsks[route].invited = true end
end
