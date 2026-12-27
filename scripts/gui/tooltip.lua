--- Tooltips of settings whose GUI is built from their names (layer fields, a shape's
--- values and options): most have one; those whose caption says it all are listed here.
local lib = {}

--- @param ... string
--- @return table<string, true>
local function set(...)
    local out = {}
    for _, key in ipairs({ ... }) do out[key] = true end
    return out
end

--- Locale section -> the keys it doesn't have (checked by tests/unit/locale.lua).
--- @type table<string, table<string, true>>
lib.NONE = {
    ["tooltip"] = set(
        "red-wire", "green-wire", "pattern", "density", "spacing", "direction-of-travel", "elevated",
        "auto-targeting", "ammo-count", "color", "color-red", "color-green", "color-blue", "cyclic-colormap",
        "stretched-colormap", "lines", "flow", "pumps", "pump", "pump-spacing"),
    ["bezierio-param-description"] = set(
        "center", "radius", "focus-1", "focus-2", "chord-start", "chord-end", "width", "height",
        "corner-radius", "corner-1", "corner-2", "sides", "side-length", "inner-radius", "outer-radius",
        "turns", "wave-start", "wave-end", "length", "half-waves"),
    ["bezierio-option-description"] = set("counterclockwise"),
}

--- @param section string
--- @param key string
--- @return LocalisedString|nil
function lib.of(section, key)
    if lib.NONE[section][key] then return nil end
    return { section .. "." .. key }
end

return lib
