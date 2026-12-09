-- LayerWeaver
-- Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
--
-- Dependency-free runner for the same describe/it specs used by busted.
-- Run it as lua5.1 Tests/run.lua [spec.lua ...]

local rawassert = assert
local failures, checks = 0, 0
local stack = {}
-- before_each and after_each hooks, one list per open describe.
local befores, afters = {}, {}

local function fail(message)
    error(message, 2)
end

local function same(a, b, seen)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    seen = seen or {}
    if seen[a] == b then return true end
    seen[a] = b
    for k, v in pairs(a) do
        if not same(v, b[k], seen) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

local function contains(text, needle)
    return type(text) == "string" and string.find(text, needle, 1, true) ~= nil
end

local assertlib = {}
assertlib.are = {}
assertlib.are.equal = function(expected, actual)
    if expected ~= actual then fail(("expected %s, got %s"):format(tostring(expected), tostring(actual))) end
end
assertlib.are_not = {}
assertlib.are_not.equal = function(expected, actual)
    if expected == actual then fail(("expected values to differ: %s"):format(tostring(expected))) end
end
assertlib.are.same = function(expected, actual)
    if not same(expected, actual) then fail("tables differ") end
end
assertlib.is_true = function(value)
    if value ~= true then fail("expected true, got " .. tostring(value)) end
end
assertlib.is_false = function(value)
    if value ~= false then fail("expected false, got " .. tostring(value)) end
end
assertlib.is_nil = function(value)
    if value ~= nil then fail("expected nil, got " .. tostring(value)) end
end
assertlib.is_truthy = function(value)
    if not value then fail("expected a truthy value, got " .. tostring(value)) end
end
assertlib.is_not_nil = function(value)
    if value == nil then fail("expected a value, got nil") end
end
assertlib.has_error = function(fn, needle)
    local ok, err = pcall(fn)
    if ok then fail("expected an error") end
    if needle and not contains(err, needle) then fail(("error did not contain %q: %s"):format(tostring(needle), tostring(err))) end
end
setmetatable(assertlib, {
    __call = function(_, value, message)
        if not value then fail(message or "assertion failed") end
        return value
    end,
})

_G.assert = assertlib
_G.describe = function(name, fn)
    local depth = #stack + 1
    stack[depth] = name
    befores[depth], afters[depth] = {}, {}
    fn()
    stack[depth], befores[depth], afters[depth] = nil, nil, nil
end
_G.before_each = function(fn)
    local list = befores[#stack]
    list[#list + 1] = fn
end
_G.after_each = function(fn)
    local list = afters[#stack]
    list[#list + 1] = fn
end
local function runHooks(lists, from, to, step)
    for depth = from, to, step do
        for _, hook in ipairs(lists[depth]) do
            hook()
        end
    end
end
_G.it = function(name, fn)
    checks = checks + 1
    local label = table.concat(stack, " / ") .. " / " .. name
    local ok, err = pcall(function()
        runHooks(befores, 1, #stack, 1)
        local okBody, errBody = pcall(fn)
        runHooks(afters, #stack, 1, -1)
        if not okBody then error(errBody, 0) end
    end)
    if not ok then
        failures = failures + 1
        io.write("FAIL ", label, "\n  ", tostring(err), "\n")
    else
        io.write("ok   ", label, "\n")
    end
end

local files = arg
if #files == 0 then files = { "Tests/spec/util_spec.lua" } end
for _, file in ipairs(files) do
    local chunk = rawassert(loadfile(file))
    chunk()
end

_G.assert = rawassert
io.write(("%d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
