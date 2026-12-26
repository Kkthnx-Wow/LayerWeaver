-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The Options tab of the main window. One check box or step button per saved
-- setting, grouped by when it matters.

local _, NS = ...

local L = NS.L

local WIDTH = 298 -- the scroll child, clear of the scroll bar
local ROW_H, HEADER_H = 24, 24
local LABEL_X = 26 -- where a step row's label lines up with the check labels
local STEP_W = 64

local page
local controls = {} -- everything with a Refresh

local function settingsDB()
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    return LayerWeaverDB
end

local function yardsText()
    return string.format(L["%d yd"], tonumber(settingsDB().skipNearYards) or 150)
end

local function delayText()
    return string.format(L["%d s"], NS.autoLeaveDelay())
end

-- Runs on a click and while the tab is open. A hidden tab does no work.
function NS.optionsRefresh()
    if not (page and page:IsVisible()) then return end
    for i = 1, #controls do
        controls[i]:Refresh()
    end
end

local function changed()
    NS.optionsRefresh()
    if NS.onRefresh then NS.onRefresh() end
end

function NS.buildOptions(parent)
    page = CreateFrame("Frame", nil, parent)
    local scroll, child = NS.newScroll(page)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -22, 4)
    child:SetWidth(WIDTH)

    local y = 0
    local function header(text)
        local fs = NS.newText(child, "GameFontNormal", "LEFT")
        fs:SetPoint("TOPLEFT", 4, -(y + 6))
        NS.setText(fs, text)
        y = y + HEADER_H
    end
    local function check(text, get, set, tip)
        local box = NS.newCheck(child, text, get, function(v)
            set(v)
            changed()
        end, tip)
        box:SetPoint("TOPLEFT", 0, -y)
        box:SetLabelWidth(WIDTH - LABEL_X - 4)
        controls[#controls + 1] = box
        y = y + ROW_H
        return box
    end
    -- A saved flag. defaultOn reads a missing value as on.
    local function flag(key, defaultOn, text, tip, after)
        local box = check(text, function()
            local v = settingsDB()[key]
            if defaultOn then return v ~= false end
            return v == true
        end, function(v)
            settingsDB()[key] = v
            if after then after(v) end
        end, tip)
        box.key = key
    end
    -- A label and a button that steps through the values.
    local function step(key, text, value, advance, tip)
        local btn = NS.newButton(child, value(), STEP_W, tip and function()
            return tip
        end)
        btn:SetPoint("TOPRIGHT", -4, -y)
        btn:SetScript("OnClick", function()
            advance()
            changed()
        end)
        function btn:Refresh()
            NS.setText(self.Text, value())
        end
        btn.key = key
        local fs = NS.newText(child, "GameFontHighlightSmall", "LEFT")
        fs:SetPoint("LEFT", child, "TOPLEFT", LABEL_X, -(y + 11))
        fs:SetPoint("RIGHT", btn, "LEFT", -4, 0)
        NS.setText(fs, text)
        controls[#controls + 1] = btn
        y = y + ROW_H
    end

    header(L["General"])
    check(L["Show mini bar"], function()
        return NS.miniBarShown and NS.miniBarShown() or false
    end, function()
        if NS.miniBarToggle then NS.miniBarToggle() end
    end, L["A small movable bar with your layer and a swap button."])
    check(L["Show minimap button"], function()
        return NS.minimapShown and NS.minimapShown() or false
    end, function()
        if NS.minimapToggle then NS.minimapToggle() end
    end, L["Show the LayerWeaver button on the minimap."])
    flag("tooltipLayer", true, L["Layer on unit tooltips"], L["Add the layer to the tooltip of any creature you point at."])
    flag("quietChat", true, L["Hide swap spam in chat"], L["Hide the invite, join, leave and loot lines that layer swaps cause. Friends and guild are never hidden."])

    header(L["When You Swap"])
    flag("autoLeave", true, L["Auto-leave host group"], L["Leave a LayerWeaver host group once the swap is done. The wait is set below."])
    step("autoLeaveDelay", L["Leave after:"], delayText, function()
        NS.autoLeaveDelayNext()
    end, L["Seconds after joining the host group. A host who has not moved you yet gets at least 4 seconds."])
    flag("guildLast", true, L["Ask own guild last"], L["Prefer asking non-guild players in your zone before guildmates."])
    flag("alertToast", false, L["Show a message on layer change"], L["Flash the new layer in the middle of the screen when it changes inside a zone."])
    flag("alertSound", false, L["Play a sound on layer change"], L["Play a short sound when your layer changes inside a zone."])

    header(L["When You Host"])
    flag("combatPause", true, L["Pause hosting in combat"], L["Do not invite guests during combat or for 2s after it."])
    flag("hostGuildOnly", false, L["Host guild members only"], L["Invite only players in your guild. Everyone else is told no host is free."], function(v)
        if v then NS.requestGuildRoster() end
    end)
    -- A client without the mute call gets no row rather than a dead one.
    if NS.noticeCanMute and NS.noticeCanMute() then
        flag("muteGroupSounds", false, L["Mute group sounds"], L["While you host, silence the invite chime and the voice lines for a full party or a player already in a group."], function()
            NS.noticeSyncSounds()
        end)
    end
    local anarchy = check(L["Host for LayerAnarchy"], function()
        if NS.anarchyOn and not NS.anarchyOn() then return false end
        return settingsDB().interopAnarchy ~= false
    end, function(v)
        settingsDB().interopAnarchy = v
        if NS.anarchySync then NS.anarchySync() end
        -- A loaded LayerAnarchy keeps the row off, so the click says why.
        if v and NS.anarchyOn and not NS.anarchyOn() then NS.say(L["LayerAnarchy is loaded, so it does the talking for now."]) end
    end, L["Host for LayerAnarchy users on its Forever Layer Hop, VoidNet and AutoLayer networks, and join their layer channels so they can find you. Turns off while LayerAnarchy is loaded."])
    anarchy.key = "interopAnarchy"

    -- Only Forever asks carry a position, so the nearby rows are Forever only.
    if NS.FOREVER then
        flag("skipNear", false, L["Skip askers near me"], L["Do not invite players standing near you."])
        step("skipNearYards", L["Nearby radius:"], yardsText, function()
            local cur = tonumber(settingsDB().skipNearYards) or 150
            settingsDB().skipNearYards = (cur < 100 and 100) or (cur < 150 and 150) or (cur < 200 and 200) or 50
        end)
    end

    child:SetHeight(y + 4)
    page.controls = controls
    return page
end
