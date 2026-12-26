-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Every translation must match a key the source still uses and carry the
-- same format specifiers in the same order, or string.format errors in game.

local function readFile(path)
    local f = assert(io.open(path, "rb"))
    local text = f:read("*a")
    f:close()
    return text
end

-- The Lua files the TOC loads, in its order, with forward slashes.
local function tocFiles()
    local files = {}
    for line in string.gmatch(readFile("LayerWeaver.toc"), "[^\r\n]+") do
        local path = string.match(line, "^%s*([^#%s].-%.lua)%s*$")
        if path then files[#files + 1] = (string.gsub(path, "\\", "/")) end
    end
    return files
end

-- Every file but the libraries and the string table may use a key.
local function sourceKeys()
    local keys = {}
    for _, path in ipairs(tocFiles()) do
        if not string.match(path, "^Libs/") and not string.match(path, "^Locales/") then
            for key in string.gmatch(readFile(path), 'L%[%s*"([^"]*)"%s*%]') do
                keys[key] = true
            end
        end
    end
    return keys
end

-- The translation files the TOC loads. Locale.lua builds the table and
-- holds no strings.
local function localeFiles()
    local files = {}
    for _, path in ipairs(tocFiles()) do
        if string.match(path, "^Locales/") and not string.match(path, "/Locale%.lua$") then files[#files + 1] = path end
    end
    return files
end

-- Runs a translation file with a namespace that always answers its locale,
-- and returns what it assigned.
local function loadTranslation(path)
    local out = {}
    local ns = {
        localeFor = function()
            return out
        end,
    }
    local chunk = assert(loadfile(path))
    chunk("LayerWeaver", ns)
    return out
end

local function specifiers(text)
    local list = {}
    for spec in string.gmatch(text, "%%[%-%d%.]*[%a%%]") do
        list[#list + 1] = spec
    end
    return table.concat(list, " ")
end

describe("translations", function()
    local keys = sourceKeys()

    it("finds the source keys", function()
        assert.is_true(keys["Layer %s"])
        assert.is_true(keys["Swap Layer"])
    end)

    it("lists only keys the source uses, with matching specifiers", function()
        for _, path in ipairs(localeFiles()) do
            for key, value in pairs(loadTranslation(path)) do
                if not keys[key] then error(path .. " has a key the source no longer uses: " .. tostring(key)) end
                if type(value) ~= "string" then error(path .. " has a value that is not text: " .. key) end
                if specifiers(key) ~= specifiers(value) then error(path .. " changes the specifiers of: " .. key) end
            end
        end
    end)

    it("uses no dash or typographic quote a chat line should not carry", function()
        -- UTF-8 em dash, en dash, curly quotes, guillemets and the ellipsis.
        local banned = { "\226\128\148", "\226\128\147", "\226\128\156", "\226\128\157", "\226\128\152", "\226\128\153", "\194\171", "\194\187", "\226\128\166" }
        for _, path in ipairs(localeFiles()) do
            for _, value in pairs(loadTranslation(path)) do
                for _, mark in ipairs(banned) do
                    if string.find(value, mark, 1, true) then error(path .. " uses a banned mark in: " .. value) end
                end
            end
        end
    end)

    it("defines no key twice, since the later line would win unseen", function()
        for _, locale in ipairs({ "deDE", "esES", "frFR", "itIT", "koKR", "ptBR", "ruRU", "zhCN", "zhTW" }) do
            local seen = {}
            for line in io.lines("Locales/" .. locale .. ".lua") do
                local key = string.match(line, '^L%[(".-")%]')
                if key then
                    assert.is_nil(seen[key], locale .. " " .. key)
                    seen[key] = true
                end
            end
        end
    end)
end)
