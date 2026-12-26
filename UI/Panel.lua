-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The main window: your layer in large type, the zone swaps left, one swap
-- button, and a card for each known layer. The window is as tall as its cards
-- need. Cards are pooled and the display order is cached, so a refresh while
-- open allocates no tables per tick.

local _, NS = ...

local COL = NS.themeColors
local L = NS.L
local newText, newButton, setText, setColor = NS.newText, NS.newButton, NS.setText, NS.setColor
local CAP_TOTAL = NS.CAP_TOTAL

local W = 338
local PAD = 16
local LIST_TOP = 274 -- where the cards start
local CARD_W, CARD_H, CARD_STEP = 306, 40, 42
local BAR_ROOM = 17 -- the cards give this up while the scroll bar shows
local CARDS_MIN, CARDS_MAX = 2, 5 -- shown before the list scrolls
local BOTTOM = 16

-- The art of Forever's buttons and swap bar has an empty rim, so both reach out
-- this far to line up with the cards.
local BUTTON_RIM, BAR_RIM = NS.FOREVER and 2 or 0, NS.FOREVER and 4 or 0
local GUILD_W, HOST_W, KICK_W = 118 + BUTTON_RIM, 110, 70 + BUTTON_RIM -- the longest label gets the most room
-- Your layer is the largest thing in the window.
local TITLE_FONT = _G.GameFontNormalHuge3 and "GameFontNormalHuge3" or "GameFontNormalHuge"

local panel
local refreshPanel

local function savePanelPos()
    if not panel then return end
    local point, _, _, x, y = panel:GetPoint()
    if type(LayerWeaverDB) == "table" and point and x and y then LayerWeaverDB.panelPoint = { point = point, x = x, y = y } end
end

-- Holds the window by its top left corner, so it grows downward and no button
-- moves from under the cursor when a layer is found.
local function pinTop()
    local left, top, screenTop = panel:GetLeft(), panel:GetTop(), UIParent:GetTop()
    if not (left and top and screenTop) then return end
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left, top - screenTop)
end

local function setHeight(h)
    if panel._tall == h then return end
    panel._tall = h
    panel:SetHeight(h)
end

local function cardClick(self)
    if not self._entry then return end
    if self._isHere then
        NS.requestSetNotice(L["You are already on that layer."], 10)
        return
    end
    -- In a host group, or on the way into one, a new ask would leave it.
    local role = NS.requestRole()
    if role == "leave" or role == "joining" then return end
    NS.requestSwap(not NS.layerIsPrivate() and self._entry.id or nil)
end

local function cardEnter(self)
    if not self._entry then return end
    -- On Classic and TBC the letter is ours, and NWB users know the number.
    local nwb = not NS.FOREVER and self._entry.nwb
    nwb = nwb and string.format(L["Layer %s"], nwb) or nil
    if self._isHere then
        if nwb then NS.showTip(self, "ANCHOR_RIGHT", nwb) end
        return
    end
    local role = NS.requestRole()
    if role == "leave" or role == "joining" then
        NS.showTip(self, "ANCHOR_RIGHT", role == "leave" and L["Leave your current group before swapping layers."] or NS.requestRoleText(role))
        return
    end
    NS.showTip(self, "ANCHOR_RIGHT", NS.layerIsPrivate() and L["Click to swap"] or L["Click to ask"], nwb)
end

local function getOrCreateCard(child, idx, cards)
    if cards[idx] then return cards[idx] end
    local card = CreateFrame("Button", nil, child)
    card:SetHeight(CARD_H)
    card:SetPoint("TOPLEFT", 0, -(idx - 1) * CARD_STEP)
    card:SetPoint("TOPRIGHT", 0, -(idx - 1) * CARD_STEP)
    local bg = card:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    NS.setArt(bg, "friends-card-default", "ClickCastList-ButtonBackground")
    -- The same art marks the card under the cursor and the layer you are on.
    local hover = card:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetBlendMode("ADD")
    NS.setArt(hover, "friends-card-selected", "ClickCastList-ButtonHighlight")
    local mark = card:CreateTexture(nil, "BORDER")
    mark:SetAllPoints()
    mark:SetBlendMode("ADD")
    NS.setArt(mark, "friends-card-selected", "ClickCastList-ButtonHighlight")
    card._mark = mark

    card._letter = newText(card, "GameFontNormalLarge", "CENTER")
    card._letter:SetPoint("LEFT", 6, 0)
    card._letter:SetWidth(40)

    local icon = card:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("RIGHT", -7, 0)
    icon:SetTexture(NS.swapIcon())
    card._icon = icon

    card._zone = newText(card, "GameFontHighlight", "LEFT")
    card._zone:SetPoint("TOPLEFT", 52, -5)
    card._zone:SetPoint("TOPRIGHT", -43, -5) -- clear of the icon
    card._tag = newText(card, "GameFontHighlightSmall", "LEFT")
    card._tag:SetPoint("BOTTOMLEFT", 52, 5)
    card._tag:SetPoint("BOTTOMRIGHT", -43, 5)

    card:SetScript("OnClick", cardClick)
    card:SetScript("OnEnter", cardEnter)
    card:SetScript("OnLeave", NS.hideTip)
    cards[idx] = card
    NS.skinPart("card", card)
    return card
