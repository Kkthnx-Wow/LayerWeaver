-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The state colors every LayerWeaver view shares, and their chat markup. The
-- windows themselves wear Blizzard's templates and bring no paint of their own.

local _, NS = ...

-- Views keep references to these tables.
local COL = {
    accent = { r = 0.494, g = 0.812, b = 1.0 },
    title = { r = 0.494, g = 0.812, b = 1.0 },
    text = { r = 1, g = 1, b = 1 },
    gold = { r = 1, g = 0.82, b = 0 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    ok = { r = 0.38, g = 0.84, b = 0.50 },
    warn = { r = 1, g = 0.71, b = 0.28 },
    danger = { r = 0.95, g = 0.38, b = 0.38 },
    info = { r = 0.68, g = 0.78, b = 0.92 },
    off = { r = 0.565, g = 0.565, b = 0.565 }, -- an OFF switch in chat markup
}
NS.themeColors = COL

-- Chat markup for a palette color, built once per color table.
local hexOf = {}
local function hex(col)
    local h = hexOf[col]
    if not h then
        h = string.format("|cff%02x%02x%02x", math.floor(col.r * 255 + 0.5), math.floor(col.g * 255 + 0.5), math.floor(col.b * 255 + 0.5))
        hexOf[col] = h
    end
    return h
end

function NS.themePaint(text, col)
    return hex(col) .. text .. "|r"
end

local ON_TEXT, OFF_TEXT
function NS.themeOnOff(on)
    if not ON_TEXT then
        ON_TEXT, OFF_TEXT = NS.themePaint(NS.L["ON"], COL.ok), NS.themePaint(NS.L["OFF"], COL.off)
    end
    return on and ON_TEXT or OFF_TEXT
end

-- The zone cap turns amber at three moves left and red at none. Above that
-- it takes the caller's color, or green.
local CAP_WARN = 3
function NS.themeCapColor(remaining, normal)
    if remaining <= 0 then return COL.danger end
    if remaining <= CAP_WARN then return COL.warn end
    return normal or COL.ok
end
