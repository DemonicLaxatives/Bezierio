---@diagnostic disable: undefined-global
-- Export strings (scripts/export_string.lua): plain JSON indented to read.
--   lua5.4 tests/unit/export_string.lua
dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local export_string = require("scripts.export_string")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

--- The JSON without whitespace outside strings (what pretty must keep).
local function squeeze(s)
    local out, i = {}, 1
    while i <= #s do
        local c = s:sub(i, i)
        if c == '"' then
            local j = i + 1
            while s:sub(j, j) ~= '"' do j = j + (s:sub(j, j) == "\\" and 2 or 1) end
            out[#out + 1] = s:sub(i, j)
            i = j + 1
        else
            if not c:match("%s") then out[#out + 1] = c end
            i = i + 1
        end
    end
    return table.concat(out)
end

local pretty = export_string.pretty

check(pretty('{"a":1,"b":[1,2]}') == '{\n  "a": 1,\n  "b": [1, 2]\n}', "nested: indented, short list inline")
check(pretty('{"x":1.5,"y":-2e-3}') == '{"x": 1.5, "y": -2e-3}', "flat object on one line, numbers as written")
check(pretty('[]') == '[]' and pretty('{}') == '{}' and pretty('{"a":[],"b":{}}') == '{\n  "a": [],\n  "b": {}\n}', "empty containers")
check(pretty('"a b"') == '"a b"' and pretty('true') == 'true', "plain values")

local tricky = '{"name":"a, \\"b\\": [c] {d}","nil":null,"t":true}'
local out = pretty(tricky)
check(squeeze(out) == tricky and out:find('"a, \\"b\\": [c] {d}"', 1, true), "strings with quotes, commas and brackets kept")

local points = {}
for k = 1, 10 do points[k] = '{"x":' .. k .. ',"y":' .. -k .. '}' end
local curve = '{"format":"bezierio-curve","version":1,"points":[' .. table.concat(points, ",") .. '],"closed":false}'
out = pretty(curve)
check(squeeze(out) == curve, "curve: same JSON")
check(out:find('\n    {"x": 3, "y": -3},\n', 1, true) ~= nil, "a point per line")
for line in out:gmatch("[^\n]+") do
    check(#line <= export_string.INLINE_WIDTH or line:find("^%s*[^%s]+: \"") or not line:find("[{%[].*[}%]]"),
        "inline line within the width: " .. line)
end

-- at the width exactly: the comma after an item counts
local w = export_string.INLINE_WIDTH
local fill = string.rep("a", w - #'  {"k": ""},')
out = pretty('[{"k":"' .. fill .. '"},{"k":"' .. fill .. 'b"},{"k":"' .. fill .. '"}]')
local lines = {}
for line in out:gmatch("[^\n]+") do lines[#lines + 1] = line end
check(#lines[2] == w and lines[2]:sub(-1) == "," and lines[3] == "  {" and lines[#lines - 1] == '  {"k": "' .. fill .. '"}',
    "an item just fitting stays inline, one a character over doesn't, the last one may use the comma's place")

local long = '[' .. string.rep('"abcdefghij",', 9) .. '"z"]'
out = pretty(long)
check(squeeze(out) == long and select(2, out:gsub("\n", "")) == 11, "a long flat list: one value per line")

for _, bad in ipairs({ "", "not json", '{"a":1', '{"a" 1}', '[1,]x', '{"a":1} 2', '"open' }) do
    check(pretty(bad) == bad, "not JSON comes back as it was: " .. bad)
end

print(string.format("%d/%d export string checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
