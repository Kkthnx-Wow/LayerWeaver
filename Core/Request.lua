-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Asker side. Sends the ask on its route, runs the /who search behind hidden
-- whispers, tallies replies, declines same-shard invites on Forever and
-- confirms the swap after joining.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local log = NS.log
local normalizeName = NS.normalizeName

local CFG = {
    LEAVE_UNMOVED = 4, -- the shortest wait before leaving a host who never moved us
    SAME_CHECK_DELAY = 7, -- warn if still unmoved in host group
    NOTE_WAIT = 0.5,
    ECHO_WAIT = 5, -- a chat ask that never comes back from the server was not sent
    JOIN_CHECK = 2, -- seconds before a channel join is checked
    SEEN_MAX = 6, -- max avoid IDs embedded in route tag
    TTL_DIRECT = 120,
    TTL_CHANNEL = 120,
    WHO_TIMEOUT = 5, -- seconds to wait for WHO_LIST_UPDATE
    WHO_BURST = 8, -- whispers per burst
    WHO_BURST_WAIT = 1, -- seconds between bursts
    WHO_ASKED_TTL = 90, -- skip re-whispering same player within this window
    WHO_MAX_CANDS = 49,
    QUIET_LEFT = 3,
    QUIET_NAME = 150,
    MOVER_FOR = 600, -- avoid a host who moved us
    AVOID_SAME_FOR = 300, -- avoid a same-shard host while on this layer
    SAME_DECLINE_MAX = 5,
    SAME_STREAK_WARN = 3,
    HEARD_COOLDOWN = 10,
    JOIN_WAIT = 15, -- seconds an accepted invite may wait for the group
    INVITE_WINDOW = 60, -- the invite popup's own timeout (StaticPopupTimeoutSec)
    LEFT_GRACE = 60, -- a joined ask settles within this long after the group ends
    SWAP_NOTICE_LONG = 45, -- the panel's post-swap result
    SWAP_NOTICE_SHORT = 8, -- the mini bar's compact 'Swapped!'
}

local WHO_CLASSES = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 }

-- In a full zone, every WHO_SLICES_PER_WHOLE-th ask re-checks the whole
-- /who list instead of a class slice, so later arrivals are not lost.
local WHO_SLICES_PER_WHOLE = 3

local swap = nil
local swapGroup = false
local leftAt = nil
local holdAuto = nil -- { host, leaveAt } active countdown after move

local notice, noticeUntil = nil, 0
local shortNotice = nil -- { text, of, untilAt }

NS.whoFrom = {} -- [normName] = raw burst target, swept with whoAsked
local whoQueue = NS.Queue.new()
local whoAsked = {} -- [normName] = GetTime()
local whoInFlight = nil -- { id, zoneName, slice }
local whoZoneFull = false -- the zone list hit the /who cap
local whoSlice = 0 -- class slices issued in this zone since it filled
local whoSinceWhole = 0 -- asks since the last whole-zone re-check
local whoZoneKey = nil -- zone the slice cursor belongs to
local whoTimerId = 0
local burstId = 0

local avoidedHosts = {} -- [normName] = { layer, untilAt, isMover }
local shardTrusted = true
local sameStreak = nil -- { zone, layer, hosts={}, n=0, at=0 }

local heardAt = {} -- [normName] = GetTime()

-- What the running /who search asks for, read by every burst.
local whoWantId, whoFromId, whoMore = nil, nil, nil

function NS.requestSetNotice(text, seconds, short, shortSeconds)
    local now = GetTime()
    if type(seconds) ~= "number" or seconds <= 0 then seconds = 30 end
    if type(shortSeconds) ~= "number" or shortSeconds <= 0 then shortSeconds = nil end
    notice, noticeUntil = text, now + seconds
    shortNotice = (text and short) and { text = short, of = text, untilAt = now + (shortSeconds or seconds) } or nil
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestNotice()
    if notice and GetTime() > noticeUntil then
        notice, shortNotice = nil, nil
    end
    return notice
end

function NS.requestShortNotice()
    local n = NS.requestNotice()
    if not n or not shortNotice or shortNotice.of ~= n then return nil end
    if GetTime() > shortNotice.untilAt then
        shortNotice = nil
        return nil
    end
    return shortNotice.text
end

-- The panel keeps the full result while the mini bar shows it briefly.
function NS.requestShowSwapResult(text)
    NS.requestSetNotice(text, CFG.SWAP_NOTICE_LONG, L["Swapped!"], CFG.SWAP_NOTICE_SHORT)
end

function NS.requestSwapState()
    return swap
end
function NS.requestInGroup()
    return swapGroup
end

function NS.requestIsActive()
    if NS.sendBoxPending and NS.sendBoxPending() then return true end
    if not swap then return false end
    local now = GetTime()
    if swap.joinedAt then
        -- Once the host group is gone a layer read settles the ask. Without
        -- one, a joined ask must not hold Stop and the invite filter forever.
        if not swap.leftAt or now - swap.leftAt <= CFG.LEFT_GRACE then return true end
    elseif NS.requestJoining() then
        return true
    elseif swap.invitedAt and now - swap.invitedAt <= CFG.INVITE_WINDOW then
        -- The invite popup outlives the ask TTL, and a late accept still counts.
        return true
    else
        local ttl = swap.where == "direct" and CFG.TTL_DIRECT or CFG.TTL_CHANNEL
        if now - swap.at <= ttl then return true end
    end
    swap = nil
    return false
end

-- Accept only the invite our own ask earned. On by default.
function NS.requestAutoAccept()
    local db = LayerWeaverDB
    return not (type(db) == "table" and db.autoAccept == false)
