--- The curve section's definition tabs as data: which tab a shape kind is defined
--- in, and each tab's own values (curve.definitions[kind]). A tab is built step by
--- step (definitions.lua steps) and keeps whatever was entered even when it makes
--- no shape; the kind's handles are derived from the active tab (none while it
--- makes no shape, so nothing is drawn). A tab with no values yet is filled from
--- the handles (a save or a string from before the tabs). The spline has no tabs.
---
--- curve.definitions[kind] = {
---   tab = <definition name> | nil (the kind's first),
---   values = { [definition name] = { [param or hidden name] = value } },
--- }
--- Plain functions on data (no game API). Doesn't require curve.lua (it requires this).
local vect = require("scripts.vector_math")
local shapes = require("scripts.curve.shapes")
local definitions = require("scripts.curve.definitions")

local lib = {}

-- Helpers -----------------------------------------------------------------------

--- @param p Vector
--- @return Vector
local function rounded(p)
    return { x = vect.scalar.round(p.x, 2), y = vect.scalar.round(p.y, 2) }
end

--- @param curve Curve
--- @return Vector[]
local function handles(curve)
    curve.handles = curve.handles or {}
    curve.handles[curve.kind] = curve.handles[curve.kind] or {}
    return curve.handles[curve.kind]
end

--- @param curve Curve
--- @return table  # the kind's options, defaults filled in
local function options(curve)
    return definitions.options(curve.kind, curve.options and curve.options[curve.kind])
end

--- @param curve Curve
--- @param create boolean|nil
--- @return table|nil
local function entry(curve, create)
    local e = curve.definitions and curve.definitions[curve.kind]
    if not e and create then
        curve.definitions = curve.definitions or {}
        e = { values = {} }
        curve.definitions[curve.kind] = e
    end
    return e
end

--- Drop an entry that holds nothing.
--- @param curve Curve
local function tidy(curve)
    local e = entry(curve)
    if e and not e.tab and next(e.values) == nil then curve.definitions[curve.kind] = nil end
    if curve.definitions and next(curve.definitions) == nil then curve.definitions = nil end
end

--- @param def table
--- @param name string
--- @return table|nil
local function param(def, name)
    for _, p in ipairs(def.params) do
        if p.name == name then return p end
    end
    return nil
end

--- @param v table
--- @param step table
--- @return boolean
local function is_set(v, step)
    for _, name in ipairs(step.sets) do
        if v[name] == nil then return false end
    end
    return true
end

--- The values with the hidden ones' fallbacks filled in (a copy, not stored).
--- @param def table
--- @param v table
--- @return table
local function with_hidden(def, v)
    local out = {}
    for k, x in pairs(v) do out[k] = x end
    for k, x in pairs(def.hidden or {}) do
        if out[k] == nil then out[k] = x end
    end
    return out
end

--- A value for a param, checked: a point finite, a number in [lo, hi] (nil: refused).
--- @param p table
--- @param value any
--- @return any
local function checked(p, value)
    if p.widget == "point" then
        if type(value) ~= "table" then return nil end
        local x, y = tonumber(value.x), tonumber(value.y)
        if not (x and y and math.abs(x) < 1e7 and math.abs(y) < 1e7) then return nil end
        return rounded({ x = x, y = y })
    end
    if type(value) ~= "number" or value ~= value then return nil end
    return math.max(p.lo, math.min(p.hi, value))
end

--- Store an option's value (definitions.check_option'd).
--- @param curve Curve
--- @param name string
--- @param kept any
local function store_option(curve, name, kept)
    curve.options = curve.options or {}
    local own = curve.options[curve.kind] or {}
    own[name] = kept
    curve.options[curve.kind] = next(own) and own or nil
    if next(curve.options) == nil then curve.options = nil end
end

-- Reading -----------------------------------------------------------------------

--- The values a tab reads from handles that make a shape (nil: they don't).
--- @param curve Curve
--- @param def Definition
--- @return table|nil
local function from_handles(curve, def)
    local h, o = handles(curve), options(curve)
    if #h == 0 or not shapes.describe(curve.kind, h, o) then return nil end
    local values = def.from_handles(h, o)
    for k, x in pairs(values) do
        if type(x) == "table" then values[k] = rounded(x) end
    end
    return values
end

--- The active tab's definition: the one chosen, else the kind's first (nil: the
--- spline, which has none).
--- @param curve Curve
--- @return Definition|nil
function lib.active(curve)
    local e = entry(curve)
    local list = definitions.DEFINITIONS[curve.kind]
    return list and (definitions.get(curve.kind, e and e.tab) or list[1])
end

--- The active tab's values (stored; settings at their start values; a tab with
--- none yet: from the handles). The spline: {}.
--- @param curve Curve
--- @return table
function lib.values(curve)
    local def = lib.active(curve)
    if not def then return {} end
    local e = entry(curve, true) --[[@as table]]
    local v = e.values[def.name]
    if not v then
        v = from_handles(curve, def) or {}
        e.values[def.name] = v
    end
    for _, p in ipairs(def.params) do
        if p.start ~= nil and v[p.name] == nil then v[p.name] = p.start end
    end
    return v
