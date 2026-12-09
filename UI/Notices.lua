-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Small notices outside the windows. The layer line on unit tooltips, the
-- alert when the layer changes, and the group sound mute while hosting.

local _, NS = ...
local isSecret = NS.isSecret
local L = NS.L
local COL = NS.themeColors

local installed = false

-- Tooltip layer line. Clients with the tooltip data processor run its post
-- call. Older ones fire OnTooltipSetUnit instead.

local function addLayerLine(tooltip, guid)
    local db = LayerWeaverDB
    if type(db) == "table" and db.tooltipLayer == false then return end
    local text, ours = NS.layerTooltipText(guid)
    if not text then return end
    local c = ours and COL.ok or COL.info
    tooltip:AddLine(text, c.r, c.g, c.b)
end

-- The unit's GUID from the tooltip itself, for clients whose data has none.
local function tooltipGuid(tooltip)
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not ok or isSecret(unit) or type(unit) ~= "string" then return nil end
    local guid = UnitGUID(unit)
    if isSecret(guid) then return nil end
    return guid
end

local function onUnitData(tooltip, data)
    if tooltip ~= GameTooltip then return end
    local guid = (not isSecret(data) and type(data) == "table") and data.guid or nil
    if isSecret(guid) or type(guid) ~= "string" then guid = tooltipGuid(tooltip) end
    addLayerLine(tooltip, guid)
end

local function onSetUnit(tooltip)
    addLayerLine(tooltip, tooltipGuid(tooltip))
end

-- Runs once at login. Neither hook can be removed, so the setting is read on
-- every tooltip instead.
function NS.tooltipInit()
    if installed or type(GameTooltip) ~= "table" then return end
    installed = true
    local tdp = TooltipDataProcessor
    local unitType = type(Enum) == "table" and type(Enum.TooltipDataType) == "table" and Enum.TooltipDataType.Unit
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and unitType then
        tdp.AddTooltipPostCall(unitType, onUnitData)
    elseif GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", onSetUnit)
    else
        NS.log("tooltip", "no unit hook on this client")
    end
end

-- Layer change alert. Only a change inside one zone is news. A first read
-- after login or a loading screen into another zone is not.
-- ALARM_CLOCK_WARNING_3. Its id is in the Classic and Anniversary sound
-- tables, and the client's own constant wins where it has one.
local ALERT_SOUND = (type(SOUNDKIT) == "table" and type(SOUNDKIT.ALARM_CLOCK_WARNING_3) == "number") and SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12889
local lastId, lastZone = nil, nil

function NS.noticeLayerChanged(newId, zone)
    local wasId, wasZone = lastId, lastZone
    lastId, lastZone = newId, zone
    if not wasId or not zone or zone ~= wasZone or NS.layerSame(wasId, newId) then return end
    local db = LayerWeaverDB
    if type(db) ~= "table" then return end
    if db.alertToast == true and type(UIErrorsFrame) == "table" then
        local c = COL.accent
        UIErrorsFrame:AddMessage(string.format(L["Now on %s"], NS.layerLabel(newId)), c.r, c.g, c.b)
    end
    if db.alertSound == true and type(PlaySound) == "function" then pcall(PlaySound, ALERT_SOUND, "Master") end
end

-- Group sound mute. The invite chime, which is also the accept chime, and
-- each race's "already in a group" and "party full" voice lines. Hosting
-- sends many invites, so these repeat. Ids come from the client file list.
-- Muting a file a client lacks does nothing.
local GROUP_SOUNDS = {
    567451, -- sound/interface/iplayerinvitea.ogg
    539218,
    539272,
    539274,
    539307,
    539481,
    539503,
    539663,
    539729,
    539839,
    539844,
    539901,
    539947,
    540287,
    540320,
    540356,
    540404,
    540559,
    540579,
    540778,
    540798,
    540933,
    540941,
    540967,
    540984,
    541188,
    541222,
    541258,
    541298,
    542568,
    542585,
    542613,
    542659,
    542828,
    542862,
    542912,
    542952,
    543102,
    543146,
    543174,
    543179,
}
local soundsMuted = false

local function setGroupSoundsMuted(on)
    if on == soundsMuted then return end
    local fn = on and MuteSoundFile or UnmuteSoundFile
    if type(fn) ~= "function" then return end
    for i = 1, #GROUP_SOUNDS do
        pcall(fn, GROUP_SOUNDS[i])
    end
    soundsMuted = on
end

-- True when this client can mute a sound file.
function NS.noticeCanMute()
    return type(MuteSoundFile) == "function" and type(UnmuteSoundFile) == "function"
end

-- Mutes while the setting is on and we host, and unmutes otherwise.
function NS.noticeSyncSounds()
    local db = LayerWeaverDB
    setGroupSoundsMuted(type(db) == "table" and db.muteGroupSounds == true and NS.hostIsHosting() == true)
end

-- A mute can outlive the session, so logout and /reload always undo it.
function NS.noticeRestoreSounds()
    setGroupSoundsMuted(false)
end

NS.hostAddHostingListener(function()
    NS.noticeSyncSounds()
end)