end

function NS.requestSetAutoAccept(on)
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    LayerWeaverDB.autoAccept = on and true or false
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestJoining()
    -- Past JOIN_WAIT the accept no longer counts, so a host who disbanded
    -- cannot block stop forever.
    return swap ~= nil and swap.accepted == true and swap.joinedAt == nil and swap.acceptedAt ~= nil and GetTime() - swap.acceptedAt <= CFG.JOIN_WAIT
end

-- What the Swap control does now, shared by the panel, mini bar and menu.
-- "leave" in the host group, "joining" while an accepted invite is pending,
-- "stop" while an ask runs, else "swap".
function NS.requestRole()
    if swapGroup then return "leave" end
    if NS.requestJoining() then return "joining" end
    if NS.requestIsActive() then return "stop" end
    return "swap"
end

-- The full label for a role, for menus and tooltips with room for it.
function NS.requestRoleText(role)
    if role == "leave" then return L["Leave Host Group"] end
    if role == "joining" then return L["Joining the host group..."] end
    if role == "stop" then return L["Stop Asking"] end
    return L["Swap Layer"]
end

function NS.requestWhoSearching()
    return whoInFlight ~= nil
end

function NS.requestIsAskingOrSwapGroup()
    return NS.requestIsActive() or swapGroup
end

function NS.requestInSwapWindow(now)
    now = now or GetTime()
    return swapGroup == true or (leftAt ~= nil and now - leftAt <= CFG.QUIET_LEFT)
end

function NS.requestWasAsked(name, now)
    if isSecret(name) or type(name) ~= "string" then return false end
    now = now or GetTime()
    local norm = normalizeName(name)
    local t = whoAsked[norm]
    if t and now - t <= CFG.QUIET_NAME then return true end
    if swap and swap.replies and swap.replies[norm] then return true end
    return false
end

-- whoAsked serves a 90 s whisper window and a 150 s quiet window, so the
-- sweep uses the longer one.
function NS.requestTick()
    local now = GetTime()
    local askKeep = CFG.QUIET_NAME
    if CFG.WHO_ASKED_TTL > askKeep then askKeep = CFG.WHO_ASKED_TTL end
    for name, at in pairs(whoAsked) do
        if now - at > askKeep then
            whoAsked[name] = nil
            NS.whoFrom[name] = nil
        end
    end
    for name, at in pairs(heardAt) do
        if now - at > CFG.HEARD_COOLDOWN then heardAt[name] = nil end
    end
    for name, host in pairs(avoidedHosts) do
        if now > host.untilAt then avoidedHosts[name] = nil end
    end
end

function NS.requestLeaveCountdown()
    if not (swapGroup and holdAuto and holdAuto.leaveAt) then return nil end
    local left = holdAuto.leaveAt - GetTime()
    return left > 0 and math.ceil(left) or nil
end

-- Host does not invite while our own ask waits.
local function ownAskWaiting()
    if NS.sendBoxPending and NS.sendBoxPending() then return true end
    return swap ~= nil and swap.joinedAt == nil and NS.requestIsActive()
end
NS.hostSetOwnAskWaiting(ownAskWaiting)
-- True only while an ask can still take an invite, so an addon that turns
-- strangers' invites away can let ours through and nothing more.
NS.requestAwaitingInvite = ownAskWaiting

local function avoidHost(name, layer, secs, isMover)
    if isSecret(name) or type(name) ~= "string" or not layer then return end
    local key = normalizeName(name)
    local now = GetTime()
    local untilAt = now + (secs or 60)
    local prev = avoidedHosts[key]
    if prev and prev.untilAt > untilAt then untilAt = prev.untilAt end
    avoidedHosts[key] = {
        layer = layer,
        untilAt = untilAt,
        isMover = isMover or (prev and prev.isMover and prev.untilAt > now) or false,
    }
end

local function isHostAvoided(name)
    if isSecret(name) or type(name) ~= "string" then return false end
    local key = normalizeName(name)
    local e = avoidedHosts[key]
    if not e then return false end
    local now = GetTime()
    if now > e.untilAt then
        avoidedHosts[key] = nil
        return false
    end
    if e.isMover and NS.layerIsPrivate() then return true end
    local cur = NS.layerCurrent()
    return cur ~= nil and NS.layerSame(e.layer, cur)
end

