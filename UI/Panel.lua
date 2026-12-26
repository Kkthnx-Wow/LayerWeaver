-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The main window, on Blizzard's portrait window template with two tabs.
-- Rows are pooled and the display order is cached, so a refresh while open
-- allocates no tables per tick.

local _, NS = ...

local COL = NS.themeColors
local L = NS.L
local newText, newButton, setText, setColor = NS.newText, NS.newButton, NS.setText, NS.setColor
local CAP_TOTAL = NS.CAP_TOTAL

local W, H = 338, 440
local TAB_LAYERS, TAB_OPTIONS = 1, 2
local TABS_H = 30 -- how far the tabs hang under the window
local LIST_W, ROW_H = 300, 20

local panel
local refreshPanel

local function savePanelPos()
    if not panel then return end
    local point, _, _, x, y = panel:GetPoint()
    if type(LayerWeaverDB) == "table" and point and x and y then LayerWeaverDB.panelPoint = { point = point, x = x, y = y } end
end

local function rowClick(self)
    if not self._entry then return end
    if self._isHere then
        NS.requestSetNotice(L["You are already on that layer."], 10)
        return
    end
    NS.requestSwap(not NS.layerIsPrivate() and self._entry.id or nil)
end

local function getOrCreateRow(child, idx, rows)
    if rows[idx] then return rows[idx] end
    local row = CreateFrame("Button", nil, child)
    row:SetSize(LIST_W, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(idx - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row._letter = newText(row, "GameFontNormal", "LEFT")
    row._letter:SetPoint("LEFT", 8, 0)
    row._letter:SetWidth(30)

    row._tag = newText(row, "GameFontHighlightSmall", "RIGHT")
    row._tag:SetPoint("RIGHT", -8, 0)

    row._zone = newText(row, "GameFontHighlightSmall", "LEFT")
    row._zone:SetPoint("LEFT", row._letter, "RIGHT", 4, 0)
    row._zone:SetPoint("RIGHT", row._tag, "LEFT", -8, 0)

    row:SetScript("OnClick", rowClick)
    rows[idx] = row
    return row
end

-- Layer and zone beside the portrait, hosting on the right, swaps below.
local function buildHeader()
    local layerText = newText(panel, "GameFontNormalLarge", "LEFT")
    layerText:SetPoint("TOPLEFT", 62, -27)
    layerText:SetWidth(138)
    panel._layerText = layerText

    local zoneText = newText(panel, "GameFontHighlightSmall", "LEFT")
    zoneText:SetPoint("TOPLEFT", layerText, "BOTTOMLEFT", 0, -2)
    zoneText:SetWidth(138)
    panel._zoneText = zoneText

    local hostText = newText(panel, "GameFontNormal", "RIGHT")
    hostText:SetPoint("TOPRIGHT", -12, -29)
    hostText:SetWidth(122)
    panel._hostText = hostText

    local hostSub = newText(panel, "GameFontHighlightSmall", "RIGHT")
    hostSub:SetPoint("TOPRIGHT", hostText, "BOTTOMRIGHT", 0, -4)
    hostSub:SetWidth(122)
    panel._hostSub = hostSub

    local capBox = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    capBox:SetPoint("TOPLEFT", 4, -62)
    capBox:SetPoint("TOPRIGHT", -6, -62)
    capBox:SetHeight(22)
    local capBar = NS.newStatusBar(capBox)
    capBar:SetPoint("TOPLEFT", 4, -4)
    capBar:SetPoint("BOTTOMRIGHT", -4, 4)
    capBar:SetMinMaxValues(0, CAP_TOTAL)
    panel._capBar = capBar
    local capText = newText(capBar, "GameFontHighlightSmall", "CENTER")
    capText:SetPoint("CENTER")
    capText:SetWidth(W - 30)
    panel._capText = capText
end

local function buildLayersPage(parent)
    local page = CreateFrame("Frame", nil, parent)

    local heading = newText(page, "GameFontNormalSmall", "LEFT")
    heading:SetPoint("TOPLEFT", 12, -8)
    setText(heading, L["Known Layers"])

    local hint = newText(page, "GameFontDisableSmall", "RIGHT")
    hint:SetPoint("TOPRIGHT", -12, -8)
    page._hint = hint

    local scroll, child = NS.newScroll(page)
    scroll:SetPoint("TOPLEFT", 6, -24)
    scroll:SetPoint("BOTTOMRIGHT", -22, 4)
    child:SetWidth(LIST_W)
    page._child = child
    page._rows = {}

    local empty = newText(page, "GameFontDisable", "CENTER")
    empty:SetPoint("CENTER", 0, 0)
    empty:SetWidth(240)
    empty:SetWordWrap(true)
    setText(empty, L["No layers seen yet. Walk near some creatures."])
    page._empty = empty
    return page
end

local function swapTip()
    local role = NS.requestRole()
    if role == "leave" then return L["Leave the host group you joined."] end
    if role == "joining" then return NS.requestRoleText(role) end
    if role == "stop" then return L["Stop the current request."] end
    return L["Ask your zone for a different layer. /lw guild asks only your guild."]
end

local function buildButtons()
    local swapBtn = newButton(panel, L["Swap Layer"], 122, swapTip)
    swapBtn:SetPoint("BOTTOMLEFT", 6, 4)
    swapBtn:SetScript("OnClick", function()
        NS.requestAction()
    end)
    panel._swapBtn = swapBtn

    local guildBtn = newButton(panel, L["Guild"], 58, function()
        return L["Ask only your guild in guild chat (/lw guild)."]
    end)
    guildBtn:SetPoint("LEFT", swapBtn, "RIGHT", 2, 0)
    guildBtn:SetScript("OnClick", function()
        NS.requestSwapGuild(nil)
        refreshPanel()
    end)
    panel._guildBtn = guildBtn

    local hostBtn = newButton(panel, L["Host: ON"], 84, function()
        return NS.hostPauseReason() or L["Toggle hosting swaps for other players (/lw host)"]
    end)
    hostBtn:SetPoint("LEFT", guildBtn, "RIGHT", 2, 0)
    hostBtn:SetScript("OnClick", function()
        NS.hostSetHosting(not NS.hostIsHosting())
        refreshPanel()
    end)
    panel._hostBtn = hostBtn

    local kickBtn = newButton(panel, L["Kick"], 54, function()
        return L["Remove guests LayerWeaver invited (/lw kick)"]
    end)
    kickBtn:SetPoint("LEFT", hostBtn, "RIGHT", 2, 0)
    kickBtn:SetScript("OnClick", function()
        NS.hostKick()
    end)
    panel._kickBtn = kickBtn
end

local function selectTab(id)
    PanelTemplates_SetTab(panel, id)
    panel._layers:SetShown(id == TAB_LAYERS)
    panel._options:SetShown(id == TAB_OPTIONS)
    refreshPanel()
end

local function tabClick(self)
    NS.playUI("IG_CHARACTER_INFO_TAB")
    selectTab(self:GetID())
end

local function buildTabs()
    for id, text in ipairs({ L["Layers"], L["Options"] }) do
        local tab = CreateFrame("Button", "LayerWeaverPanelTab" .. id, panel, "PanelTabButtonTemplate")
        tab:SetID(id)
        tab:SetText(text)
        tab:SetScript("OnClick", tabClick)
        if id == 1 then tab:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 11, 2) end
    end
    PanelTemplates_SetNumTabs(panel, 2)
    selectTab(TAB_LAYERS)
end

local function buildPanel()
    panel = CreateFrame("Frame", "LayerWeaverPanel", UIParent, "ButtonFrameTemplate")
    -- Hidden first, so the tabs size themselves on the first show.
    panel:Hide()
    panel:SetSize(W, H)
    panel:SetTitle("LayerWeaver")
    panel:SetPortraitToAsset(NS.MEDIA .. "logo64")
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
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePanelPos()
    end)
    panel:SetClampedToScreen(true)
    panel:SetClampRectInsets(0, 0, 0, -TABS_H)
    panel:SetFrameStrata("HIGH")
    panel:SetToplevel(true)
    UISpecialFrames[#UISpecialFrames + 1] = "LayerWeaverPanel"

    buildHeader()

    local inset = panel.Inset
    inset:ClearAllPoints()
    inset:SetPoint("TOPLEFT", 4, -86)
    inset:SetPoint("BOTTOMRIGHT", -6, 72)

    -- Session counts and version, along the bottom of either tab.
    local version = newText(inset, "GameFontDisableSmall", "RIGHT")
    version:SetPoint("BOTTOMRIGHT", -10, 6)
    setText(version, "v" .. NS.VERSION)
    local stats = newText(inset, "GameFontDisableSmall", "LEFT")
    stats:SetPoint("BOTTOMLEFT", 10, 6)
    stats:SetPoint("RIGHT", version, "LEFT", -6, 0)
    panel._stats = stats

    panel._layers = buildLayersPage(inset)
    panel._options = NS.buildOptions(inset)
    for _, page in ipairs({ panel._layers, panel._options }) do
        page:SetPoint("TOPLEFT", 0, 0)
        page:SetPoint("BOTTOMRIGHT", 0, 20)
    end

    local notice = newText(panel, "GameFontHighlightSmall", "LEFT")
    notice:SetPoint("TOPLEFT", inset, "BOTTOMLEFT", 8, -2)
    notice:SetPoint("BOTTOMRIGHT", -14, 30)
    notice:SetJustifyV("MIDDLE")
    notice:SetWordWrap(true)
    panel._notice = notice

    buildButtons()
    buildTabs()
end

-- The sorted list is kept until the layer set or zone changes, so a tick
-- allocates no list or sort closure.
local listDisplay, listDisplayRev, listDisplayZone
local function displayLayers(zone)
    local rev = (NS.layerRevision and NS.layerRevision()) or 0
    if not listDisplay or listDisplayRev ~= rev or listDisplayZone ~= zone then
        local list = NS.layerList()
        table.sort(list, function(a, b)
            local aHere = (a.zone == zone) and 1 or 0
            local bHere = (b.zone == zone) and 1 or 0
            if aHere ~= bHere then return aHere > bHere end
            return a.n < b.n
        end)
        listDisplay, listDisplayRev, listDisplayZone = list, rev, zone
    end
    return listDisplay
end

local function refreshLayerList()
    local page = panel._layers
    if not page:IsShown() then return end
    local child, rows = page._child, page._rows
    local zone = NS.playerZoneName()
    local list = displayLayers(zone)
    local cur = NS.layerCurrent()

    for idx = 1, #list do
        local entry = list[idx]
        local row = getOrCreateRow(child, idx, rows)
        local isHere = cur ~= nil and NS.layerSame(entry.id, cur)
        row._entry, row._isHere = entry, isHere
        setText(row._letter, entry.letter or "?")
        setColor(row._letter, isHere and COL.ok or COL.gold)
        setText(row._zone, entry.zone or "?")
        if isHere then
            setText(row._tag, L["Here"])
        elseif not NS.FOREVER and entry.nwb then
            setText(row._tag, string.format(L["Layer %s"], entry.nwb))
        else
            setText(row._tag, entry.zone == zone and L["swap"] or "")
        end
        setColor(row._tag, isHere and COL.ok or COL.dim)
        if not row:IsShown() then row:Show() end
    end
    for idx = #list + 1, #rows do
        rows[idx]:Hide()
    end

    local h = math.max(1, #list * ROW_H)
    if child._h ~= h then
        child._h = h
        child:SetHeight(h)
    end
    page._empty:SetShown(#list == 0)
    setText(page._hint, NS.layerIsPrivate() and L["Click a layer to swap"] or L["Click a layer to ask for it"])
end

local function refreshHeader()
    local text, state, isNew = NS.layerStatusText(L["Detecting..."])
    setText(panel._layerText, text)
    if state == "layer" or state == "nwb" then
        setColor(panel._layerText, isNew and COL.ok or COL.gold)
    else
        setColor(panel._layerText, COL.dim)
    end
    setText(panel._zoneText, NS.playerZoneName() or "")

    local host, info = NS.hostState()
    local label, col, sub, button = L["Hosting"], COL.ok, "", L["Host: ON"]
    if host == "off" then
        label, col, button = L["Host OFF"], COL.dim, L["Host: OFF"]
    elseif host == "paused" then
        label, col, sub, button = L["Paused"], COL.warn, info, L["Paused"]
    elseif host == "auto" then
        label, sub = string.format(L["Host %s"], info), L["after your swap"]
    end
    setText(panel._hostText, label)
    setColor(panel._hostText, col)
    setText(panel._hostSub, sub)
    setText(panel._hostBtn.Text, button)

    local left, resetIn = NS.capStatus()
    if panel._capLeft ~= left then
        panel._capLeft = left
        local c = NS.themeCapColor(left)
        panel._capBar:SetValue(left)
        panel._capBar:SetStatusBarColor(c.r, c.g, c.b)
    end
    if resetIn and left <= 0 then
        setText(panel._capText, string.format(L["%d / %d left"], left, CAP_TOTAL) .. ". " .. string.format(L["Cap resets in %s"], NS.formatClock(resetIn)))
    else
        setText(panel._capText, string.format(L["Zone swaps: %d / %d left"], left, CAP_TOTAL))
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
    return L["Ready. Press Swap Layer to switch."], COL.dim
end

-- The button is narrow, so it keeps short labels for the shared roles.
local function swapLabel()
    local role = NS.requestRole()
    if role == "leave" then return L["Leave Group"] end
    if role == "joining" then return L["Joining..."] end
    if role == "stop" then return L["Stop Asking"] end
    return L["Swap Layer"]
end

refreshPanel = function()
    if not panel or not panel:IsShown() then return end
    refreshHeader()
    local text, col = noticeLine()
    setText(panel._notice, text)
    setColor(panel._notice, col)
    setText(panel._swapBtn.Text, swapLabel())
    local st = NS.hostStats()
    setText(panel._stats, string.format(L["Req: %d  Askers: %d  Inv: %d  Joined: %d"], st.requests, st.askers, st.invites, st.joined))
    NS.optionsRefresh()
    refreshLayerList()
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
