-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The Options tab of the main window. One check box or step button per saved
-- setting, grouped by when it matters.

local _, NS = ...

local L = NS.L

local WIDTH = 306 -- as wide as the layer cards
local ROW_H, HEADER_H = 24, 38
local LABEL_X = 6 -- where every label starts
local STRIPE = 0.04 -- every other row, like the character window's stats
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
    local st = NS.hostStats()
    NS.setText(page.stats, string.format(L["Req: %d  Askers: %d  Inv: %d  Joined: %d"], st.requests, st.askers, st.invites, st.joined))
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
    page:SetAllPoints()
    NS.setText(NS.newTitle(page), L["Options"])

    -- Session counts and version, along the bottom.
    local version = NS.newText(page, "GameFontHighlightSmall", "RIGHT")
    version:SetPoint("BOTTOMRIGHT", -16, 13)
    NS.setText(version, "v" .. NS.VERSION)
    local stats = NS.newText(page, "GameFontHighlightSmall", "LEFT")
    stats:SetPoint("BOTTOMLEFT", 16, 13)
    stats:SetPoint("RIGHT", version, "LEFT", -6, 0)
    NS.setColor(version, NS.themeColors.dim)
    NS.setColor(stats, NS.themeColors.dim)
    page.stats = stats

    local scroll, child = NS.newScroll(page)
    scroll:SetPoint("TOPLEFT", 16, -74)
    scroll:SetPoint("BOTTOMRIGHT", -16, 30)
    child:SetWidth(WIDTH)

    local y = 0
    local odd = false
    local function stripe()
        odd = not odd
        if not odd then return end
        local tex = child:CreateTexture(nil, "BACKGROUND")
        tex:SetColorTexture(1, 1, 1, STRIPE)
        tex:SetPoint("TOPLEFT", 0, -y)
        tex:SetSize(WIDTH, ROW_H)
        NS.skinPart("stripe", tex)
    end
    local function header(text)
        NS.newHeading(child, text):SetPoint("TOP", 0, -y)
        y = y + HEADER_H
        odd = false
    end
    local function check(text, get, set, tip)
        local box = NS.newCheck(child, text, get, function(v)
            set(v)
            changed()
        end, tip)
        stripe()
        box:SetPoint("TOPRIGHT", 0, -y)
        box:SetRowWidth(WIDTH)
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
    -- usable says whether the option it belongs to is on.
    local function step(key, text, value, advance, usable, tip)
        local btn = NS.newButton(child, value(), STEP_W, tip and function()
            return tip
        end)
        stripe()
        btn:SetPoint("TOPRIGHT", -1, -(y + 1))
        btn:SetScript("OnClick", function()
            advance()
            changed()
        end)
        function btn:Refresh()
            NS.setText(self.Text, value())
            local on = usable()
            if self.usable ~= on then
                self.usable = on
                self:SetEnabled(on)
                NS.setColor(self.label, on and NS.themeColors.gold or NS.themeColors.dim)
            end
        end
        btn.key = key
        local fs = NS.newText(child, "GameFontNormalSmall", "LEFT")
        fs:SetPoint("LEFT", child, "TOPLEFT", LABEL_X, -(y + 12))
        fs:SetPoint("RIGHT", btn, "LEFT", -4, 0)
        NS.setText(fs, text)
        btn.label = fs
        controls[#controls + 1] = btn
        y = y + ROW_H
    end

    header(L["General Options"])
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
    flag("autoAccept", true, L["Auto Accept"], L["Accept a host's invite for you while you are asking for a layer."])
    flag("autoLeave", true, L["Auto-leave host group"], L["Leave a LayerWeaver host group once the swap is done. The wait is set below."])
    step("autoLeaveDelay", L["Leave after:"], delayText, function()
        NS.autoLeaveDelayNext()
    end, function()
        return settingsDB().autoLeave ~= false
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
        end, function()
            return settingsDB().skipNear == true
        end)
    end

    child:SetHeight(y + 4)
    page.tall = y + 4 + 74 + 30 -- the window height that shows every row
    page.controls = controls
    return page
end
