-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The /who search behind an ask on a restricted Forever realm. Lists the
-- zone's players and asks them by hidden whisper, a few at a time.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local log = NS.log
local normalizeName = NS.normalizeName

local CFG = {
    TIMEOUT = 5, -- seconds to wait for WHO_LIST_UPDATE
    BURST = 8, -- whispers per burst
    BURST_WAIT = 1, -- seconds between bursts
    ASKED_TTL = 90, -- skip re-whispering same player within this window
    MAX_CANDS = 49,
    QUIET_NAME = 150, -- hide system lines about a player asked this recently
}

local WHO_CLASSES = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 }

-- In a full zone, every WHO_SLICES_PER_WHOLE-th ask re-checks the whole
-- /who list instead of a class slice, so later arrivals are not lost.
local WHO_SLICES_PER_WHOLE = 3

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

-- What the running search asks for, read by every burst.
local whoWantId, whoFromId, whoMore = nil, nil, nil

function NS.requestWhoSearching()
    return whoInFlight ~= nil
end

function NS.whoAskedRecently(norm, now)
    local at = whoAsked[norm]
    return at ~= nil and now - at < CFG.ASKED_TTL
end

function NS.whoAskedQuiet(norm, now)
    local at = whoAsked[norm]
    return at ~= nil and now - at <= CFG.QUIET_NAME
end

-- QUIET_NAME is the longer of the two windows, so the sweep uses it.
function NS.whoSweep(now)
    for name, at in pairs(whoAsked) do
        if now - at > CFG.QUIET_NAME then
            whoAsked[name] = nil
            NS.whoFrom[name] = nil
        end
    end
end

-- Whispers still queued are not sent. A search in flight keeps its answer.
function NS.whoStopBurst()
    burstId = burstId + 1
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

function NS.whoStop()
    whoInFlight = nil
    whoQueue = NS.Queue.new()
    burstId = burstId + 1
    whoRelease()
end

function NS.requestStartWhoSearch(wantId, fromId, more)
    NS.whoStop()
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

    NS.after(CFG.TIMEOUT, function()
        if whoInFlight == q then
            whoInFlight = nil
            whoRelease()
            log("who", "timeout", filter)
            local swap = NS.requestSwapState()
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
    if #entries >= CFG.MAX_CANDS then whoZoneFull = true end
    local swap = NS.requestSwapState()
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
                if NS.requestHostAvoided(raw) then
                    skippedAvoid = skippedAvoid + 1
                elseif whoAsked[norm] and (now - whoAsked[norm] < CFG.ASKED_TTL) then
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
    local swap = NS.requestSwapState()
    if id ~= burstId or not swap or swap.joinedAt then return end
    if swap.inviter and not swap.inviterSeenSame then return end

    local sent, now = 0, GetTime()
    local askLine = NS.buildAskText(whoWantId, whoFromId, whoMore, NS.playerPos("map"), "direct")

    while sent < CFG.BURST and not whoQueue:isEmpty() do
        local raw = whoQueue:pop()
        if raw then
            local norm = normalizeName(raw)
            if not whoAsked[norm] or (now - whoAsked[norm] >= CFG.ASKED_TTL) then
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
        NS.after(CFG.BURST_WAIT, function()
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
