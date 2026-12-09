-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The /lw and /layerweaver router. It only calls NS entry points and owns
-- no frame.

local _, NS = ...
local L = NS.L
local strmatch, strformat = string.match, string.format

local CAP_TOTAL = NS.CAP_TOTAL

-- Time, kind, then every payload field that is present.
local function logLine(entry)
    local t = (type(entry.t) == "string" and entry.t ~= "") and entry.t or "?"
    local line = "  " .. t .. "  " .. tostring(entry.kind)
    if entry.a ~= nil then line = line .. "  " .. tostring(entry.a) end
    if entry.b ~= nil then line = line .. "  " .. tostring(entry.b) end
    if entry.c ~= nil then line = line .. "  " .. tostring(entry.c) end
    if entry.d ~= nil then line = line .. "  " .. tostring(entry.d) end
    return line
end

-- The id of a layer seen in zone whose field equals value, or nil.
local function seenLayer(field, value, zone)
    for _, l in ipairs(NS.layerList()) do
        if l[field] == value and l.zone == zone then return l.id end
    end
    return nil
end

local function db()
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    return LayerWeaverDB
end

-- Flips a saved flag. defaultOn reads a missing value as on.
local function toggleFlag(key, defaultOn, label)
    local on
    if defaultOn then
        on = db()[key] == false
    else
        on = db()[key] ~= true
    end
    db()[key] = on
    NS.say(strformat(L["%s: %s"], label, NS.themeOnOff(on)))
    if NS.onRefresh then NS.onRefresh() end
    return on
end

-- The three lists share one command shape: list, add, del.
local LISTS = {
    words = { kind = "ask", name = L["Ask words"] },
    block = { kind = "block", name = L["Blocked words"] },
    blacklist = { kind = "player", name = L["Blacklist"] },
}
local LIST_REFUSED = {
    bad = L["Not added. Words are 2 to 24 letters, blocked words or phrases 2 to 40 letters, digits and spaces, and names have no spaces."],
    dup = L["Already on the list."],
    full = L["The list is full. Remove an entry first."],
}

local function listCommand(list, rest)
    local action, value = strmatch(rest, "^(%a+)%s+(.-)%s*$")
    if action == "add" then
        local added, why = NS.listAdd(list.kind, value)
        if added then
            NS.say(strformat(L["Added %s to %s."], added, list.name))
        else
            NS.say(LIST_REFUSED[why] or LIST_REFUSED.bad)
        end
        return
    end
    if action == "del" or action == "remove" then
        local removed = NS.listDel(list.kind, value)
        if removed then
            NS.say(strformat(L["Removed %s from %s."], removed, list.name))
        else
            NS.say(strformat(L["%s is not on %s."], value, list.name))
        end
        return
    end
    local entries = NS.listGet(list.kind)
    if #entries == 0 then
        NS.say(strformat(L["%s: none."], list.name))
    else
        NS.say(strformat(L["%s: %s"], list.name, table.concat(entries, ", ")))
    end
end

local function statsCommand(arg)
    if arg == "reset" then
        NS.lifetimeReset()
        NS.say(L["Lifetime stats reset."])
        return
    end
    local st = NS.hostStats()
    NS.say(strformat(L["Session: %d requests, %d invites, %d joined, %d skipped."], st.requests, st.invites, st.joined, st.skipped))
    local life = NS.lifetimeStats()
    if not life then return end
    local since = (type(date) == "function" and date("%Y-%m-%d", life.since)) or "?"
    NS.say(strformat(L["Lifetime since %s: %d swaps, %d asks sent."], since, life.swaps, life.asks))
    NS.say(strformat(L["Hosted: %d requests, %d invites, %d joined, %d skipped."], life.requests, life.invites, life.joined, life.skipped))
end

local function swapCommand(cmd)
    local arg = strmatch(cmd, "^swap%s+(%S+)$")
    local zone = NS.playerZoneName()
    if not arg then
        NS.say(L["Use /lw swap <letter> or /lw swap <number>."])
        return
    end
    if strmatch(arg, "^%d+$") then
        if NS.FOREVER then
            NS.say(L["Layer numbers are not available on Forever. Use a layer letter."])
            return
        end
        local target = seenLayer("nwb", tonumber(arg), zone)
        if not target then
            NS.say(strformat(L["No layer %s seen in this zone yet."], arg))
            return
        end
        NS.requestSwap(target)
        return
    end
    if not strmatch(arg, "^%a$") then
        NS.say(L["Use /lw swap <letter> or /lw swap <number>."])
        return
    end
    if NS.layerIsPrivate() then
        NS.say(L["Layer letters are local to you on this Forever build, so this asks for any other layer."])
        NS.requestSwap(nil)
        return
    end
    local letter = string.upper(arg)
    local target = seenLayer("letter", letter, zone)
    if not target then
        NS.say(strformat(L["No Layer %s seen in this zone yet."], letter))
        return
    end
    NS.requestSwap(target)
end

local function delayCommand(arg)
    local want = tonumber(arg)
    if want then
        for _, d in ipairs(NS.LEAVE_DELAYS) do
            if d == want then
                db().autoLeaveDelay = (d ~= 4) and d or nil
                NS.say(strformat(L["Auto-leave after %d s."], d))
                return
            end
        end
        NS.say(strformat(L["Pick one of: %s seconds."], table.concat(NS.LEAVE_DELAYS, ", ")))
        return
    end
    NS.say(strformat(L["Auto-leave after %d s."], NS.autoLeaveDelayNext()))
