-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Minimap button and tooltip through LibDataBroker and LibDBIcon.

local _, NS = ...

local L = NS.L
local COL = NS.themeColors
local ICON_PATH = NS.MEDIA .. "logo64"
local LDB_NAME = "LayerWeaver"

local dataObj

local function getLibs()
    if not LibStub then return nil, nil end
    return LibStub("LibDataBroker-1.1", true), LibStub("LibDBIcon-1.0", true)
end

function NS.minimapShown()
    -- Without the icon libraries there is no button to show.
    local LDB, icons = getLibs()
    if not (LDB and icons) then return false end
    local cfg = LayerWeaverDB and LayerWeaverDB.minimap
    return not (type(cfg) == "table" and cfg.hide == true)
end

function NS.minimapToggle()
    local LDB, icons = getLibs()
    -- With no button to show, the hidden setting is left alone.
    if not (LDB and icons) then
        if NS.onRefresh then NS.onRefresh() end
        return false
    end
    LayerWeaverDB = LayerWeaverDB or {}
    if type(LayerWeaverDB.minimap) ~= "table" then LayerWeaverDB.minimap = {} end
    LayerWeaverDB.minimap.hide = not LayerWeaverDB.minimap.hide
    if LayerWeaverDB.minimap.hide then
        icons:Hide(LDB_NAME)
    else
        icons:Show(LDB_NAME)
    end
    if NS.onRefresh then NS.onRefresh() end
    return true
end

function NS.minimapRefresh()
    if not dataObj then return end
    local text = NS.layerStatusText("LayerWeaver")
    -- LDB fires a callback on every assignment, so only assign on a change.
    if dataObj.text ~= text then dataObj.text = text end
end

function NS.minimapInit()
    local LDB, icons = getLibs()
    if not (LDB and icons) then return end

    LayerWeaverDB = LayerWeaverDB or {}
    if type(LayerWeaverDB.minimap) ~= "table" then LayerWeaverDB.minimap = {} end
    -- LibDBIcon owns this table and does arithmetic on its values. A corrupt
    -- saved entry would error inside it on drag or restore.
    local saved = LayerWeaverDB.minimap
    for k, v in pairs(saved) do
        -- NaN would place the icon nowhere.
        if (type(v) ~= "number" and type(v) ~= "boolean") or v ~= v then saved[k] = nil end
    end
    -- LibDBIcon treats any value as hidden, while minimapShown wants true.
    if saved.hide ~= nil and type(saved.hide) ~= "boolean" then saved.hide = nil end

    if not dataObj then
        dataObj = LDB:NewDataObject(LDB_NAME, {
            type = "data source",
            label = "LayerWeaver",
            text = "LayerWeaver",
            icon = ICON_PATH,
            OnClick = function(self, btn)
                if btn == "RightButton" then
                    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
                        NS.hostSetHosting(not NS.hostIsHosting())
                        NS.say(NS.hostIsHosting() and L["Host ON."] or L["Host OFF."])
                    elseif NS.showQuickMenu then
                        NS.showQuickMenu(self)
                    end
                    return
                end
                NS.panelToggle()
            end,
            OnTooltipShow = function(tt)
                if not tt then return end
                tt:AddLine("LayerWeaver  |cff6e8c9e" .. NS.VERSION .. "|r", COL.title.r, COL.title.g, COL.title.b)

                local layerStr, _, _, mark = NS.layerStatusText(L["Detecting..."])
                -- The row label already says Layer, so a known layer shows its mark alone.
                local zone = NS.playerZoneName() or "?"
                tt:AddDoubleLine(L["Layer:"], string.format("%s (%s)", mark or layerStr, zone), 0.7, 0.7, 0.7, 1, 1, 1)

                local rem, resetIn = NS.capStatus()
                local capStr = NS.themePaint(string.format(L["%d / %d remaining"], rem, NS.CAP_TOTAL), NS.themeCapColor(rem))
                if resetIn and rem <= 0 then capStr = capStr .. " " .. string.format(L["(reset %s)"], NS.formatClock(resetIn)) end
                tt:AddDoubleLine(L["Zone cap:"], capStr, 0.7, 0.7, 0.7, 1, 1, 1)

                local hostState, hostInfo = NS.hostState()
                local hostStr
                if hostState == "off" then
                    hostStr = NS.themeOnOff(false)
                elseif hostState == "paused" then
                    hostStr = NS.themePaint(string.format(L["Paused (%s)"], hostInfo), COL.warn)
                elseif hostState == "auto" then
                    hostStr = NS.themePaint(string.format(L["ON (%s auto)"], hostInfo), COL.ok)
                else
                    hostStr = NS.themePaint(L["Ready"], COL.ok)
                end
                tt:AddDoubleLine(L["Hosting:"], hostStr, 0.7, 0.7, 0.7, 1, 1, 1)

                local st = NS.hostStats()
                if st.requests > 0 or st.invites > 0 then
                    tt:AddDoubleLine(L["Session:"], string.format(L["%d req / %d inv / %d join"], st.requests, st.invites, st.joined), 0.7, 0.7, 0.7, 0.8, 0.85, 0.92)
                end
                local life = NS.lifetimeStats()
                if life and (life.swaps > 0 or life.joined > 0) then
                    tt:AddDoubleLine(L["Lifetime:"], string.format(L["%d swaps / %d hosted"], life.swaps, life.joined), 0.7, 0.7, 0.7, 0.8, 0.85, 0.92)
                end

                tt:AddLine(" ")
                tt:AddLine(L["Left-click: Toggle panel"], 0.55, 0.55, 0.55)
                tt:AddLine(L["Right-click: Quick menu"], 0.55, 0.55, 0.55)
                tt:AddLine(L["Shift-right-click: Toggle hosting"], 0.55, 0.55, 0.55)
            end,
        })
    end

    icons:Register(LDB_NAME, dataObj, LayerWeaverDB.minimap)
    local button = icons.GetMinimapButton and icons:GetMinimapButton(LDB_NAME)
    if button then NS.skinPart("minimap", button) end
    NS.minimapRefresh()
end