end

--- The first step not set yet (nil: all set, or the spline).
--- @param curve Curve
--- @return integer|nil
function lib.next_step(curve)
    local def = lib.active(curve)
    if not def then return nil end
    local v = lib.values(curve)
    for i, step in ipairs(def.steps) do
        if not is_set(v, step) then return i end
    end
    return nil
end

--- The handles the active tab makes, or nil and why not ("missing": a step not set;
--- else a bezierio-no-shape key), and the options the shape sets (the arc's
--- direction from its bulge).
--- @param curve Curve
--- @return Vector[]|nil handles, string|nil reason, table|nil options
function lib.status(curve)
    local def = lib.active(curve)
    if not def then return nil, nil end
    if lib.next_step(curve) then return nil, "missing" end
    local o = options(curve)
    local h, extra = def.to_handles(with_hidden(def, lib.values(curve)), o)
    if not h then return nil, extra or "none" end
    if type(extra) == "table" then
        for k, x in pairs(extra) do o[k] = x end
    end
    if not shapes.describe(curve.kind, h, o) then return nil, "none" end
    return h, nil, type(extra) == "table" and extra or nil
end

-- Changing ----------------------------------------------------------------------

--- The kind's handles from the active tab (none while it makes no shape).
--- @param curve Curve
function lib.refresh(curve)
    if not lib.active(curve) then return end
    local h, _, extra = lib.status(curve)
    for k, x in pairs(extra or {}) do
        local ok, kept = definitions.check_option(curve.kind, k, x)
        if ok then store_option(curve, k, kept) end
    end
    local list = handles(curve)
    for i = #list, 1, -1 do list[i] = nil end
    for i, p in ipairs(h or {}) do list[i] = rounded(p) end
end

--- Set a value typed or slid (a point {x, y}, a number kept in the param's
--- [lo, hi]). False: no such param, or not a value.
--- @param curve Curve
--- @param name string
--- @param value any
--- @return boolean
function lib.set(curve, name, value)
    local def = lib.active(curve)
    local p = def and param(def, name)
    value = p and checked(p, value)
    if value == nil then return false end
    local v = lib.values(curve)
    local old = v[name]
    v[name] = value
    if def.changed then def.changed(v, name, old, options(curve)) end
    lib.refresh(curve)
    return true
end

--- Set a step by a click (its gesture). False: ignored (no such step, the point
--- it measures from not set, or no value puts the shape through the click).
--- @param curve Curve
--- @param i integer
--- @param position Vector
--- @return boolean
function lib.click(curve, i, position)
    local def = lib.active(curve)
    local step = def and def.steps[i]
    if not (def and step) then return false end
    local v = lib.values(curve)
    if step.ref and v[step.ref] == nil then return false end
    local p = rounded(position)
    local changes
    if step.click then
        changes = step.click(with_hidden(def, v), p, options(curve))
    else
        changes = { [step.sets[1]] = p }
    end
    if not changes then return false end
    local o = options(curve)
    for k, x in pairs(changes) do
        local old = v[k]
        v[k] = type(x) == "table" and rounded(x) or x
        if def.changed then def.changed(v, k, old, o) end
    end
    lib.refresh(curve)
    return true
end

--- Unset a step: the hint asks for it again, and there is no shape until it is set.
--- @param curve Curve
--- @param i integer
function lib.unset(curve, i)
    local def = lib.active(curve)
    local step = def and def.steps[i]
    if not step then return end
    local v = lib.values(curve)
    for _, name in ipairs(step.sets) do v[name] = nil end
    lib.refresh(curve)
end