end

SLASH_LAYERWEAVER1 = "/lw"
SLASH_LAYERWEAVER2 = "/layerweaver"
SlashCmdList["LAYERWEAVER"] = function(cmd)
    cmd = string.lower(string.gsub(cmd or "", "^%s*(.-)%s*$", "%1"))
    local word, rest = strmatch(cmd, "^(%S+)%s*(.-)$")
    if cmd == "" then
        NS.panelToggle()
    elseif cmd == "host" or cmd == "on" or cmd == "off" then
        local target = (cmd == "host") and (not NS.hostIsHosting()) or (cmd == "on")
        NS.hostSetHosting(target)
        NS.say(NS.hostIsHosting() and L["Host ON."] or L["Host OFF."])
    elseif cmd == "kick" then
        NS.hostKick()
    elseif cmd == "swap" then
        NS.requestSwap(nil)
    elseif word == "swap" then
        swapCommand(cmd)
    elseif cmd == "anarchy" then
        db().interopAnarchy = db().interopAnarchy == false
        if NS.anarchySync then NS.anarchySync() end
        if NS.anarchyOn and not NS.anarchyOn() then
            NS.say(L["LayerAnarchy is loaded, so it does the talking for now."])
        else
            NS.say(strformat(L["%s: %s"], L["LayerAnarchy interop"], NS.themeOnOff(db().interopAnarchy)))
        end
    elseif cmd == "stop" then
        if not NS.requestStop("slash") then NS.say(L["No active swap request to stop."]) end
    elseif cmd == "guild" then
        NS.requestSwapGuild(nil)
    elseif cmd == "guildonly" then
        if toggleFlag("hostGuildOnly", false, L["Host guild members only"]) then NS.requestGuildRoster() end
    elseif cmd == "tooltip" then
        toggleFlag("tooltipLayer", true, L["Layer on unit tooltips"])
    elseif cmd == "alert" then
        local on = toggleFlag("alertToast", false, L["Show a message on layer change"])
        db().alertSound = on
        NS.say(strformat(L["%s: %s"], L["Play a sound on layer change"], NS.themeOnOff(on)))
    elseif cmd == "mute" then
        if not NS.noticeCanMute() then
            NS.say(L["This client cannot mute sounds."])
            return
        end
        toggleFlag("muteGroupSounds", false, L["Mute group sounds"])
        NS.noticeSyncSounds()
    elseif word == "delay" then
        delayCommand(rest)
    elseif LISTS[word] then
        listCommand(LISTS[word], rest)
    elseif word == "stats" then
        statsCommand(rest)
    elseif cmd == "mini" or cmd == "bar" then
        if NS.miniBarToggle then NS.miniBarToggle() end
    elseif cmd == "minimap" then
        if NS.minimapToggle then NS.minimapToggle() end
    elseif cmd == "cap" then
        local remaining, resetIn = NS.capStatus()
        local msg = strformat(L["Zone cap: %d / %d remaining (%s)."], remaining, CAP_TOTAL, NS.capZoneName())
        if resetIn then msg = msg .. " " .. strformat(L["Resets in %s."], NS.formatClock(resetIn)) end
        NS.say(msg)
    elseif cmd == "status" then
        local layerStr, layerState = NS.layerStatusText(L["Detecting..."])
        local st = NS.hostStats()
        -- Inside an instance the layer text already names it. Do not repeat it.
        local where = (layerState == "instance") and "" or (" (" .. (NS.playerZoneName() or "?") .. ")")
        local host = NS.hostIsHosting() and (NS.hostPauseReason() or L["ON"]) or L["OFF"]
        NS.say(strformat(L["%s%s | Host: %s | Req:%d Inv:%d Join:%d"], layerStr, where, host, st.requests, st.invites, st.joined))
    elseif cmd == "log" or strmatch(cmd, "^log%s+%d+$") then
        local want = tonumber(strmatch(cmd, "(%d+)$") or "") or 5
        if want < 1 then
            want = 1
        elseif want > 50 then
            want = 50
        end
        local recent, count = NS.logRecent(want)
        if count == 0 then
            NS.say(L["Log is empty."])
        elseif #recent == 0 then
            NS.say(strformat(L["Log has %d entries, none readable."], count))
        else
            NS.say(strformat(L["Newest %d of %d log entries"], #recent, count))
            for _, entry in ipairs(recent) do
                NS.say(logLine(entry))
            end
        end
    elseif cmd == "help" then
        NS.say(L["Commands: /lw | /lw swap [layer] | /lw stop | /lw guild | /lw host | /lw on | /lw off | /lw kick"])
        NS.say(L["Lists: /lw words | /lw block | /lw blacklist, each with add or del and a value"])
        NS.say(L["Options: /lw guildonly | /lw tooltip | /lw alert | /lw mute | /lw delay [seconds]"])
        NS.say(L["More: /lw mini | /lw minimap | /lw cap | /lw anarchy | /lw status | /lw stats [reset] | /lw log [count]"])
    else
        NS.say(L["Unknown command. Type /lw help for options."])
    end
end
