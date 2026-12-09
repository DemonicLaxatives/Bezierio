--- Curve data and sampling.
---
--- A curve is plain data. Its `kind` is either "catmull_rom", a centripetal
--- Catmull-Rom spline through an ordered list of control points (optionally a
--- closed loop), or a shape (circle, ellipse, arc, rectangle, polygon, spiral,
--- wave; see shapes.lua) defined by a few handles, or "freehand", a spline through
--- the points of a stroke drawn with the pencil (kept in handles.freehand, not
--- editable one by one). Each kind keeps its own points,
--- so switching kinds loses nothing; the editing functions below work on the
--- active kind's points.
--- Everything downstream only sees sample points.
local vect = require("scripts.vector_math")
local catmull_rom = require("scripts.curve.catmull_rom")
local shapes = require("scripts.curve.shapes")
local definitions = require("scripts.curve.definitions")
local tabs = require("scripts.curve.tabs")

local lib = {}

--- Curve kinds, in menu order (locale: bezierio-curve-kind.<kind>).
lib.KINDS = { "catmull_rom", "circle", "ellipse", "arc", "rectangle", "polygon", "spiral", "wave", "freehand" }

--- @alias CurveKind "catmull_rom"|"circle"|"ellipse"|"arc"|"rectangle"|"polygon"|"spiral"|"wave"|"freehand"

--- @class Curve
--- @field kind CurveKind
--- @field points Vector[]   # spline control points, in order
--- @field closed boolean    # spline: loop back from the last point to the first (needs 3+ points; freehand's is options.freehand.closed)
--- @field handles table<string, Vector[]>  # shape kind -> its handles
--- @field reversed table<string, boolean>  # kind -> travel the other way (layers swap sides)
--- @field options table<string, table>|nil  # kind -> what its handles don't hold (definitions.OPTIONS; missing: defaults)
--- @field definitions table<string, table>|nil  # kind -> its definition tab and each tab's values (curve/tabs.lua; none: Points)

--- @return Curve
function lib.new()
    return { kind = "catmull_rom", points = {}, closed = false, handles = { circle = {}, ellipse = {}, arc = {} }, reversed = {} }
end

--- Sampled as a Catmull-Rom spline through its points: the spline, or freehand.
--- @param curve Curve
--- @return boolean
function lib.is_spline(curve)
    return shapes.HANDLES[curve.kind] == nil
end

--- The points being edited: the spline's control points, or the shape's handles.
--- @param curve Curve
--- @return Vector[]
function lib.active(curve)
    if curve.kind == "catmull_rom" then return curve.points end
    curve.handles = curve.handles or {}
    local list = curve.handles[curve.kind]
    if not list then
        list = {}
        curve.handles[curve.kind] = list
    end
    return list
end

--- The active kind's options, defaults filled in (curve/definitions.lua OPTIONS).
--- @param curve Curve
--- @return table
function lib.options(curve)
    return definitions.options(curve.kind, curve.options and curve.options[curve.kind])
end

--- Set one of the active kind's options; false when it isn't one, or the value
--- doesn't fit it.
--- @param curve Curve
--- @param name string
--- @param value any
--- @return boolean
function lib.set_option(curve, name, value)
    return tabs.set_option(curve, name, value)
end

--- @param point Vector
--- @return Vector
local function rounded(point)
    return { x = vect.scalar.round(point.x, 2), y = vect.scalar.round(point.y, 2) }
end

-- The spline's point editing (a shape is edited through its tabs: curve/tabs.lua).

--- Add a point at the end. Coordinates are rounded to 0.01.
--- @param curve Curve
--- @param point Vector
--- @return integer index
function lib.append(curve, point)
    local list = lib.active(curve)
    table.insert(list, rounded(point))
    return #list
end

--- Move an existing point.
--- @param curve Curve
--- @param idx integer
--- @param point Vector
function lib.set_point(curve, idx, point)
    local list = lib.active(curve)
    if list[idx] then list[idx] = rounded(point) end
end