--- Change tab (a definition's name). With `carry`, a tab switched to while there
--- is a shape is filled from it; otherwise it keeps its own values.
--- @param curve Curve
--- @param name string
--- @param carry boolean
function lib.switch(curve, name, carry)
    local def = definitions.get(curve.kind, name)
    if not def then return end
    lib.values(curve) -- (the tab left keeps what it has)
    local e = entry(curve, true) --[[@as table]]
    local values = carry and from_handles(curve, def)
    if values then
        e.values[def.name] = values
    else
        -- (nothing carried: its own, and none is none, not the handles)
        e.values[def.name] = e.values[def.name] or {}
    end
    e.tab = def.name
    lib.refresh(curve)
    tidy(curve)
end

--- Move the active tab's points. False for the spline: the caller moves its points.
--- @param curve Curve
--- @param dx number
--- @param dy number
--- @return boolean
function lib.translate(curve, dx, dy)
    local def = lib.active(curve)
    if not def then return false end
    local v = lib.values(curve)
    for _, p in ipairs(def.params) do
        local at = p.widget == "point" and v[p.name]
        if at then v[p.name] = rounded({ x = at.x + dx, y = at.y + dy }) end
    end
    lib.refresh(curve)
    return true
end

--- Handles edited directly (an import, a test): the active tab refills from them.
--- @param curve Curve
function lib.forget(curve)
    local e, def = entry(curve), lib.active(curve)
    if e and def then e.values[def.name] = nil end
    tidy(curve)
end

--- Empty the active tab (its settings back to their start values).
--- @param curve Curve
function lib.clear(curve)
    local def = lib.active(curve)
    if not def then return end
    -- (empty, not missing: a missing tab would be filled from the handles)
    entry(curve, true).values[def.name] = {}
    lib.refresh(curve)
end

--- Set an option (checked); the active tab may follow it (the Chord tab's bulge
--- takes its sign from the direction). False: not an option, or not a value for it.
--- @param curve Curve
--- @param name string
--- @param value any
--- @return boolean
function lib.set_option(curve, name, value)
    local ok, kept = definitions.check_option(curve.kind, name, value)
    if not ok then return false end
    store_option(curve, name, kept)
    local def = lib.active(curve)
    if def then
        if def.on_option then def.on_option(lib.values(curve), name, value) end
        lib.refresh(curve)
    end
    return true
end

-- Markers -----------------------------------------------------------------------

--- Where each step is on the map, by step index: a point step's point, else the
--- handle the step lands on (while there is a shape), and the point it's measured
--- from.
--- @param curve Curve
--- @return table<integer, {at: Vector, from: Vector|nil}>
function lib.markers(curve)
    local def = lib.active(curve)
    if not def then return {} end
    local v = with_hidden(def, lib.values(curve))
    local h = handles(curve)
    local out = {}
    for i, step in ipairs(def.steps) do
        local at
        if param(def, step.sets[1]).widget == "point" then
            at = v[step.sets[1]]
        elseif step.marker and #h > 0 then
            local n = step.marker
            if type(n) == "function" then n = n(v) end
            at = h[n]
        end
        if at then out[i] = { at = at, from = step.ref and v[step.ref] or nil } end
    end
    return out
end

--- The step whose marker is nearest `position`, within `radius`.
--- @param curve Curve
--- @param position Vector
--- @param radius number
--- @return integer|nil
function lib.near(curve, position, radius)
    local best, best_d = nil, radius
    for i, m in pairs(lib.markers(curve)) do
        local d = math.sqrt((m.at.x - position.x) ^ 2 + (m.at.y - position.y) ^ 2)
        if d <= best_d then best, best_d = i, d end
    end
    return best
end

-- Export ------------------------------------------------------------------------

--- The kind's tab and values for an export string (nil: nothing chosen or entered).
--- @param curve Curve
--- @return table|nil
function lib.to_data(curve)
    local e = entry(curve)
    if not e or (not e.tab and next(e.values) == nil) then return nil end
    local values = {}
    for tab, v in pairs(e.values) do
        values[tab] = {}
        for k, x in pairs(v) do values[tab][k] = type(x) == "table" and { x = x.x, y = x.y } or x end
    end
    return { tab = e.tab, values = values }
end

--- Import the kind's tab and values: what isn't known, or isn't a value for it, is
--- left out (an unknown tab: the first). Without them (an older string): the
--- first tab, filled from the handles. The handles are derived again.
--- @param curve Curve
--- @param given any
function lib.apply_data(curve, given)
    if curve.definitions then curve.definitions[curve.kind] = nil end
    if type(given) == "table" then
        local e = entry(curve, true) --[[@as table]]
        local values = type(given.values) == "table" and given.values or {}
        for _, def in ipairs(definitions.DEFINITIONS[curve.kind] or {}) do
            local v = type(values[def.name]) == "table" and values[def.name] or nil
            if v then
                local kept = {}
                for _, p in ipairs(def.params) do kept[p.name] = checked(p, v[p.name]) end
                for k, fallback in pairs(def.hidden or {}) do
                    local x = v[k]
                    if type(x) == "number" and type(fallback) == "number" and x == x then
                        -- (a side or turn is a sign; an angle in degrees)
                        if math.abs(fallback) == 1 then x = x < 0 and -1 or 1 else x = math.max(-360, math.min(360, x)) end
                        kept[k] = x
                    elseif type(x) == "boolean" and type(fallback) == "boolean" then
                        kept[k] = x
                    end
                end
                e.values[def.name] = kept
            end
        end
        e.tab = definitions.get(curve.kind, given.tab) and given.tab or nil
    end
    lib.refresh(curve)
    tidy(curve)
end

return lib
