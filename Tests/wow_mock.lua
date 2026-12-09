-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- A small fake client that loads Core/Util.lua, so helpers run without the game.

local toc = tonumber(os.getenv("TOC") or "11509")
local NS = {}
local playerName, playerRealm = "Bram", "Area 52"
local secretValue

function GetBuildInfo()
    return "1.15.9", "test", nil, toc
end

function GetNormalizedRealmName()
    return "Area 52"
end

function GetRealmName()
    return "Area 52"
end

function GetLocale()
    return "enUS"
end

function issecretvalue(value)
    return secretValue ~= nil and value == secretValue
end

function GetTime()
    return 1000
end

function date()
    return "00:00:00"
end

function GetServerTime()
    return 1735800000
end

function UnitName(unit)
    if unit ~= "player" then return nil end
    if toc >= 16000 then return playerName end
    return playerName, playerRealm
end

function UnitFactionGroup()
    return "Horde"
end

function GetRealZoneText()
    return "The Barrens"
end

function GetLootMethod()
    return "group"
end

Enum = { UIMapType = { World = 1, Continent = 2, Zone = 3, Dungeon = 4 } }

local maps = {
    [1] = { mapType = 2, name = "Kalimdor", parentMapID = 0 },
    [42] = { mapType = 3, name = "The Barrens", parentMapID = 1 },
    [99] = { mapType = 4, name = "Wailing Caverns", parentMapID = 42 },
}

C_Map = {
    GetBestMapForUnit = function()
        return 99
    end,
    GetMapInfo = function(id)
        return maps[id]
    end,
    GetMapWorldSize = function()
        return 1000, 800
    end,
}

-- Splits on a one-character delimiter and keeps empty fields, like the game.
function strsplit(delim, str)
    local out, start = {}, 1
    while true do
        local at = string.find(str, delim, start, true)
        if not at then break end
        out[#out + 1] = string.sub(str, start, at - 1)
        start = at + 1
    end
    out[#out + 1] = string.sub(str, start)
    return unpack(out)
end

C_Timer = {
    After = function(_, fn)
        return fn
    end,
}

assert(loadfile("Locales/Locale.lua"))("LayerWeaver", NS)
local chunk = assert(loadfile("Core/Util.lua"))
chunk("LayerWeaver", NS)
assert(loadfile("Core/Settings.lua"))("LayerWeaver", NS)

function NS.setPlayerName(name, realm)
    playerName, playerRealm = name, realm or playerRealm
end

function NS.setSecret(value)
    secretValue = value
end

return NS
