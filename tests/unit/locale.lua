---@diagnostic disable: undefined-global
-- Locale keys built at runtime from the names of layer fields and of shapes' values,
-- steps and options: each exists, and a tooltip does unless gui/tooltip.lua lists it.
--   lua5.4 tests/unit/locale.lua
local helpers = dofile((arg[0]:match("^(.*)/tests/unit/") or ".") .. "/tests/unit/helpers.lua")
local registry = require("scripts.layers.registry")
local definitions = require("scripts.curve.definitions")
local tooltip = require("scripts.gui.tooltip")

local failures, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; print("FAIL: " .. msg) end
end

local locale, section = {}, nil
for line in io.lines(helpers.repo .. "/locale/en/Bezierio.cfg") do
    local header, key = line:match("^%[(.+)%]$"), line:match("^([^;=]+)=")
    if header then
        section = {}
        locale[header] = section
    elseif key then
        section[key] = true
    end
end

local function has(name, key) check(locale[name][key], name .. "." .. key .. " is missing") end
local used = {}
--- A caption, and a tooltip or a place in the list of those without.
local function described(captions, tooltips, key)
    has(captions, key)
    used[tooltips .. "." .. key] = true
    check((locale[tooltips][key] or false) ~= (tooltip.NONE[tooltips][key] or false),
        tooltips .. "." .. key .. ": in the locale or in tooltip.NONE, not both")
end

local function field_keys(field)
    local key = field.name:gsub("_", "-")
    described(field.widget == "checkbox" and "checkbox" or "slider-caption", "tooltip", key)
    if field.disabled_by then has("tooltip", "disabled-by-" .. field.disabled_by:gsub("_", "-")) end
    if field.disabled_by_preset then has("tooltip", "disabled-by-" .. field.disabled_by_preset:gsub("_", "-")) end
    for _, option in ipairs(field.options or {}) do has(field.label_prefix, option) end
end
field_keys(registry.offset_field)
for _, def in pairs(registry.types) do
    for _, field in ipairs(def.fields) do field_keys(field) end
end

for _, defs in pairs(definitions.DEFINITIONS) do
    for _, def in ipairs(defs) do
        has("bezierio-definition", def.name)
        for _, param in ipairs(def.params) do described("bezierio-param", "bezierio-param-description", param.name) end
        for _, step in ipairs(def.steps) do
            has("bezierio-step", def.name .. "-" .. step.name)
            has("bezierio-param-short", step.name)
        end
    end
end
for _, options in pairs(definitions.OPTIONS) do
    for _, option in ipairs(options) do
        if not option.header then described("bezierio-option", "bezierio-option-description", option.name) end
        for _, choice in ipairs(option.choices or {}) do has("bezierio-option-choice", choice) end
    end
end

for name, keys in pairs(tooltip.NONE) do
    for key in pairs(keys) do check(used[name .. "." .. key], "tooltip.NONE: nothing is called " .. name .. "." .. key) end
end

print(string.format("%d/%d locale checks passed", checks - failures, checks))
os.exit(failures == 0 and 0 or 1)