--- Whether moving the first point moves the whole curve (a shape's centre).
--- @param curve Curve
--- @return boolean
function lib.moves_whole(curve)
    return shapes.moves_whole(curve.kind)
end

--- Move every point of the active kind.
--- @param curve Curve
--- @param dx number
--- @param dy number
function lib.translate(curve, dx, dy)
    -- (a definition's tab moves its own points; the handles follow)
    if tabs.translate(curve, dx, dy) then return end
    local list = lib.active(curve)
    for i, p in ipairs(list) do list[i] = rounded({ x = p.x + dx, y = p.y + dy }) end
end

--- The point a move puts where you click: a shape's centre, or the middle of the
--- points (their bounding box) for a spline or a shape without one.
--- @param curve Curve
--- @return Vector|nil
function lib.center(curve)
    local list = lib.active(curve)
    if #list == 0 then return nil end
    if lib.moves_whole(curve) then return { x = list[1].x, y = list[1].y } end
    local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(list) do
        x1, y1 = math.min(x1, p.x), math.min(y1, p.y)
        x2, y2 = math.max(x2, p.x), math.max(y2, p.y)
    end
    return { x = (x1 + x2) / 2, y = (y1 + y2) / 2 }
end

--- Move the curve so that its centre (see lib.center) lands on `position`.
--- @param curve Curve
--- @param position Vector
function lib.move_to(curve, position)
    local c = lib.center(curve)
    if c then lib.translate(curve, position.x - c.x, position.y - c.y) end
end

--- Remove a point; later points move up one place.
--- @param curve Curve
--- @param idx integer
function lib.remove(curve, idx)
    local list = lib.active(curve)
    if list[idx] then table.remove(list, idx) end
end

--- Insert a spline point so that it gets index `idx` (#points + 1 appends).
--- @param curve Curve
--- @param idx integer
--- @param point Vector
--- @return integer index
function lib.insert(curve, idx, point)
    idx = math.max(1, math.min(idx, #curve.points + 1))
    table.insert(curve.points, idx, rounded(point))
    return idx
end

--- Flip the direction of travel (layers swap sides). The points stay as they
--- are; each kind remembers its own direction.
--- @param curve Curve
function lib.reverse(curve)
    if type(curve.reversed) ~= "table" then curve.reversed = {} end
    curve.reversed[curve.kind] = not lib.is_reversed(curve) or nil
end

--- Whether the active kind runs the other way.
--- @param curve Curve
--- @return boolean
function lib.is_reversed(curve)
    return type(curve.reversed) == "table" and curve.reversed[curve.kind] == true
end

--- Remove all points of the active kind.
--- @param curve Curve
function lib.clear(curve)
    if tabs.active(curve) then return tabs.clear(curve) end
    local list = lib.active(curve)
    for i = #list, 1, -1 do list[i] = nil end
end

--- How far (tiles) a stroke may stray from the line through the points kept.
lib.STROKE_TOLERANCE = 0.5

--- Ramer-Douglas-Peucker: append to `keep` the indices in (i, j] that keep
--- pts[i..j] within eps of the polyline through them.
local function rdp(pts, i, j, eps, keep)
    local a, b = pts[i], pts[j]
    local dx, dy = b.x - a.x, b.y - a.y
    local len = math.sqrt(dx * dx + dy * dy)
    local far, far_d = nil, eps
    for k = i + 1, j - 1 do
        local p = pts[k]
        local d = len > 0 and math.abs(dy * (p.x - a.x) - dx * (p.y - a.y)) / len or vect.distance(p, a)
        if d > far_d then far, far_d = k, d end
    end
    if far then
        rdp(pts, i, far, eps, keep)
        rdp(pts, far, j, eps, keep)
    else
        keep[#keep + 1] = j
    end
end

--- Replace the active kind's points with a drawn stroke, simplified (RDP,
--- STROKE_TOLERANCE) and rounded to 0.01; or, with `append`, add it after them.
--- @param curve Curve
--- @param stroke Vector[]
--- @param append boolean|nil
function lib.set_stroke(curve, stroke, append)
    local list = lib.active(curve)
    if not append then for i = #list, 1, -1 do list[i] = nil end end
    if #stroke == 0 then return end
    local keep = { 1 }
    if #stroke > 1 then rdp(stroke, 1, #stroke, lib.STROKE_TOLERANCE, keep) end
    for _, k in ipairs(keep) do
        local p, last = rounded(stroke[k]), list[#list]
        if not (last and last.x == p.x and last.y == p.y) then list[#list + 1] = p end
    end
end

--- Evaluations per segment when looking for the part of the curve nearest a click.
local NEAREST_STEPS = 16

--- Where a point inserted at `position` belongs: the index that puts it into the
--- stretch of curve passing nearest to it. On an open curve, a position beyond the
--- first or last point goes before or after it.
--- @param curve Curve
--- @param position Vector
--- @return integer index  # for lib.insert
function lib.insertion_index(curve, position)
    local raw = curve.points
    -- Distinct points, each mapped to the last raw index of its run of duplicates.
    local points, last_raw = {}, {}
    for i, p in ipairs(raw) do
        local prev = points[#points]
        if prev and prev.x == p.x and prev.y == p.y then
            last_raw[#points] = i
        else
            points[#points + 1] = p
            last_raw[#points] = i
        end
    end
    local closed = lib.is_closed(curve)
    if closed and #points > 1 and points[1].x == points[#points].x and points[1].y == points[#points].y then
        points[#points] = nil
    end
    closed = closed and #points >= 3
    if #points < 2 then return #raw + 1 end

    local best_seg, best_s, best_d = 1, 0, math.huge
    for j, seg in ipairs(catmull_rom.segments(points, closed, lib.options(curve).alpha)) do
        for k = 0, NEAREST_STEPS do
            local s = k / NEAREST_STEPS
            local d = vect.distance(catmull_rom.evaluate(seg, s), position)
            if d < best_d then best_seg, best_s, best_d = j, s, d end
        end
    end

    if not closed then
        local n = #points
        if best_seg == 1 and best_s == 0
            and vect.dot(vect.sub(position, points[1]), vect.sub(points[2], points[1])) < 0 then
            return 1
        end
        if best_seg == n - 1 and best_s == 1
            and vect.dot(vect.sub(position, points[n]), vect.sub(points[n - 1], points[n])) < 0 then
            return #raw + 1
        end
    end
    return last_raw[best_seg] + 1
end

--- Index of the (active kind's) point nearest to `position`, if within `radius`.
--- @param curve Curve
--- @param position Vector
--- @param radius number
--- @return integer|nil
function lib.point_near(curve, position, radius)
    local best, best_d = nil, radius
    for i, p in ipairs(lib.active(curve)) do
        local d = vect.distance(p, position)
        if d <= best_d then best, best_d = i, d end
    end
    return best
end

--- Whether the closed flag is on: the spline's (curve.closed), or freehand's
--- (its closed option). Shapes don't have one.
--- @param curve Curve
--- @return boolean
function lib.loops(curve)
    if curve.kind == "freehand" then return lib.options(curve).closed == true end
    return curve.kind == "catmull_rom" and curve.closed == true
end

--- Control points with consecutive duplicates removed (and, for a loop, a last
--- point equal to the first).
--- @param curve Curve
--- @return Vector[]
function lib.distinct_points(curve)
    local points = {}
    for _, p in ipairs(lib.active(curve)) do
        local last = points[#points]
        if not last or last.x ~= p.x or last.y ~= p.y then
            points[#points + 1] = { x = p.x, y = p.y }
        end
    end
    -- (a loop's last point repeating the first; is_closed counts these points)
    if lib.loops(curve) and #points > 1 then
        local first, last = points[1], points[#points]
        if first.x == last.x and first.y == last.y then points[#points] = nil end
    end
    return points
end

--- The shape the active handles describe (nil for splines, or incomplete shapes).
--- @param curve Curve
--- @return ShapeDescription|nil
function lib.shape(curve)
    if lib.is_spline(curve) then return nil end
    return shapes.describe(curve.kind, lib.active(curve), lib.options(curve))
end

--- Whether the curve is drawn as a loop: a spline or freehand with the closed flag and enough
--- points, or a closed shape (circle, ellipse, rectangle, polygon).
--- @param curve Curve
--- @return boolean
function lib.is_closed(curve)
    if not lib.is_spline(curve) then
        local shape = lib.shape(curve)
        return shape ~= nil and shape.closed
    end
    -- (distinct points, as the sampler counts them: a repeated point doesn't make a loop)
    return lib.loops(curve) and #lib.distinct_points(curve) >= 3
end

--- @param curve Curve
--- @return boolean
function lib.is_drawable(curve)
    if not lib.is_spline(curve) then return lib.shape(curve) ~= nil end
    return #lib.distinct_points(curve) >= 2
end

--- @class CurveSampler
--- @field state CatmullRomSampler|ShapeSampler
--- @field done boolean

--- A resumable sampler; nil when there's nothing to draw yet.
--- @param curve Curve
--- @param max_step number
--- @return CurveSampler|nil
function lib.new_sampler(curve, max_step)
    if not lib.is_spline(curve) then
        local shape = lib.shape(curve)
        if not shape then return nil end
        return { state = shapes.new_sampler(shape, max_step, lib.is_reversed(curve)), done = false }
    end
    local points = lib.distinct_points(curve)
    if #points < 2 then return nil end
    local closed = lib.is_closed(curve) and #points >= 3
    if lib.is_reversed(curve) then
        -- Travel the points backwards; a loop still starts (and has its seam) at P1.
        local backwards = {}
        local first = closed and 1 or 0
        if closed then backwards[1] = points[1] end
        for i = #points, 1 + first, -1 do backwards[#backwards + 1] = points[i] end
        points = backwards
    end
    return { state = catmull_rom.new_sampler(points, max_step, closed, lib.options(curve).alpha), done = false }
end

--- Append up to about `budget` samples (world coordinates) to `out`.
--- @param sampler CurveSampler
--- @param out Vector[]
--- @param budget number
--- @return number used
function lib.step(sampler, out, budget)
    local used
    if sampler.state.kind == "shape" then
        used = shapes.step(sampler.state --[[@as ShapeSampler]], out, budget)
    else
        used = catmull_rom.step(sampler.state --[[@as CatmullRomSampler]], out, budget)
    end
    sampler.done = sampler.state.done
    return used
end

-- Export / import ------------------------------------------------------------------

lib.FORMAT = "bezierio-curve"
lib.VERSION = 1
--- Most points an imported list may have.
lib.MAX_IMPORT_POINTS = 1000

--- Plain data for an export string: the active kind only. A spline: its points
--- and closed flag; a shape: its handles (as handles[kind]). Its direction when
--- reversed, and its options other than the defaults (as options[kind]). (Still version 1: strings from before held every kind and import
--- here as their active kind. An older Bézierio imports these as a whole curve,
--- the other kinds empty; its import replaced every kind anyway.)
--- @param curve Curve
--- @return table
function lib.to_data(curve)
    local function copy(list)
        local out = {}
        for i, p in ipairs(list or {}) do out[i] = { x = p.x, y = p.y } end
        return out
    end
    local data = { format = lib.FORMAT, version = lib.VERSION, kind = curve.kind }
    if curve.kind == "catmull_rom" then
        data.points, data.closed = copy(curve.points), curve.closed == true
    else
        data.handles = { [curve.kind] = copy(curve.handles and curve.handles[curve.kind]) }
    end
    if lib.is_reversed(curve) then data.reversed = { [curve.kind] = true } end
    local tab = tabs.to_data(curve)
    if tab then data.definitions = { [curve.kind] = tab } end
    local own = curve.options and curve.options[curve.kind]
    if own and next(own) then
        data.options = { [curve.kind] = {} }
        for k, v in pairs(own) do data.options[curve.kind][k] = v end
    end
    return data
end

--- Import export data into a curve: only the string's kind is written (its
--- points or handles, its direction, its options, its definition tab and values,
--- and for a spline closed), and becomes the active kind; the other kinds keep their points. A missing or unknown kind is
--- the spline. Nothing is written when it fails: false and an error key.
--- @param curve Curve
--- @param data any
--- @return boolean ok, string|nil err
function lib.apply_data(curve, data)
    if type(data) ~= "table" or data.format ~= lib.FORMAT then return false, "not-a-curve" end
    if data.version ~= lib.VERSION then return false, "unknown-version" end
    local function points(list, max)
        local out = {}
        if type(list) ~= "table" then return out end
        for _, p in ipairs(list) do
            if #out >= max then break end
            local x, y = type(p) == "table" and tonumber(p.x), type(p) == "table" and tonumber(p.y)
            if x and y and x == x and y == y and math.abs(x) < 1e7 and math.abs(y) < 1e7 then
                out[#out + 1] = rounded({ x = x, y = y })
            end
        end
        return out
    end
    local kind = "catmull_rom"
    for _, k in ipairs(lib.KINDS) do
        if data.kind == k then kind = k end
    end
    curve.kind = kind
    if kind ~= "catmull_rom" then
        curve.handles = curve.handles or {}
        local max = shapes.HANDLES[kind] and #shapes.HANDLES[kind] or lib.MAX_IMPORT_POINTS
        curve.handles[kind] = points(type(data.handles) == "table" and data.handles[kind], max)
    else
        curve.points = points(data.points, lib.MAX_IMPORT_POINTS)
        curve.closed = data.closed == true
    end
    if type(curve.reversed) ~= "table" then curve.reversed = {} end
    curve.reversed[kind] = (type(data.reversed) == "table" and data.reversed[kind] == true) or nil
    -- (options it doesn't know, or with values that don't fit, are left out)
    local given = type(data.options) == "table" and data.options[kind]
    if curve.options then curve.options[kind] = nil end
    -- (its tab after the options: they don't go through a tab of before)
    if curve.definitions then curve.definitions[kind] = nil end
    if type(given) == "table" then
        for _, option in ipairs(definitions.OPTIONS[kind] or {}) do
            lib.set_option(curve, option.name, given[option.name])
        end
    end
    tabs.apply_data(curve, type(data.definitions) == "table" and data.definitions[kind] or nil)
    return true
end

--- A new curve from export data (apply_data on an empty one), or nil and an
--- error key.
--- @param data any
--- @return Curve|nil, string|nil
function lib.from_data(data)
    local curve = lib.new()
    local ok, err = lib.apply_data(curve, data)
    if not ok then return nil, err end
    return curve
end

-- Moves, turns and scales ---------------------------------------------------------

--- What the samples depend on: the active kind, its direction, closed flag and
--- options, and a copy of its points (for lib.similarity).
--- @param curve Curve
--- @return table
function lib.snapshot(curve)
    local points = {}
    for i, p in ipairs(lib.active(curve)) do points[i] = { x = p.x, y = p.y } end
    return { kind = curve.kind, reversed = lib.is_reversed(curve), closed = curve.closed == true, options = lib.options(curve), points = points }
end

--- Handles are rounded to 0.01, so a moved, turned or scaled shape's handles are
--- off by up to this much from the exact image of the old ones.
local SIMILAR = 0.02

--- @class Similarity  # p -> (a x - b y + x0, b x + a y + y0): a turn and uniform scale, then a move
--- @field a number
--- @field b number
--- @field x number
--- @field y number

--- The move, turn and uniform scale that takes a snapshot's curve to `curve`
--- (so its samples, moved the same way, are the curve's own); nil when the
--- curve changed in any other way.
--- @param from table  # lib.snapshot
--- @param curve Curve
--- @return Similarity|nil
function lib.similarity(from, curve)
    local to = lib.active(curve)
    if from.kind ~= curve.kind or from.reversed ~= lib.is_reversed(curve) or #from.points ~= #to then return nil end
    if lib.is_spline(curve) and from.closed ~= (curve.closed == true) then return nil end
    local options = lib.options(curve)
    for name, value in pairs(from.options) do
        if options[name] ~= value then return nil end
    end
    -- (least squares, about the centroids)
    local n, px, py, qx, qy = #to, 0, 0, 0, 0
    for i, p in ipairs(from.points) do px, py, qx, qy = px + p.x, py + p.y, qx + to[i].x, qy + to[i].y end
    px, py, qx, qy = px / n, py / n, qx / n, qy / n
    local dot, cross, norm = 0, 0, 0
    for i, p in ipairs(from.points) do
        local ux, uy, vx, vy = p.x - px, p.y - py, to[i].x - qx, to[i].y - qy
        dot, cross, norm = dot + ux * vx + uy * vy, cross + ux * vy - uy * vx, norm + ux * ux + uy * uy
    end
    if norm == 0 then return nil end
    -- (a rectangle without a tilt keeps to the map's axes: it doesn't turn)
    local untilted = curve.kind == "rectangle" and (not to[4] or (to[4].x == to[1].x and to[4].y == to[1].y))
    local a, b = dot / norm, untilted and 0 or cross / norm
    if a == 0 and b == 0 then return nil end
    local t = { a = a, b = b, x = qx - (a * px - b * py), y = qy - (b * px + a * py) }
    for i, p in ipairs(from.points) do
        if vect.distance(lib.apply(t, p), to[i]) > SIMILAR then return nil end
    end
    return t
end

--- @param t Similarity
--- @param p Vector
--- @return Vector
function lib.apply(t, p)
    return { x = t.a * p.x - t.b * p.y + t.x, y = t.b * p.x + t.a * p.y + t.y }
end

--- The similarity that undoes `from` and then does `to`.
--- @param from Similarity
--- @param to Similarity
--- @return Similarity
function lib.between(from, to)
    -- (complex numbers: z -> m z + t; to after from's inverse is m_to/m_from z + ...)
    local d = from.a * from.a + from.b * from.b
    local a = (to.a * from.a + to.b * from.b) / d
    local b = (to.b * from.a - to.a * from.b) / d
    return { a = a, b = b, x = to.x - (a * from.x - b * from.y), y = to.y - (b * from.x + a * from.y) }
end

--- All samples at once (small curves, tests).
--- @param curve Curve
--- @param max_step number
--- @return Vector[]
function lib.samples(curve, max_step)
    local out = {}
    local sampler = lib.new_sampler(curve, max_step)
    if not sampler then return out end
    while not sampler.done do lib.step(sampler, out, math.huge) end
    return out
end

return lib