end

local function swapTip()
    local role = NS.requestRole()
    if role == "leave" then return L["Leave the host group you joined."] end
    if role == "joining" then return NS.requestRoleText(role) end
    if role == "stop" then return L["Stop the current request."] end
    return L["Ask your zone for a different layer. /lw guild asks only your guild."]
end

local function centered(page, font, y)
    local fs = newText(page, font, "CENTER")
    fs:SetPoint("TOP", 0, y)
    fs:SetWidth(W - 2 * PAD)
    return fs
end

local function buildButtons(page)
    local swapBtn = newButton(page, L["Swap Layer"], 230, swapTip, true)
    swapBtn:SetPoint("TOP", 0, -138)
    swapBtn:SetScript("OnClick", function()
        NS.requestAction()
    end)
    panel._swapBtn = swapBtn

    local hostBtn = newButton(page, L["Host: ON"], HOST_W, function()
        return NS.hostPauseReason() or L["Toggle hosting swaps for other players (/lw host)"]
    end)
    hostBtn:SetPoint("TOPLEFT", PAD - BUTTON_RIM + GUILD_W + 4, -172)
    hostBtn:SetScript("OnClick", function()
        NS.hostSetHosting(not NS.hostIsHosting())
        refreshPanel()
    end)
    panel._hostBtn = hostBtn

    local guildBtn = newButton(page, L["Ask Guild"], GUILD_W, function()
        return L["Ask only your guild in guild chat (/lw guild)."]
    end)
    guildBtn:SetPoint("RIGHT", hostBtn, "LEFT", -4, 0)
    guildBtn:SetScript("OnClick", function()
        NS.requestSwapGuild(nil)
        refreshPanel()
    end)
    panel._guildBtn = guildBtn

    local kickBtn = newButton(page, L["Kick"], KICK_W, function()
        return L["Remove guests LayerWeaver invited (/lw kick)"]
    end)
    kickBtn:SetPoint("LEFT", hostBtn, "RIGHT", 4, 0)
    kickBtn:SetScript("OnClick", function()
        NS.hostKick()
    end)
    panel._kickBtn = kickBtn
end

local function buildLayersPage()
    local page = CreateFrame("Frame", nil, panel)
    page:SetAllPoints()

    panel._layerText = NS.newTitle(page)
    panel._zoneText = centered(page, "GameFontHighlight", -70)
    panel._hostText = centered(page, "GameFontHighlightSmall", -88)

    local capBar = NS.newCapBar(page)
    capBar:SetPoint("TOPLEFT", PAD - BAR_RIM, -104)
    capBar:SetPoint("TOPRIGHT", BAR_RIM - PAD, -104)
    panel._capBar = capBar

    buildButtons(page)

    local notice = centered(page, "GameFontHighlightSmall", -197)
    notice:SetHeight(40) -- three lines
    notice:SetJustifyV("MIDDLE")
    notice:SetWordWrap(true)
    panel._notice = notice

    NS.newHeading(page, L["Known Layers"]):SetPoint("TOP", 0, -238)

    local scroll, child = NS.newScroll(page)
    scroll:SetPoint("TOPLEFT", PAD, -LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, BOTTOM)
    scroll:SetPanExtent(CARD_STEP) -- one notch moves one card
    child:SetWidth(CARD_W)
    page._scroll, page._child, page._cards = scroll, child, {}

    local empty = centered(page, "GameFontHighlightSmall", -(LIST_TOP + 24))
    setColor(empty, COL.dim)
    empty:SetWordWrap(true)
    setText(empty, L["No layers seen yet. Walk near some creatures."])
    page._empty = empty
    return page
end

local function selectTab(options)
    panel._tabLayers:SetSelected(not options)
    panel._tabOptions:SetSelected(options)
    panel._layers:SetShown(not options)
    panel._options:SetShown(options)
    if options then setHeight(panel._options.tall) end
    refreshPanel()
end

