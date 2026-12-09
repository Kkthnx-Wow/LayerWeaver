-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- The string table. Every player-facing string is looked up by its English
-- text, so English needs no file and a missing translation shows English.
-- A translation file fills NS.L only on its own client locale.

local _, NS = ...

local locale = (type(GetLocale) == "function" and GetLocale()) or "enUS"
if type(locale) ~= "string" then locale = "enUS" end
NS.LOCALE = locale

NS.L = setmetatable({}, {
    __index = function(_, key)
        return key
    end,
})

-- The string table when this client runs one of the given locales, else nil.
-- A file then returns early, so other locales cost nothing at load.
function NS.localeFor(...)
    for i = 1, select("#", ...) do
        if select(i, ...) == locale then return NS.L end
    end
    return nil
end
