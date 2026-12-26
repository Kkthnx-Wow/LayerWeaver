-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The quick menu of the mini bar and the minimap button, in the game's own
-- context menu. It opens at the cursor and closes itself.

local _, NS = ...

local L = NS.L

local function refresh()
    if NS.onRefresh then NS.onRefresh() end
end

-- Every check box reads its state each time the menu draws, since a slash
-- command or keybind may change it while the menu is open.
local function quietOn()
    return not (type(LayerWeaverDB) == "table" and LayerWeaverDB.quietChat == false)
end

local function toggleQuiet()
    if type(LayerWeaverDB) ~= "table" then LayerWeaverDB = {} end
    LayerWeaverDB.quietChat = not quietOn()
    refresh()
end

local function autoAcceptOn()
    return NS.requestAutoAccept()
end

local function toggleAutoAccept()
    NS.requestSetAutoAccept(not NS.requestAutoAccept())
end

local function hostOn()
    return NS.hostIsHosting()
end

local function toggleHost()
    NS.hostSetHosting(not NS.hostIsHosting())
    refresh()
end

local function miniBarOn()
    return NS.miniBarShown()
end

local function toggleMiniBar()
    NS.miniBarToggle()
end

local function minimapOn()
    return NS.minimapShown() == true
end

local function toggleMinimap()
    -- Without the icon libraries the toggle changes nothing, so say nothing.
    if not NS.minimapToggle() then return end
    if not NS.minimapShown() then NS.say(L["Minimap button hidden. Type /lw minimap or open Options to restore it."]) end
end

local function askGuild()
    NS.requestSwapGuild(nil)
    refresh()
end

local function action()
    NS.requestAction()
    refresh()
end

local function build(_, root)
    local panel = _G.LayerWeaverPanel
    root:CreateTitle("LayerWeaver")
    root:CreateButton((panel and panel:IsShown()) and L["Close Panel"] or L["Open Panel"], NS.panelToggle)
    root:CreateButton(NS.requestRoleText(NS.requestRole()), action)
    root:CreateButton(L["Ask Guild"], askGuild)
    root:CreateDivider()
    root:CreateCheckbox(L["Auto Accept"], autoAcceptOn, toggleAutoAccept)
    root:CreateCheckbox(L["Host"], hostOn, toggleHost)
    root:CreateCheckbox(L["Hide Swap Spam"], quietOn, toggleQuiet)
    root:CreateCheckbox(L["Mini Bar"], miniBarOn, toggleMiniBar)
    root:CreateCheckbox(L["Minimap Button"], minimapOn, toggleMinimap)
end

-- The menu closes when owner is hidden.
function NS.showQuickMenu(owner)
    MenuUtil.CreateContextMenu(owner, build)
end