local function buildTabs()
    panel._tabLayers = NS.newSideTab(panel, NS.MEDIA .. "logo64", L["Layers"], function()
        selectTab(false)
    end)
    panel._tabLayers:SetPoint("TOPLEFT", panel, "TOPRIGHT", 0, -30)
    panel._tabOptions = NS.newSideTab(panel, NS.MEDIA .. "icongear64", L["Options"], function()
        selectTab(true)
    end)
    panel._tabOptions:SetPoint("TOP", panel._tabLayers, "BOTTOM", 0, -2)
end

local function buildPanel()
    panel = CreateFrame("Frame", "LayerWeaverPanel", UIParent, "PortraitFrameTemplate")
    panel:Hide()
    panel:SetWidth(W)
    setHeight(LIST_TOP + CARDS_MIN * CARD_STEP + BOTTOM)
    panel:SetTitle("LayerWeaver")
    panel:SetPortraitToAsset(NS.MEDIA .. "logo128")
    -- The template's own close handler goes through the panel manager.
    panel.CloseButton:SetScript("OnClick", function()
        panel:Hide()
    end)

    local point, x, y = NS.savedAnchor(LayerWeaverDB and LayerWeaverDB.panelPoint)
    if point then
        panel:SetPoint(point, UIParent, point, x, y)
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    pinTop()
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        pinTop()
        savePanelPos()
    end)
    panel:SetClampedToScreen(true)
    panel:SetClampRectInsets(0, NS.SIDE_TAB_W, 0, 0) -- the tabs stay on the screen too
    panel:SetFrameStrata("HIGH")
    panel:SetToplevel(true)
    UISpecialFrames[#UISpecialFrames + 1] = "LayerWeaverPanel"

    panel._layers = buildLayersPage()
    panel._options = NS.buildOptions(panel)
    buildTabs()
    NS.skinPart("window", panel)
    selectTab(false)
end

-- The sorted list is kept until the layers, the zone or yours change, so a tick
-- allocates no list or sort closure.
local listDisplay, listDisplayRev, listDisplayZone, listDisplayCur
-- Your layer first, then this zone, then the rest.
local function rank(entry, zone, cur)
    if cur ~= nil and NS.layerSame(entry.id, cur) then return 1 end
    return entry.zone == zone and 2 or 3
end

local function displayLayers(zone, cur)
    local rev = (NS.layerRevision and NS.layerRevision()) or 0
    if not listDisplay or listDisplayRev ~= rev or listDisplayZone ~= zone or listDisplayCur ~= cur then
        local list = NS.layerList()
        table.sort(list, function(a, b)
            local aRank, bRank = rank(a, zone, cur), rank(b, zone, cur)
            if aRank ~= bRank then return aRank < bRank end
            local aLast, bLast = a.last or 0, b.last or 0
            if aLast ~= bLast then return aLast > bLast end
            return a.n < b.n
        end)
        listDisplay, listDisplayRev, listDisplayZone, listDisplayCur = list, rev, zone, cur
    end
    return listDisplay
end

local function refreshCard(card, entry, zone, cur)
    local isHere = cur ~= nil and NS.layerSame(entry.id, cur)
    local sameZone = entry.zone == zone
    card._entry, card._isHere = entry, isHere
    setText(card._letter, entry.letter or "?")
    setColor(card._letter, isHere and COL.ok or COL.gold)
    setText(card._zone, entry.zone or "?")
    -- The age changes once a minute, and only then is its text built.
    local age = isHere and -1 or math.max(0, math.floor((time() - (entry.last or time())) / 60))
    if card._age ~= age then
        card._age = age
        setText(card._tag, isHere and L["You are here"] or age == 0 and L["Seen just now"] or string.format(L["Seen %d min ago"], age))
    end
    setColor(card._tag, isHere and COL.ok or COL.dim)
    local look = isHere and "here" or sameZone and "swap" or "far"
    if card._look ~= look then
        card._look = look
        card._mark:SetShown(isHere)
        card._icon:SetShown(look == "swap")
        card:EnableMouse(look ~= "far") -- a layer of another zone cannot be asked for
    end
    if not card:IsShown() then card:Show() end
end

local function refreshLayerList()
    local page = panel._layers
    if not page:IsShown() then return end
    local child, cards = page._child, page._cards
    local zone = NS.playerZoneName()
    local cur = NS.layerCurrent()
    local list = displayLayers(zone, cur)
    local count = #list

    for idx = 1, count do
        refreshCard(getOrCreateCard(child, idx, cards), list[idx], zone, cur)
    end
    for idx = count + 1, #cards do
        if cards[idx]:IsShown() then cards[idx]:Hide() end
    end

    if page._count ~= count then
        page._count = count
        child:SetHeight(math.max(1, count * CARD_STEP))
        page._empty:SetShown(count == 0)
        local room = count > CARDS_MAX and BAR_ROOM or 0
        child:SetWidth(CARD_W - room)
        page._scroll:SetPoint("BOTTOMRIGHT", -PAD - room, BOTTOM)
    end
    setHeight(LIST_TOP + math.min(CARDS_MAX, math.max(CARDS_MIN, count)) * CARD_STEP + BOTTOM)
end

local function refreshHeader()
    local text, state = NS.layerStatusText(L["Detecting..."])
    local known = state == "layer" or state == "nwb"
    -- A dungeon's name is longer than a layer's.
    local font = known and TITLE_FONT or "GameFontNormalLarge"
    if panel._layerText._font ~= font then
        panel._layerText._font = font
        panel._layerText:SetFontObject(font)
        panel._layerText._col = nil -- the font brings its own color
    end
    setText(panel._layerText, text)
    setColor(panel._layerText, known and COL.ok or COL.dim)
    -- In an instance the title is already the name of the place.
    setText(panel._zoneText, state ~= "instance" and NS.playerZoneName() or "")

    local host, info = NS.hostState()
    local label, col, button = L["Hosting"], COL.ok, L["Host: ON"]
    if host == "off" then
        label, col, button = L["Host OFF"], COL.dim, L["Host: OFF"]
    elseif host == "paused" then
        label, col, button = L["Paused"], COL.warn, L["Host: ON"]
        if info and info ~= "" then label = label .. ": " .. info end
    elseif host == "auto" then
        label = string.format(L["Host %s"], info) .. ", " .. L["after your swap"]
    end
    setText(panel._hostText, label)
    setColor(panel._hostText, col)
    setText(panel._hostBtn.Text, button)

    local left, resetIn = NS.capStatus()
    panel._capBar:SetLeft(left)
    if resetIn and left <= 0 then
        setText(panel._capBar.Text, string.format(L["Cap resets in %s"], NS.formatClock(resetIn)))
    else
        setText(panel._capBar.Text, string.format(L["Zone swaps: %d / %d left"], left, CAP_TOTAL))
    end
end

-- The most pressing thing to say, and its color.
local function noticeLine()
    local evict = NS.layerEvictLeft and NS.layerEvictLeft()
    if evict and evict > 0 then return string.format(L["Known layers clear in %s"], NS.formatClock(evict)), COL.warn end
    local leaveIn = NS.requestLeaveCountdown()
    if leaveIn then return string.format(L["Swapped. Leaving the host group in %ds."], leaveIn), COL.ok end
    local heard, text = NS.requestHeardSummary(), NS.requestNotice()
    if heard then return text and (text .. "\n" .. heard) or heard, COL.text end
    if text then return text, COL.text end
    local role = NS.requestRole()
    if role == "leave" then return L["Leave the host group you joined."], COL.text end
    if role ~= "swap" then return NS.requestRoleText(role), COL.text end
    local blocked = NS.requestBlockedText()
    if blocked then return blocked, COL.warn end
    return L["Ready. Press Swap Layer to switch."], COL.dim
end

-- Short labels for the shared roles.
local function swapLabel()
    local role = NS.requestRole()
    if role == "leave" then return L["Leave Group"] end
    if role == "joining" then return L["Joining..."] end
    if role == "stop" then return L["Stop Asking"] end
    return L["Swap Layer"]
end

refreshPanel = function()
    if not panel or not panel:IsShown() then return end
    if panel._layers:IsShown() then
        refreshHeader()
        local text, col = noticeLine()
        setText(panel._notice, text)
        setColor(panel._notice, col)
        setText(panel._swapBtn.Text, swapLabel())
        refreshLayerList()
    else
        NS.optionsRefresh()
    end
end

function NS.panelToggle()
    if not panel then buildPanel() end
    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
        refreshPanel()
    end
end

-- A burst of events becomes one refresh 0.1 s later.
local refreshQueued = false
local function runRefresh()
    refreshQueued = false
    refreshPanel()
    if NS.miniBarRefresh then NS.miniBarRefresh() end
    if NS.minimapRefresh then NS.minimapRefresh() end
end

-- The ticker's refresh runs in the ticker's own frame, so an idle second
-- schedules no timer. A queued refresh is about to do the same work.
function NS.onTickRefresh()
    if not refreshQueued then runRefresh() end
end

function NS.onRefresh()
    if refreshQueued then return end
    refreshQueued = true
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        if pcall(C_Timer.After, 0.1, runRefresh) then return end
        -- A refused schedule must not wedge every later refresh.
        refreshQueued = false
    end
    runRefresh() -- no timer could be scheduled
end
