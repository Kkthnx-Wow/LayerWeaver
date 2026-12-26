-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The zone move cap. The game allows CAP_TOTAL moves per zone per hour, kept
-- here as wall-clock timestamps per zone name.

local _, NS = ...

local CAP_MOVES = NS.CAP_TOTAL
local CAP_WINDOW = 3600

-- cap[zoneName] = time() stamps of the moves in that zone
local cap = {}

local function capKey()
    return NS.playerZoneName() or "?"
end

local function pruneCapList(list, now)
    local write = 0
    for i = 1, #list do
        local t = list[i]
        if type(t) == "number" and now - t < CAP_WINDOW then
            write = write + 1
            list[write] = t
        end
    end
    for i = write + 1, #list do
        list[i] = nil
    end
    return write
end

-- Counts one confirmed move, in this zone and now unless told otherwise.
function NS.capRecord(zone, at)
    local key = zone or capKey()
    local now = at or time()
    local list = cap[key]
    if not list then
        list = {}
        cap[key] = list
    else
        pruneCapList(list, now)
    end
    list[#list + 1] = now
    NS.log("capMove", key, #list .. " of " .. CAP_MOVES)
end

-- Moves left in this zone, and the seconds until one frees up when none are.
function NS.capStatus()
    local key = capKey()
    local list = cap[key]
    if not list or #list == 0 then return CAP_MOVES, nil end
    local now = time()
    -- Nothing expired while the oldest move is still inside the window.
    if now - list[1] >= CAP_WINDOW then
        if pruneCapList(list, now) == 0 then
            cap[key] = nil
            return CAP_MOVES, nil
        end
    end
    local remaining = math.max(0, CAP_MOVES - #list)
    local resetIn
    -- With extra stamps stored, a slot frees when the cap's own oldest expires.
    if remaining <= 0 then resetIn = CAP_WINDOW - (now - list[#list - CAP_MOVES + 1]) end
    return remaining, resetIn
end

function NS.capAtLimit()
    local remaining = NS.capStatus()
    return remaining <= 0
end

function NS.capZoneName()
    return capKey()
end

-- Saved data is untrusted. Keep only zone names with stamps from the last
-- hour, so zones left long ago drop out of the file.
function NS.capLoad(db)
    if type(db.cap) ~= "table" then return end
    local now = time()
    local kept = {}
    for zone, list in pairs(db.cap) do
        if type(zone) == "string" and type(list) == "table" then
            local moves = {}
            for i = 1, #list do
                local t = list[i]
                if type(t) == "number" and t <= now and now - t < CAP_WINDOW then moves[#moves + 1] = t end
            end
            if #moves > 0 then kept[zone] = moves end
        end
    end
    cap = kept
end

function NS.capSave(db)
    db.cap = cap
end
