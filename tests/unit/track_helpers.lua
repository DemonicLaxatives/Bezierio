-- Track laid by hand for the unit tests of crossings and connections: pieces and signals in
-- a rail graph, and a surface to read them from. Load after helpers.lua.
local graph = require("scripts.build.rail_graph")
local data = require("scripts.build.rail_data")

local lib = {}

--- Lay pieces from a rail end facing `d`: "s" straight on, "l" and "r" a step left and
--- right, "u" a ramp up; "s10" is ten of them.
--- @return integer[] states, table goal
function lib.lay(g, x, y, d, moves, track, up)
    local states, at = {}, { x = x, y = y, direction = d }
    for move, count in moves:gmatch("(%a)(%d*)") do
        for _ = 1, tonumber(count) or 1 do
            local piece
            if move == "u" then
                piece = data.ramps.up[at.direction]
            else
                local want = (at.direction + ({ s = 0, l = -1, r = 1 })[move]) % 16
                local _, entry = next(data.ends[at.direction])
                for _, ext in ipairs(entry.extensions) do if ext.goal.direction == want then piece = ext end end
            end
            local id = graph.add(g, piece.name, piece.direction, at.x + piece.x, at.y + piece.y, up)
            local goal = { x = at.x + piece.goal.x, y = at.y + piece.goal.y, direction = piece.goal.direction }
            local ends = g.pieces[id].ends
            local side = (ends[1].x == goal.x and ends[1].y == goal.y and ends[1].direction == goal.direction) and 1 or 2
            assert(ends[side].x == goal.x and ends[side].y == goal.y and ends[side].direction == goal.direction, "piece ends")
            if track then g.pieces[id].track, g.pieces[id].forward = track, side end
            states[#states + 1] = graph.state(id, side)
            at = goal
            if move == "u" then up = true end
        end
    end
    return states, at
end

--- A signal at the joint a state leads to.
function lib.signal(g, state, chain, wired)
    local s = graph.place(g, graph.joint(g, state), false, function() return true end) --[[@as GraphSignal]]
    s.chain, s.wired = chain or false, wired or false
    graph.add_signal(g, s)
    return s
end

-- (what existing_track.lua uses of the game's constants)
defines = { rail_layer = { ground = 0, elevated = 1 } }

--- A surface with these on it: {type, x, y, direction}.
function lib.surface(things)
    local list = {}
    for i, s in ipairs(things) do
        list[i] = {
            type = s[1], position = { x = s[2], y = s[3] }, direction = s[4] or 0, rail_layer = 0,
            to_be_upgraded = function() return false end, get_wire_connectors = function() return {} end,
        }
    end
    return {
        valid = true,
        find_entities_filtered = function(filter)
            local out, a, b = {}, filter.area[1], filter.area[2]
            for _, e in ipairs(list) do
                local p = e.position
                for _, kind in ipairs(p.x >= a[1] and p.x <= b[1] and p.y >= a[2] and p.y <= b[2] and filter.type or {}) do
                    if e.type == kind then out[#out + 1] = e end
                end
            end
            return out
        end,
    }
end

return lib