function NS.requestHeardSummary()
    if not (swap and swap.replies) then return nil end
    local total, inviting, onOurs, busy, off = 0, 0, 0, 0, 0
    local here = tostring(NS.playerZoneId() or "")
    local cur = NS.layerCurrent()
    for _, r in pairs(swap.replies) do
        total = total + 1
        local sameZone = here ~= "" and r.zone == here
        local mine = r.same or (sameZone and r.layer and cur and NS.layerSame(r.layer, cur))
        if mine then
            onOurs = onOurs + 1
        elseif r.mark == "h" then
            inviting = inviting + 1
        elseif r.mark == "o" then
            off = off + 1
        else
            busy = busy + 1
        end
    end
    if total == 0 then return nil end
    local invitingText = inviting > 0 and ("|cff61d680" .. string.format(L["%d inviting"], inviting) .. "|r") or L["none inviting"]
    local head = string.format(L["%d heard you: %s"], total, invitingText)
    if onOurs > 0 then head = head .. ", " .. string.format(L["%d on yours"], onOurs) end
    local tailParts = {}
    if busy > 0 then tailParts[#tailParts + 1] = string.format(L["%d busy"], busy) end
    if off > 0 then tailParts[#tailParts + 1] = string.format(L["%d host off"], off) end
    if #tailParts > 0 then return head .. " (" .. table.concat(tailParts, ", ") .. ")" end
    return head
end

-- With the social system off, Forever's who list opens on every
-- WHO_LIST_UPDATE, so its event is suspended for one query.
local WHO_LISTS = { "LFGWhoListFrame", "FriendsFrame" }
local whoMuted

local function whoHush()
    whoMuted = whoMuted or {}
    for _, name in ipairs(WHO_LISTS) do
        local f = _G[name]
        if type(f) == "table" and not whoMuted[name] and type(f.IsEventRegistered) == "function" and type(f.UnregisterEvent) == "function" then
            local okR, reg = pcall(f.IsEventRegistered, f, "WHO_LIST_UPDATE")
            local okV, shown = pcall(f.IsVisible, f)
            if okR and reg == true and okV and shown ~= true and pcall(f.UnregisterEvent, f, "WHO_LIST_UPDATE") then whoMuted[name] = f end
        end
    end
end

local function whoRelease()
    for name, f in pairs(whoMuted or {}) do
        pcall(f.RegisterEvent, f, "WHO_LIST_UPDATE")
        whoMuted[name] = nil
    end
    local fl = C_FriendList
    if type(fl) ~= "table" or type(fl.SetWhoToUi) ~= "function" then return end
    for _, name in ipairs(WHO_LISTS) do
        local f = _G[name]
        if type(f) == "table" and type(f.IsVisible) == "function" then
            local ok, shown = pcall(f.IsVisible, f)
            if ok and shown == true then return end -- the player has that list open
        end
    end
    pcall(fl.SetWhoToUi, false)
end

local function stopWhoSearch()
    whoInFlight = nil
    whoQueue = NS.Queue.new()
    burstId = burstId + 1
    whoRelease()
end

-- A chat ask the server never echoed reached no one, so it ends at once
-- instead of waiting out the ask.
local function expectEcho(s)
    NS.after(CFG.ECHO_WAIT, function()
        if swap ~= s or s.echoed or s.joinedAt then return end
        log("ask", "no echo", s.where)
        swap = nil
        NS.sendForgetAsk(s.where)
        if NS.anarchyAskStopped then NS.anarchyAskStopped() end
        NS.requestSetNotice(L["Your request did not show in chat, so no one saw it. Click Swap Layer to try again."], 20, L["Send failed"])
    end)
end

local function startSwap(where, from, want)
    swap = {
        at = GetTime(),
        from = from,
        want = want,
        where = where,
        zone = tostring(NS.playerZoneId() or "?"),
        replies = {},
    }
    swapGroup = false
    holdAuto = nil
    NS.sendRecordAsk(where)
    log("ask", "sent", from, want, where)
    NS.lifetimeAdd("asks")
    -- LayerAnarchy hosts are asked over their own networks while the ask runs.
    if NS.anarchyAskStarted then NS.anarchyAskStarted(swap) end
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestStop(why)
    if NS.requestJoining() then
        -- Stopping now would lose the auto-leave and the verdict for this group.
        NS.requestSetNotice(string.format(L["Joining %s. Wait for the group."], tostring(swap.inviter)), 12, L["Joining..."])
        return true
    end
    stopWhoSearch()
    if NS.sendDropBox and NS.sendDropBox(why or "stopped", L["Stopped. The request was not sent."]) then
        swap = nil
        if NS.anarchyAskStopped then NS.anarchyAskStopped() end
        if NS.onRefresh then NS.onRefresh() end
        return true
    end
    if not swap then return false end
    log("ask", "stopped", swap.from, swap.want, why or "user")
    swap = nil
    if NS.anarchyAskStopped then NS.anarchyAskStopped() end
    NS.requestSetNotice(L["Stopped asking. Any pending invite can still arrive."], 12, L["Stopped"])
    if NS.onRefresh then NS.onRefresh() end
    return true
end

function NS.requestLeave()
    if swapGroup and IsInGroup() then
        log("leave", NS.layerCurrent(), "user")
        NS.leaveParty()
        return true
    end
    return false
end

-- The keybind and mini bar click. Leaves a swap group, stops a waiting ask,
-- or starts one.
function NS.requestAction()
    if swapGroup then return NS.requestLeave() end
    if NS.requestIsActive() then return NS.requestStop("toggle") end
    return NS.requestSwap(nil)
end

-- Leaves the host group the chosen delay after joining. An unmoved guest waits
-- at least LEAVE_UNMOVED, so a short delay cannot leave before the move lands.
local function scheduleAutoLeave(joinedAt, hostName, unmoved)
    if LayerWeaverDB and LayerWeaverDB.autoLeave == false then return end
    local elapsed = GetTime() - (joinedAt or GetTime())
    local delay = NS.autoLeaveDelay()
    if unmoved and delay < CFG.LEAVE_UNMOVED then delay = CFG.LEAVE_UNMOVED end
    local wait = math.max(0.5, delay - elapsed)
    local at = GetTime() + wait
    local h = { host = hostName, leaveAt = at }
    holdAuto = h
    NS.after(wait, function()
        if holdAuto == h and swapGroup and IsInGroup() then
            log("autoLeave", h.host, "leaving host group")
            NS.leaveParty()
        end
    end)
end

if NS.sendSetBoxDropCallback then
    NS.sendSetBoxDropCallback(function(_, noticeText)
        swap = nil
        if noticeText then NS.requestSetNotice(noticeText, 15, L["Dropped"]) end
        if NS.onRefresh then NS.onRefresh() end
    end)
end

-- The position note sent ahead of a channel or guild ask, or nil.
local function positionNote()
    local p = NS.playerPos("world") or NS.playerPos("map")
    return p and string.format("lw:%s %s %d %d", p.kind, p.ref, p.x, p.y) or nil
end

-- Layers other than cur seen in this zone, at most SEEN_MAX.
local function seenLayers(cur)
    local more = {}
    local zoneName = NS.playerZoneName()
    for _, l in ipairs(NS.layerList()) do
        if l.zone == zoneName and not NS.layerSame(l.id, cur) and #more < CFG.SEEN_MAX then more[#more + 1] = l.id end
    end
    return more
end

-- Other layers already seen in this zone, for hosts reading an ask without our tag.
local function seenNote(more)
    if type(more) ~= "table" or #more == 0 then return nil end
    return "lw:seen " .. table.concat(more, " ")
end

-- Shared by every ask route: a state in which no swap can happen.
local function swapBlocked()
    if NS.isDeadOrGhost() then
        NS.requestSetNotice(L["You cannot swap while dead or a ghost."], 15, L["Dead"])
        return true
    end
    if NS.inCombat() then
        NS.requestSetNotice(L["Finish combat before swapping layers."], 12, L["Combat"])
        return true
    end
    if NS.inFlight() then
        NS.requestSetNotice(L["Cannot read or swap layer while on a flight path."], 15, L["In flight"])
        return true
    end
    if NS.inInstance() then
        NS.requestSetNotice(L["Instances have no layers."], 15, L["Instance"])
        return true
    end
    return false
end

local function capBlocked()
    if not NS.capAtLimit() then return false end
    local _, resetIn = NS.capStatus()
    local msg = L["Layer cap reached for this zone."]
    if resetIn then msg = msg .. " " .. string.format(L["Resets in %d min."], math.ceil(resetIn / 60)) end
    NS.requestSetNotice(msg, 30, L["Cap reached"])
    return true
end

function NS.requestSwap(wantId)
    if swapBlocked() then return "held" end
    if IsInGroup() then
        if swapGroup then
            NS.leaveParty()
            NS.requestSetNotice(L["Leaving host group..."], 5, L["Leaving..."])
            return "leaving"
        end
        NS.requestSetNotice(L["Leave your current group before swapping layers."], 15, L["In group"])
        return "held"
    end

    if capBlocked() then return "held" end

    local route = NS.sendRoute()
    if route == "join_layer" then
        if not NS.joinLayerChannel() then
            NS.requestSetNotice(L["Could not join the layer channel. Type /join layer, then click Swap Layer again."], 20, L["No channel"])
            return "held"
        end
        -- The join lands later, or not at all when the game refuses it.
        NS.requestSetNotice(L["Joining the layer channel..."], 5, L["Joining..."])
        NS.after(CFG.JOIN_CHECK, function()
            if NS.layerChannelId() then
                NS.requestSetNotice(L["Joined the layer channel. Click Swap Layer again."], 15, L["Click again"])
            else
                log("comms", "join", "failed")
                NS.requestSetNotice(L["Could not join the layer channel. Type /join layer, then click Swap Layer again."], 20, L["No channel"])
            end
        end)
        return "joined"
    end
    if not route then
        NS.requestSetNotice(L["No channel available (join General or type /join layer)."], 20, L["No channel"])
        return "held"
    end

    local cur = NS.layerCurrent()
    if route == "direct" and not cur then
        NS.layerScanVisible("before ask")
        cur = NS.layerCurrent()
    end

    local left = NS.sendRepeatLeft(route)
    if left then
        NS.requestSetNotice(string.format(L["Please wait %ds before asking again."], math.ceil(left)), 15, string.format(L["Wait %ds"], math.ceil(left)))
        return "held"
    end

    local more = seenLayers(cur)

    local posText = positionNote()
    local text = NS.buildAskText(wantId, cur, more, NS.playerPos("map"), route)

    if route == "direct" then
        -- Started first, so a failed /who notice is not overwritten by "Searching...".
        startSwap("direct", cur, wantId)
        NS.requestStartWhoSearch(wantId, cur, more)
        if not NS.requestWhoSearching() then
            -- No search started, so nothing can answer this ask. It is dropped
            -- and the failure notice stays up.
            swap = nil
            NS.sendForgetAsk("direct")
            if NS.anarchyAskStopped then NS.anarchyAskStopped() end
            if NS.onRefresh then NS.onRefresh() end
            return "held"
        end
        NS.requestSetNotice(L["Searching zone players..."], 30, L["Searching..."])
        return "search"
    end

    if NS.FOREVER and NS.sendRestricted() then
        -- A restricted realm without /who sends through the chat box.
        local chId = (route == "general") and NS.generalChannelId() or NS.layerChannelId()
        if chId then
            local opened, typeText = NS.sendOpenBox(text, "CHANNEL", chId, route, cur, wantId, posText, seenNote(more))
            if opened then
                NS.requestSetNotice(L["The request is in your chat box. Press Enter to send it."], 60, L["Press Enter"])
            else
                NS.requestSetNotice(typeText, 60)
            end
            return "box"
        end
        NS.requestSetNotice(L["Join General first to send a request."], 20, L["Join General"])
        return "held"
    end

    if NS.FOREVER then NS.sendAskNotes((route == "layer") and NS.sendChannel or NS.sendGeneral, posText, wantId, cur, seenNote(more)) end

    local ok, err = NS.sendAskChat(text, route)
    if not ok then
        NS.requestSetNotice(string.format(L["Could not send the request (%s)."], tostring(err)), 15, L["Send failed"])
        return "held"
    end

    startSwap(route, cur, wantId)
    expectEcho(swap)
    NS.requestSetNotice(string.format(L["Asked in %s..."], NS.sendRouteName(route)), 30, L["Waiting..."])
    return "sent"
end

function NS.requestSwapGuild(wantId)
    if not IsInGuild() then
        NS.requestSetNotice(L["You are not in a guild."], 15, L["No guild"])
        return "held"
    end
    if swapBlocked() then return "held" end
    if IsInGroup() then
        NS.requestSetNotice(L["Leave your current group first."], 15, L["In group"])
        return "held"
    end
    if capBlocked() then return "held" end
    local left = NS.sendRepeatLeft("guild")
    if left then
        NS.requestSetNotice(string.format(L["Please wait %ds before asking your guild again."], math.ceil(left)), 15, string.format(L["Wait %ds"], math.ceil(left)))
        return "held"
    end
    local cur = NS.layerCurrent()
    local posText = positionNote()
    local more = seenLayers(cur)
    local text = NS.buildAskText(wantId, cur, more, NS.playerPos("map"), "guild")

    if NS.FOREVER and NS.sendRestricted() then
        -- A guild ask replaces a running zone search, so its whispers stop too.
        stopWhoSearch()
        local opened, typeText = NS.sendOpenBox(text, "GUILD", nil, "guild", cur, wantId, posText, seenNote(more))
        if opened then
            NS.requestSetNotice(L["The guild request is in your chat box. Press Enter to send it."], 60, L["Press Enter"])
        else
            NS.requestSetNotice(typeText, 60)
        end
        return "box"
    end

    if NS.FOREVER then NS.sendAskNotes(NS.sendGuild, posText, wantId, cur, seenNote(more)) end

    local ok, err = NS.sendAskChat(text, "guild")
    if not ok then
        NS.requestSetNotice(string.format(L["Guild chat failed (%s)."], tostring(err)), 15, L["Failed"])
        return "held"
    end
    stopWhoSearch()
    startSwap("guild", cur, wantId)
    expectEcho(swap)
    NS.requestSetNotice(L["Asked your guild..."], 30, L["Guild ask..."])
    return "sent"
end

-- Our own chat line came back from the server.
function NS.requestOnEcho(where, msg)
    -- Classic asks carry no tag, so any line of ours on the ask's route is its echo.
    if swap and not swap.echoed and swap.where == where then swap.echoed = true end
    local pend = NS.sendBoxPending and NS.sendBoxPending()
    local tag = NS.parseRouteTag(msg)
    -- A plain line of the player's own on the same route is chat, not the ask.
    local boxEcho = pend and pend.where == where and type(msg) == "string" and string.find(string.lower(msg), "inv layer", 1, true)
    if not (tag or boxEcho) then return end
    if NS.sendClearBox then NS.sendClearBox() end
    if not swap or swap.joinedAt then
        local from = pend and pend.from or NS.layerCurrent()
        local want = pend and pend.want or (tag and tag.want) or nil
        startSwap(where, from, want)
    end
    NS.requestSetNotice(L["Request sent. Waiting for an invite..."], 30, L["Waiting..."])
end

function NS.requestStartWhoSearch(wantId, fromId, more)
    stopWhoSearch()
    -- Once a zone's list hits the /who cap, later asks there take one class
    -- each, so players past the cap are reachable.
    local zone = tostring(NS.playerZoneId() or "?")
    if zone ~= whoZoneKey then
        whoZoneKey, whoZoneFull, whoSlice, whoSinceWhole = zone, false, 0, 0
    end
    whoWantId, whoFromId, whoMore = wantId, fromId, more
    NS.requestWhoRound()
end

function NS.requestWhoRound()
    local zoneName = NS.playerZoneName()
    if not zoneName then
        NS.requestSetNotice(L["Zone not read yet. Move a little and try again."], 15, L["No zone"])
        return
    end

    local fl = C_FriendList
    if not (type(fl) == "table" and type(fl.SendWho) == "function") then
        NS.requestSetNotice(L["Player search is not available on this client."], 15, L["No /who"])
        return
    end
    if type(fl.SetWhoToUi) == "function" then pcall(fl.SetWhoToUi, true) end

    local filter = 'z-"' .. zoneName .. '"'
    local sliceClass
    if whoZoneFull then
        whoSinceWhole = whoSinceWhole + 1
        if whoSinceWhole > WHO_SLICES_PER_WHOLE then
            whoSinceWhole = 0 -- this ask is the whole-zone re-check
        else
            whoSlice = whoSlice + 1
            local clsIdx = ((whoSlice - 1) % #WHO_CLASSES) + 1
            local clsId = WHO_CLASSES[clsIdx]
            local className = type(GetClassInfo) == "function" and select(1, GetClassInfo(clsId)) or nil
            if type(className) == "string" and className ~= "" then
                filter = filter .. ' c-"' .. className .. '"'
                sliceClass = clsIdx
            end
        end
    end

    whoTimerId = whoTimerId + 1
    local q = { id = whoTimerId, zoneName = zoneName, slice = sliceClass }
    whoInFlight = q

    local origin = (Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social) or 1
    whoHush()
    local ok, err = pcall(fl.SendWho, filter, origin)
    if not ok then
        whoInFlight = nil
        whoRelease()
        log("who", "SendWho failed", tostring(err))
        NS.requestSetNotice(L["Player search failed. Try again in a moment."], 15, L["Search failed"])
        return
    end
    log("who", "query", filter)

    NS.after(CFG.WHO_TIMEOUT, function()
        if whoInFlight == q then
            whoInFlight = nil
            whoRelease()
            log("who", "timeout", filter)
            if swap and not swap.joinedAt and not swap.inviter then NS.requestSetNotice(L["No /who response. Click Swap Layer again."], 15, L["No /who"]) end
        end
    end)
end

-- entries holds { fullName, area, fullGuildName } records.
function NS.requestOnWhoResults(entries)
    local q = whoInFlight
    if not q then return end
    whoInFlight = nil
    whoRelease()
    -- Recorded before the swap guard, so it sticks after the ask stops.
    if #entries >= CFG.WHO_MAX_CANDS then whoZoneFull = true end
    if not swap or swap.joinedAt then return end

    local me = NS.fullName("player")
    -- safeStr returns nil on an error, so a failed call never reads as a guild name.
    local ownGuild = IsInGuild() and NS.safeStr(GetGuildInfo, "player") or nil
    local guildLast = not (LayerWeaverDB and LayerWeaverDB.guildLast == false)

    local now = GetTime()
    local zoneCands, otherCands, guildCands = {}, {}, {}
    local seen, skippedRecent, skippedAvoid = {}, 0, 0

    for _, row in ipairs(entries) do
        local raw = row.fullName
        if type(raw) == "string" and raw ~= "" and not isSecret(raw) then
            local norm = normalizeName(raw)
            if norm ~= me and not seen[norm] then
                seen[norm] = true
                if isHostAvoided(raw) then
                    skippedAvoid = skippedAvoid + 1
                elseif whoAsked[norm] and (now - whoAsked[norm] < CFG.WHO_ASKED_TTL) then
                    skippedRecent = skippedRecent + 1
                else
                    local isGuildMate = false
                    if ownGuild and type(row.fullGuildName) == "string" and row.fullGuildName ~= "" then
                        isGuildMate = (row.fullGuildName == ownGuild or string.sub(row.fullGuildName, 1, #ownGuild + 1) == ownGuild .. "-")
                    end
                    if isGuildMate and guildLast then
                        guildCands[#guildCands + 1] = raw
                    elseif q.zoneName and row.area == q.zoneName then
                        zoneCands[#zoneCands + 1] = raw
                    else
                        otherCands[#otherCands + 1] = raw
                    end
                end
            end
        end
    end

    -- The setting moves guildmates to the end. Off, /who order stands.
    whoQueue = NS.Queue.new()
    for _, r in ipairs(zoneCands) do
        whoQueue:push(r)
    end
    for _, r in ipairs(otherCands) do
        whoQueue:push(r)
    end
    if guildLast then
        for _, r in ipairs(guildCands) do
            whoQueue:push(r)
        end
    end

    local queuedCount = whoQueue:size()
    log(
        "who",
        queuedCount .. " queued",
        string.format("zone=%d other=%d guild=%d last=%s recent=%d avoid=%d", #zoneCands, #otherCands, #guildCands, guildLast and "on" or "off", skippedRecent, skippedAvoid)
    )

    if queuedCount == 0 then
        local msg = skippedRecent > 0 and L["Everyone found was asked recently. Click again to search the next class."] or L["No new players found in this zone right now."]
        NS.requestSetNotice(msg, 15, L["None new"])
        return
    end

    -- Name the class, or a sliced "Asking N" looks like the search shrank.
    local sliceNote = ""
    if q.slice then sliceNote = " " .. string.format(L["(class %d of %d)"], q.slice, #WHO_CLASSES) end
    NS.requestSetNotice(string.format(L["Asking %d players%s..."], queuedCount, sliceNote), 30, string.format(L["Asking %d..."], queuedCount))
    burstId = burstId + 1
    NS.requestWhoBurst(burstId)
end

function NS.requestWhoBurst(id)
    if id ~= burstId or not swap or swap.joinedAt then return end
    if swap.inviter and not swap.inviterSeenSame then return end

    local sent, now = 0, GetTime()
    local askLine = NS.buildAskText(whoWantId, whoFromId, whoMore, NS.playerPos("map"), "direct")

    while sent < CFG.WHO_BURST and not whoQueue:isEmpty() do
        local raw = whoQueue:pop()
        if raw then
            local norm = normalizeName(raw)
            if not whoAsked[norm] or (now - whoAsked[norm] >= CFG.WHO_ASKED_TTL) then
                -- The tag carries zone, avoid layer and position, so one whisper
                -- per target keeps the burst under the addon message throttle.
                local res, why, wait = NS.sendWhisper(raw, askLine)
                -- A target refused a moment ago is likely offline, so it is
                -- passed over without stalling everyone queued behind it.
                local held = res == nil and why == "hold"
                if res == nil and why == "wait" then
                    -- The gate held this target, so it is neither asked nor
                    -- refused. Retry when the gate opens.
                    whoQueue:push(raw)
                    if NS.after then
                        NS.after(wait + 0.05, function()
                            -- The ask may have ended while the gate was closed.
                            if NS.requestIsActive and not NS.requestIsActive() then return end
                            NS.requestWhoBurst(id)
                        end)
                    end
                    return
                end
                if res == 3 or res == 8 then
                    -- A throttle. Keep the player for the next burst.
                    whoQueue:push(raw)
                    break
                end
                if held then
                    log("who", "held", norm)
                else
                    swap.asked = (swap.asked or 0) + 1
                    if res == 0 then
                        swap.whispered = (swap.whispered or 0) + 1
                        -- Stored beside whoAsked, so the sweep removes both.
                        NS.whoFrom[norm] = raw
                    end
                    -- LayerSwap hosts read their own prefix only, so the same ask
                    -- goes out again as theirs.
                    if NS.lsSendAsk then NS.lsSendAsk(raw, askLine) end
                    -- LayerAnarchy's FLH and VoidNet asks to the same candidate.
                    if NS.anarchyAskName then NS.anarchyAskName(raw) end
                    whoAsked[norm] = now
                    sent = sent + 1
                end
            end
        end
    end

    if not whoQueue:isEmpty() and swap and not swap.joinedAt then
        NS.after(CFG.WHO_BURST_WAIT, function()
            NS.requestWhoBurst(id)
        end)
        return
    end

    -- Every whisper refused means this realm takes no addon whisper, so point
    -- the player at the guild route.
    if swap and not swap.joinedAt and not swap.whisperRefused and (swap.asked or 0) > 0 and (swap.whispered or 0) == 0 then
        swap.whisperRefused = true
        log("who", "no whisper accepted", swap.asked)
        NS.requestSetNotice(L["Whispers refused, so no host could be reached. /lw guild asks your guild on every layer."], 40, L["Whispers refused"])
    end
end

function NS.requestOnHeard(senderNorm, layer, zone, _, _, mark)
    if not swap then return end
    swap.replies = swap.replies or {}
    swap.replies[senderNorm] = { mark = mark or "-", layer = layer, zone = zone }
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestOnSame(senderNorm)
    local cur = NS.layerCurrent()
    if cur then avoidHost(senderNorm, cur, 60, false) end
    if swap then
        swap.replies = swap.replies or {}
        swap.replies[senderNorm] = { mark = "o", same = true, layer = cur }
    end
    log("same", senderNorm)
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestReplyHeard(where, senderRaw, tag, host, at)
    local function send(zone)
        local here = NS.playerZoneId()
        if not zone then return end
        -- A channel reply only means something inside the asker's zone.
        if (where == "layer" or where == "general") and not (here and tostring(here) == tostring(zone)) then return end
        local key = normalizeName(senderRaw)
        if heardAt[key] and GetTime() - heardAt[key] < CFG.HEARD_COOLDOWN then return end

        local kind, channel
        if where == "direct" then
            kind = "WHISPER"
            local heard = NS.heardFrom and NS.heardFrom[key]
            local heardRaw = type(heard) == "table" and heard.raw or nil
            channel = (NS.whoFrom and NS.whoFrom[key]) or heardRaw or senderRaw
        else
            kind, channel = NS.sendRouteTarget(where)
        end

        heardAt[key] = at or GetTime()
        -- Ask the same peer over LayerAnarchy's channels too.
        if NS.anarchyAskName then NS.anarchyAskName(senderRaw) end

        local flag = host
        if flag == nil then flag = NS.hostIsHosting() end
        if flag == true and not NS.hostCanInvite() then flag = false end

        local mark
        if flag == "s" then
            mark = "s"
        elseif flag then
            mark = "h"
        elseif NS.FOREVER then
            mark = NS.hostIsHosting() and "p" or "o"
        else
            mark = "-"
        end

        local cur = NS.layerCurrent()
        local body = string.format("heard %s|%s|%s|%s", key, cur or "-", tostring(here or "-"), mark)
        if tag and tag.ls and NS.lsSendNote then
            NS.lsSendNote(kind, channel, body)
        else
            NS.sendNote(kind, channel, "lw:" .. body)
        end
    end

    if tag and tag.zone then
        send(tag.zone)
        return
    end
    NS.after(CFG.NOTE_WAIT, function()
        local note = NS.hostNotes()[normalizeName(senderRaw)]
        if note and note.zone then send(note.zone) end
    end)
end

function NS.requestOnInvite(inviterRaw, shardArg)
    if isSecret(inviterRaw) or type(inviterRaw) ~= "string" or inviterRaw == "" then return end
    if not (swap and not swap.joinedAt and NS.requestIsActive()) then return end

    local now = GetTime()
    local norm = normalizeName(inviterRaw)
    local cur = NS.layerCurrent()

    local isSameShard = NS.FOREVER and not isSecret(shardArg) and shardArg == false
    if NS.FOREVER and not isSecret(shardArg) and type(shardArg) == "boolean" then
        swap.shards = swap.shards or {}
        swap.shards[norm] = shardArg and "other" or "same"
        if shardArg == true then sameStreak = nil end
    end

    -- Decline a same-shard invite only from someone this ask reached recently,
    -- never a friend or guildmate.
    local askedAt = whoAsked[norm]
    local reached = (askedAt ~= nil and now - askedAt < CFG.WHO_ASKED_TTL) or (swap.replies and swap.replies[norm] ~= nil)
    if isSameShard and reached and not NS.isFriendOrGuild(inviterRaw) and shardTrusted and (swap.sameDeclined or 0) < CFG.SAME_DECLINE_MAX then
        if cur then avoidHost(norm, cur, CFG.AVOID_SAME_FOR, false) end
        swap.sameDeclined = (swap.sameDeclined or 0) + 1
        swap.inviterSeenSame = true
        if NS.anarchyAskDeclined then NS.anarchyAskDeclined(inviterRaw) end
        NS.declineGroup()
        log("sameShardInvite", norm, "declined")

        local map = NS.playerZoneId()
        if not (sameStreak and sameStreak.zone == map and cur and NS.layerSame(sameStreak.layer, cur) and now - sameStreak.at < 900) then
            sameStreak = { zone = map, layer = cur, hosts = {}, n = 0, at = now }
        end
        if not sameStreak.hosts[norm] then
            sameStreak.hosts[norm] = true
            sameStreak.n = sameStreak.n + 1
        end
        if sameStreak.n >= CFG.SAME_STREAK_WARN then
            NS.requestSetNotice(L["Everyone found here seems to share your layer. Try another zone."], 25, L["Same layer"])
        else
            NS.requestSetNotice(L["Declined a same-layer invite. Waiting for another layer..."], 20, L["Same declined"])
        end
        return
    end

    -- A second invite during a pending join is declined, unless the accepted
    -- host never produced a group.
    if swap.accepted then
        if NS.requestJoining() then
            if reached then
                NS.declineGroup()
                NS.requestSetNotice(string.format(L["Joining %s. Extra invite declined."], tostring(swap.inviter)), 20, L["Joining..."])
            end
            return
        end
        swap.accepted, swap.acceptedAt = nil, nil
    end

    -- A same-shard value the client cannot vouch for stays manual.
    swap.inviter = norm
    swap.invitedAt = now
    swap.inviterSeenSame = isSameShard
    NS.sendRecordInvite(swap.where)
    if NS.anarchyAskStopped then NS.anarchyAskStopped() end
    burstId = burstId + 1 -- stop remaining /who whispers once an off-shard invite arrives
    -- Reached only while our own ask runs.
    if reached and not isSameShard and NS.requestAutoAccept() and NS.acceptGroup() then
        swap.accepted = true
        swap.acceptedAt = GetTime()
        NS.requestSetNotice(string.format(L["Accepted %s. Joining..."], norm), 20, L["Accepted"])
        return
    end
    NS.requestSetNotice(string.format(L["Invite from %s. Accept to swap."], norm), 30, L["Invited!"])
end

function NS.requestOnGroupJoin(inviterRaw)
    NS.layerOnJoinedGroup()
    if not swap and NS.sendDropBox then NS.sendDropBox("in group", L["You are in a group, so the request was not sent."]) end
    if not swap or swap.joinedAt then return end

    local now = GetTime()
    local s = swap
    s.joinedAt = now
    s.inviter = s.inviter or normalizeName(inviterRaw or "Host")
    swapGroup = true
    if NS.anarchyAskStopped then NS.anarchyAskStopped() end
    burstId = burstId + 1
    NS.sendRecordInvite(s.where)

    log("joined", s.inviter, string.format("%.1f s after ask", now - s.at))
    NS.requestSetNotice(string.format(L["Joined %s. Waiting for the layer swap..."], s.inviter), 20, L["Joining..."])

    NS.layerScanVisible("joined host")
    NS.after(1, function()
        if swap == s then NS.layerScanVisible("joined +1s") end
    end)
    NS.after(3, function()
        if swap == s then NS.layerScanVisible("joined +3s") end
    end)

    NS.after(CFG.SAME_CHECK_DELAY, function()
        if swap == s and swapGroup and not s.transferred then NS.requestSetNotice(L["No layer change yet. The host may share your layer."], 25, L["Same layer?"]) end
    end)

    -- Leave on Forever even without a move, so a host is never trapped.
    if NS.FOREVER then scheduleAutoLeave(now, s.inviter, true) end
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestOnShardTransfer()
    if swap and swap.joinedAt then
        swap.transferred = true
        scheduleAutoLeave(swap.joinedAt, swap.inviter)
    end
end

function NS.requestOnGroupLeft()
    if not swapGroup then return end
    swapGroup = false
    holdAuto = nil
    leftAt = GetTime()
    -- The scan can settle the ask and clear swap, so keep a reference.
    local s = swap
    if s then
        NS.layerScanVisible("left host group")
        -- Staying on the same layer frees the Swap button.
        if s.joinedAt and NS.layerSame(NS.layerCurrent(), s.from) and swap == s then
            swap = nil
        elseif swap == s then
            s.leftAt = leftAt
        end
    end
    if NS.onRefresh then NS.onRefresh() end
end

function NS.requestOnLayerChanged(newId)
    if not (swap and swap.joinedAt) then return end
    if NS.layerSame(newId, swap.from) then return end
    -- A reading in another zone is a border, not a swap.
    -- A missing zone reading (a loading screen) does not block the swap.
    local here = NS.playerZoneId()
    if here and swap.zone ~= "?" and tostring(here) ~= swap.zone then return end
    -- With no starting layer the first reading proves nothing on Forever until
    -- the server reports a transfer.
    if swap.from == nil and NS.FOREVER and not swap.transferred then return end

    local now = GetTime()
    local duration = now - swap.joinedAt
    local inviter = swap.inviter

    if NS.FOREVER and inviter and swap.shards and swap.shards[inviter] == "same" then
        shardTrusted = false
        log("sameShardWrong", inviter, "moved us despite same-shard flag")
    end

    NS.layerOnSwapWorked(newId, swap.from, swap.joinedAt, inviter, swap.want)
    NS.hostOnAfterSwap()

    if inviter then avoidHost(inviter, newId, CFG.MOVER_FOR, true) end

    local msg
    if swap.want and not NS.layerSame(swap.want, newId) then
        msg = string.format(L["Moved to %s (not %s)."], NS.layerLabel(newId), NS.layerLabel(swap.want))
    elseif NS.FOREVER then
        msg = string.format(L["Swapped to a new layer in %.1fs."], duration)
    else
        msg = string.format(L["On %s. You can leave the group."], NS.layerLabel(newId))
        NS.say(msg)
    end

    if NS.FOREVER and swapGroup then scheduleAutoLeave(swap.joinedAt, inviter) end

    swap = nil
    if NS.anarchyAskStopped then NS.anarchyAskStopped() end
    NS.requestShowSwapResult(msg)
    if NS.onRefresh then NS.onRefresh() end
end
