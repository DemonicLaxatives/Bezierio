--- Planner: the rails stage, rail track fitted along rail layers' bands
--- (build/rails.lua), with supports and gates; the connect stage, turns to and from the
--- track that's there (build/connections.lua); and the signals stage, signals along it all
--- and where it crosses other track (build/crossings.lua).
local vect = require("scripts.vector_math")
local registry = require("scripts.layers.registry")
local rails = require("scripts.build.rails")
local rail_graph = require("scripts.build.rail_graph")
local crossings = require("scripts.build.crossings")
local connections = require("scripts.build.connections")
local existing_track = require("scripts.build.existing_track")
local C = require("scripts.build.plan.common")
local cell_key, count_extra = C.cell_key, C.count_extra

local lib = {}

-- Rails ------------------------------------------------------------------------

--- Wagon length (tiles) for signal spacing: 6 tiles and the 1 tile gap.
lib.WAGON = 7

--- The shortest train (wagons) that has to fit after a crossing, whatever the signal spacing.
lib.TRAIN = 6

--- @class LaidTrack  # a planned track, for its signals
--- @field layer Layer
--- @field elevated boolean|nil  # (a turn's pieces say so themselves: RailPiece.up)
--- @field pieces RailPiece[]
--- @field closed boolean|nil  # its end joins its start
--- @field ids integer[]|nil   # its pieces in the graph
--- @field travel integer|nil  # its own direction of travel (nil: the layer's)
--- @field turn true|nil       # a turn to or from track that's there
--- @field supports TrackEnd[]|nil  # what carries it, as far as that was chosen while connecting (a turn over a ramp: all of it)
--- @field shared table<integer, true>|nil  # its pieces that an earlier track has too

--- @class SignalWork  # the connect and signals stages
--- @field graph RailGraph
--- @field track integer       # adding the pieces to the graph: the next track
--- @field piece integer       # ... and its next piece
--- @field connections ConnectionsJob|nil
--- @field turned true|nil      # the turns are among the tracks
--- @field claimed integer|nil  # tracks whose ground is taken
--- @field laid integer|nil     # ... and that are laid
--- @field standing table<integer, TrackEnd>|nil  # those supports, by place
--- @field stood table<integer, true>|nil  # places of the turns' supports that are laid
--- @field below table<integer, true>|nil  # the tiles of the supports of tracks that connect to others
--- @field crossings CrossingsJob|nil
--- @field foreign PlannedEntity[]  # signals beside track that isn't planned

--- Whether a piece of a track is up on supports. (A ramp isn't.)
--- @param track LaidTrack
--- @param piece RailPiece
--- @return boolean
local function piece_up(track, piece)
    if piece.ground_name == "rail-ramp" then return false end
    if track.turn then return piece.up == true end
    return track.elevated == true
end

--- Whether a layer's crossings with other track get signals.
--- @param layer Layer
--- @return boolean
function lib.signals_crossings(layer)
    return layer.signal_crossings ~= false and layer.signal_name ~= nil and layer.chain_signal_name ~= nil
        and registry.type_of(layer).placement == "rail"
end

--- Whether a layer's track gets turns to and from the track that's there on its own level.
--- @param layer Layer
--- @return boolean
function lib.connects(layer)
    return layer.connect_track == true and registry.type_of(layer).placement == "rail"
end

--- Which ramps lead to and from the track on the other level.
--- @param layer Layer
--- @return "each"|"shared"|nil  # one for each turn, or shared ones; nil: not connected to that
function lib.ramps_to(layer)
    local levels = layer.connect_levels
    if levels ~= "each" and levels ~= "shared" or registry.type_of(layer).placement ~= "rail" then return nil end
    return layer.can_elevate and layer.support_name and layer.ramp_item and levels or nil
end

--- Whether a layer's track is joined to the track that's there, on either level.
--- @param layer Layer
--- @return boolean
function lib.joins(layer) return lib.connects(layer) or lib.ramps_to(layer) ~= nil end

--- Whether a layer's plan depends on the track that's there.
--- @param layer Layer
--- @return boolean
function lib.reads_track(layer) return lib.signals_crossings(layer) or lib.joins(layer) end

--- Whether other entities leave room for a signal. (Signals stand beside rails, on
--- tiles a rail piece clips. Ones on elevated track are up there too: nothing on the
--- ground.)
--- @param job PlannerJob
--- @param x number
--- @param y number
--- @param elevated boolean|nil
--- @return boolean
local function unoccupied(job, x, y, elevated)
    local taken = job.occupied[cell_key(math.floor(x), math.floor(y))]
    return elevated or not taken or taken == "rail"
end

--- @param job PlannerJob
--- @param layer Layer
--- @param spot {x: number, y: number, direction: integer}
--- @param elevated boolean|nil
--- @param chain boolean
--- @param twin {x: number, y: number, direction: integer}|nil  # the other one of a pair
--- @return PlannedEntity
local function new_signal(job, layer, spot, elevated, chain, twin)
    if not elevated then job.occupied[cell_key(math.floor(spot.x), math.floor(spot.y))] = true end
    count_extra(job.plan, layer.idx, chain and layer.chain_signal_item or layer.signal_item)
    return {
        name = chain and layer.chain_signal_name or layer.signal_name, quality = "normal", position = { x = spot.x, y = spot.y }, size = 1,
        layer = layer.idx, direction = spot.direction, rail_layer = elevated and "elevated" or nil,
        twin = twin and { x = twin.x - spot.x, y = twin.y - spot.y, direction = twin.direction } or nil,
    }
end

--- Signals at a joint: on the side for the direction of travel (both ways for
--- tracks used both ways), from the rail end's own signal locations.
--- @param job PlannerJob
--- @param layer Layer
--- @param at TrackEnd  # the joint, facing along the track
--- @param elevated boolean  # the track is elevated (signals up there too)
--- @param last boolean       # no rail comes after it
--- @return boolean placed
local function place_signals(job, layer, at, elevated, last)
    local g = job.signal_work and job.signal_work.graph
    local travel = layer.direction_of_travel or 1
    if g then
        local e = { x = at.x, y = at.y, direction = travel < 0 and (at.direction + 8) % 16 or at.direction, up = elevated or nil }
        local one, other = rail_graph.place(g, e, travel == 0, function(spot) return unoccupied(job, spot.x, spot.y, elevated) end)
        if not one or travel == 0 and not other then return false end
        for i, spot in ipairs({ one, other }) do
            table.insert(job.plan.entities, new_signal(job, layer, spot, elevated, false, i == 1 and other or i == 2 and one or nil))
        end
        return true
    end
    local spots = {}
    -- (a pair stands opposite each other: the game takes no other place for the second one)
    local ahead = rails.signals(at.direction)
    local behind = last and ahead.in_signal_location or rails.signals((at.direction + 8) % 16).out_signal_location
    for _, loc in ipairs(travel > 0 and { ahead.out_signal_location } or travel < 0 and { behind }
        or { ahead.out_signal_location, ahead.in_signal_location }) do
        local spot = { x = at.x + loc.x, y = at.y + loc.y, direction = loc.direction }
        if unoccupied(job, spot.x, spot.y, elevated) then spots[#spots + 1] = spot end
    end
    for i, spot in ipairs(spots) do table.insert(job.plan.entities, new_signal(job, layer, spot, elevated, false, spots[3 - i])) end
    return spots[1] ~= nil
end

--- Signals every so many wagons along a track, kept away from its crossings.
--- @param job PlannerJob
--- @param track LaidTrack
local function space_signals(job, track)
    if track.turn then return end
    local layer, pieces = track.layer, track.pieces
    local spacing = (layer.signal_spacing or 0) * lib.WAGON
    if spacing <= 0 or not layer.signal_name then return end
    local travel, train = layer.direction_of_travel or 1, math.max(spacing, lib.TRAIN * lib.WAGON)
    -- Stretches (along the track) with a crossing or a crossing's signal.
    local taken, along = {}, 0
    local cross = job.signal_work and job.signal_work.crossings
    for k, piece in ipairs(pieces) do
        if not cross then break end
        local from = along
        along = along + vect.distance(piece.from, piece.goal)
        if cross.at[track.ids[k]] then taken[#taken + 1] = { from = from, to = along } end
        if crossings.has_signal(cross, piece.goal, piece_up(track, piece)) then
            taken[#taken + 1] = { from = along, to = along }
        end
    end
    if track.closed then
        -- (on past where a loop's end joins its start, both ways)
        local once = taken
        taken = {}
        for round = -1, 1 do
            for _, t in ipairs(once) do taken[#taken + 1] = { from = t.from + round * along, to = t.to + round * along } end
        end
    end
    -- (before one: no signal where the crossing's own would make it needless; after one: a train fits)
    local before = math.max(travel >= 0 and crossings.NEAR or 0, travel <= 0 and train or 0)
    local after = math.max(travel >= 0 and train or 0, travel <= 0 and crossings.NEAR or 0)
    local function clear_of_crossings(at)
        for _, t in ipairs(taken) do
            if at > t.from - before and at < t.to + after then return false end
        end
        return true
    end
    local travelled, next_signal, passed = 0, spacing, 1
    for k, piece in ipairs(pieces) do
        travelled = travelled + vect.distance(piece.from, piece.goal)
        while taken[passed] and taken[passed].to <= travelled do
            next_signal = math.max(next_signal, taken[passed].to + spacing)
            passed = passed + 1
        end
        -- (No signal at either end of a ramp: the game doesn't let a player place
        -- one there, top or foot, even with track on both sides. Such a signal
        -- moves on to the next joint, like one whose spot is taken.)
        local next_piece = pieces[k + 1]
        local at_ramp = piece.ground_name == "rail-ramp" or (next_piece and next_piece.ground_name == "rail-ramp")
        if travelled >= next_signal and not at_ramp and clear_of_crossings(travelled) then
            if place_signals(job, layer, piece.goal, track.elevated == true, next_piece == nil) then next_signal = travelled + spacing end
        end
    end
end

--- Claim the ground under track: only ground-level pieces (and ramps) take it up, and the
--- supports that are known already.
--- @param job PlannerJob
--- @param track LaidTrack
local function claim(job, track)
    for _, at in ipairs(track.supports or {}) do
        job.signal_work.standing[cell_key(at.x, at.y)] = at
        for _, c in ipairs(rails.support_cells(at.direction)) do job.occupied[cell_key(at.x + c[1], at.y + c[2])] = true end
    end
    for _, piece in ipairs(track.pieces) do
        if not piece_up(track, piece) then
            for _, c in ipairs(rails.cells(piece.ground_name or piece.name, piece.direction)) do
                local key = cell_key(math.floor(piece.x + c[1]), math.floor(piece.y + c[2]))
                job.occupied[key] = job.occupied[key] or "rail"
            end
        end
    end
end

--- Lay track: entities, the tiles they cover, signals (unless they wait for the signals
--- stage), warnings.
--- @param job PlannerJob
--- @param track LaidTrack
--- @param fit RailFit|nil  # what was fitted (nil: a turn)
local function lay_track(job, track, fit)
    local plan, layer = job.plan, track.layer
    -- (first, so supports keep off ramps)
    claim(job, track)
    -- Elevated track stands on supports, built first. Each takes the tiles its
    -- turned collision box covers (wider than the track), where nothing else
    -- may be: another track, a ramp or an earlier support.
    local raised = {} -- (a turn's: one stretch at most, with its ramp)
    local standing, held = job.signal_work and job.signal_work.standing or {}, {}
    for k, piece in ipairs(track.pieces) do
        if not track.turn or piece.up ~= false then raised[#raised + 1] = piece end
        for _, e in ipairs({ piece.goal, k == 1 and piece.from or nil }) do
            local at = standing[cell_key(e.x, e.y)]
            if at and at.direction % 8 == e.direction % 8 then held[#held + 1] = at end
        end
    end
    if (track.turn or track.elevated) and raised[1] and layer.support_name then
        local function try(at)
            local cells = rails.support_cells(at.direction)
            for _, c in ipairs(cells) do
                if job.occupied[cell_key(at.x + c[1], at.y + c[2])] then return false end
            end
            -- (by track that's there: its supports and the ground track below are in the way)
            if lib.joins(layer) and not existing_track.fits_support(job.world, layer.support_name, at) then return false end
            for _, c in ipairs(cells) do job.occupied[cell_key(at.x + c[1], at.y + c[2])] = true end
            return true
        end
        local supports, missing = { table.unpack(track.supports or {}) }, {}
        if not (track.turn and track.supports) then
            local more
            more, missing = rails.supports({ pieces = raised, closed = track.closed }, try, held)
            for _, at in ipairs(more) do supports[#supports + 1] = at end
        end
        for _, at in ipairs(supports) do
            local laid = track.turn and job.signal_work.stood
            if laid and laid[cell_key(at.x, at.y)] then goto continue end -- (by a turn that shares the ramp)
            if laid then laid[cell_key(at.x, at.y)] = true end
            for _, c in ipairs(lib.joins(layer) and rails.support_cells(at.direction) or {}) do job.signal_work.below[cell_key(at.x + c[1], at.y + c[2])] = true end
            table.insert(plan.entities, {
                name = layer.support_name, quality = "normal", position = { x = at.x, y = at.y }, size = 4,
                layer = layer.idx, direction = at.direction % 8, arrow = false,
            })
            count_extra(plan, layer.idx, layer.support_item)
            ::continue::
        end
        for _, at in ipairs(missing) do table.insert(plan.warnings, { x = at.x, y = at.y }) end
    end
    for k, piece in ipairs(track.pieces) do
        if track.turn and track.shared and track.shared[k] then goto continue end -- (laid already)
        table.insert(plan.entities, {
            name = piece.name, quality = layer.quality, position = { x = piece.x, y = piece.y }, size = 2,
            layer = layer.idx, direction = piece.direction,
            track = { from = { x = piece.from.x, y = piece.from.y }, to = { x = piece.goal.x, y = piece.goal.y } },
            -- straight ground track across walls already there: gates (build/executor.lua)
            gate = (piece.name == "straight-rail" and piece.direction % 4 == 0 and layer.wall_gates ~= false and layer.gate_name) or nil,
        })
        if piece.ground_name == "rail-ramp" then
            count_extra(plan, layer.idx, layer.ramp_item)
        else
            plan.counts[layer.idx] = (plan.counts[layer.idx] or 0) + ((layer.rail_costs or {})[piece.ground_name or piece.name] or 1)
        end
        ::continue::
    end
    -- (signals at crossings: once all the tracks are laid)
    if not job.tracks then space_signals(job, track) end
    if not fit then return end
    for _, off in ipairs(fit.off) do
        if job.follow then C.warn_bend(plan, off) else table.insert(plan.warnings, { x = off.x, y = off.y }) end
    end
    if (fit.stalled or (job.closed and not fit.closed)) and fit.loc then table.insert(plan.warnings, { x = fit.loc.x, y = fit.loc.y }) end
    if fit.ramps and not fit.ramped_down and not job.closed and fit.loc then table.insert(plan.warnings, { x = fit.loc.x, y = fit.loc.y }) end
end

--- Fit track to every rail layer, a piece per step. Following the rails: the track
--- beside the guide's (plan/guide.lua), or one fitted on its own along the band where a
--- bend leaves no room for that, with warnings at those bends.
--- @param job PlannerJob
--- @param budget number
local function stage_rails(job, budget)
    local used = 0
    if not job.rail_queue then
        job.rail_queue = {}
        for b, band in ipairs(job.bands) do
            if registry.type_of(band.layer).placement == "rail" then table.insert(job.rail_queue, b) end
            if lib.signals_crossings(band.layer) then job.tracks = job.tracks or {} end
            if lib.joins(band.layer) and job.world then job.tracks, job.fits = job.tracks or {}, {} end
        end
    end
    while used < budget do
        local b = job.rail_queue[job.cursor]
        if not b then break end
        local band = job.bands[b]
        if not job.rail_fit then
            local middle = (band.lo + band.hi) / 2
            local opts = {
                elevated = band.layer.elevated == true and band.layer.can_elevate == true,
                ramps = band.layer.ramps ~= false and not job.closed,
                smoothing = job.smoothing or band.layer.smoothing,
            }
            local short
            if job.follow then
                job.rail_fit, short = rails.parallel(job.guide.fit, middle, opts)
                used = used + #job.guide.fit.pieces
                for _, at in ipairs(short or {}) do C.warn_bend(job.plan, at) end
            end
            if not job.rail_fit then
                local took
                job.rail_line, took = C.line_at(job, middle)
                used = used + took + rails.round_line(job.rail_line)
                job.rail_fit = rails.new_fit(job.rail_line, opts)
            end
        end
        if job.rail_line then used = used + rails.step(job.rail_fit, job.rail_line, job.closed) end
        if job.rail_fit.done then
            local fit = job.rail_fit
            local track = { layer = band.layer, elevated = fit.elevated, pieces = fit.pieces, closed = fit.closed }
            if job.tracks then table.insert(job.tracks, track) end
            -- (connecting: once the turns are known)
            if job.fits then table.insert(job.fits, fit) else lay_track(job, track, fit) end
            job.rail_fit, job.rail_line = nil, nil
            job.cursor = job.cursor + 1
        end
    end
    if not job.rail_queue[job.cursor] then
        job.rail_queue = nil
        job.stage, job.cursor = job.fits and "connect" or job.tracks and "signals" or "rasterize", 1
    end
    return used
end

--- Put the tracks' pieces in the graph: a piece at a time.
--- @param job PlannerJob
--- @param work SignalWork
--- @param budget number
--- @return number used, boolean done
local function add_tracks(job, work, budget)
    local tracks, g, used = job.tracks --[[@as LaidTrack[] ]], work.graph, 0
    while tracks[work.track] and used < budget do
        local track = tracks[work.track]
        local piece = track.pieces[work.piece]
        track.ids = track.ids or {}
        if piece then
            local name, up = piece.ground_name or piece.name, piece_up(track, piece)
            local before = g.work
            rail_graph.load(g, piece.x, piece.y)
            used = used + 2 + g.work - before
            local id = rail_graph.add(g, name, piece.direction, piece.x, piece.y, up) --[[@as integer]]
            local known = g.pieces[id]
            track.ids[work.piece] = id
            -- (where tracks share a piece, the first one's)
            if known.track then
                track.shared = track.shared or {}
                track.shared[work.piece] = true
            else
                local e = known.ends[1]
                known.track, known.forward = work.track, (e.x == piece.goal.x and e.y == piece.goal.y) and 1 or 2
            end
            work.piece = work.piece + 1
        else
            work.track, work.piece = work.track + 1, 1
        end
    end
    return used, tracks[work.track] == nil
end

--- @param job PlannerJob
--- @return SignalWork
local function signal_work(job)
    job.signal_work = job.signal_work or { graph = rail_graph.new(job.world), track = 1, piece = 1, foreign = {} }
    return job.signal_work
end

--- Cut the fitted tracks at their ends, put the tails on, and add the turns. The graph
--- gets it all anew (`add_tracks`), so tracks that share pieces are told apart again.
--- @param job PlannerJob
--- @param work SignalWork
local function join_tracks(job, work)
    local tracks, g, found = job.tracks --[[@as LaidTrack[] ]], work.graph, work.connections --[[@as ConnectionsJob]]
    for t, track in ipairs(tracks) do
        local stay, tail = found.cuts[t] or { first = 1, last = #track.pieces }, found.tails[t] or {}
        local fit, pieces, gone = job.fits[t], {}, {}
        for _, piece in ipairs(tail.start or {}) do pieces[#pieces + 1] = piece end
        for k, piece in ipairs(track.pieces) do
            local id = track.ids[k]
            g.pieces[id].track, g.pieces[id].forward = nil, nil
            if k >= stay.first and k <= stay.last then
                pieces[#pieces + 1] = piece
            else
                gone[#gone + 1] = piece.goal
                if not g.pieces[id].there and not g.pieces[id].gone then rail_graph.remove(g, id) end
            end
        end
        for _, piece in ipairs(tail.stop or {}) do pieces[#pieces + 1] = piece end
        for i = #fit.off, 1, -1 do
            for _, goal in ipairs(gone) do
                if fit.off[i].x == goal.x and fit.off[i].y == goal.y then
                    table.remove(fit.off, i)
                    break
                end
            end
        end
        -- (its turns lead trains down: it doesn't need its own ramp there)
        if stay.last < #track.pieces then fit.ramped_down = true end
        track.pieces, track.ids, track.shared = pieces, nil, nil
        if found.supports[t] then
            local joints = {}
            for _, piece in ipairs(pieces) do joints[cell_key(piece.from.x, piece.from.y)], joints[cell_key(piece.goal.x, piece.goal.y)] = true, true end
            track.supports = {}
            for _, at in ipairs(found.supports[t]) do if joints[cell_key(at.x, at.y)] then table.insert(track.supports, at) end end
        end
        fit.pieces = pieces
    end
    for _, turn in ipairs(found.turns) do
        table.insert(tracks, { layer = tracks[turn.track].layer, pieces = turn.pieces, travel = turn.travel, turn = true, supports = turn.supports })
    end
    local plan = job.plan
    for _, at in ipairs(found.unconnected) do table.insert(plan.unconnected_at, { x = at.x, y = at.y, size = 2 }) end
    plan.unconnected = #plan.unconnected_at
    rail_graph.forget_crossings(g)
    work.track, work.piece, work.turned, work.connections = 1, 1, true, nil
end

--- Find the turns to and from the track that's there, then lay it all.
--- @param job PlannerJob
--- @param budget number
local function stage_connect(job, budget)
    local tracks, work = job.tracks --[[@as LaidTrack[] ]], signal_work(job)
    local used, added = add_tracks(job, work, budget)
    if not added then return used end
    if not work.turned then
        if not work.connections then
            local ways = {}
            for t, track in ipairs(tracks) do
                ways[t] = { on = lib.connects(track.layer), levels = lib.ramps_to(track.layer), travel = track.layer.direction_of_travel or 1, ids = track.ids, pieces = track.pieces, closed = track.closed }
            end
            work.connections = connections.new(work.graph, ways)
        end
        local done, more = connections.step(work.connections, budget - used, function(piece, t)
            local name, up = piece.ground_name or piece.name, piece.up
            for _, c in ipairs(up and {} or rails.cells(name, piece.direction)) do
                local taken = job.occupied[cell_key(math.floor(piece.x + c[1]), math.floor(piece.y + c[2]))]
                if taken and taken ~= "rail" then return false end
            end
            -- (signals in its way: the signals stage removes them, but no wired ones, crossings.lua)
            local g = work.graph
            for _, signal in ipairs(rail_graph.under(g, rail_graph.piece(name, piece.direction, piece.x, piece.y, up) --[[@as GraphPiece]])) do
                local twin = rail_graph.twin(g, signal)
                if signal.wired or twin and twin.wired or not lib.signals_crossings(tracks[t].layer) then return false end
            end
            return existing_track.fits_rail(job.world, piece)
        end, function(at, t)
            if existing_track.support_there(job.world, tracks[t].layer.support_name, at) then return "there" end
            for _, c in ipairs(rails.support_cells(at.direction)) do
                if job.occupied[cell_key(at.x + c[1], at.y + c[2])] then return false end
            end
            return existing_track.fits_support(job.world, tracks[t].layer.support_name, at)
        end)
        used = used + more
        if not done then return used end
        local before = work.graph.work
        join_tracks(job, work)
        used = used + work.graph.work - before
        return used
    end
    -- (all the ground first, so supports keep off the turns)
    work.claimed, work.laid, work.standing, work.stood, work.below = work.claimed or 0, work.laid or 0, work.standing or {}, work.stood or {}, work.below or {}
    while work.laid < #tracks do
        if used >= budget then return used end
        local ahead = work.claimed < #tracks
        local which = ahead and "claimed" or "laid"
        work[which] = work[which] + 1
        local track = tracks[work[which]]
        if ahead then claim(job, track) else lay_track(job, track, job.fits[work.laid]) end
        used = used + #track.pieces
    end
    job.fits = nil
    job.stage, job.cursor = "signals", 1
    return used
end

--- The signals the crossings get, and what goes or can't be signalled.
--- @param job PlannerJob
--- @param work SignalWork
local function place_crossing_signals(job, work)
    local plan, cross = job.plan, work.crossings --[[@as CrossingsJob]]
    for _, s in ipairs(cross.signals) do
        local layer, spot = job.layers[s.layer], s.spot
        local there = work.graph.signals[rail_graph.key(spot)]
        if not s.foreign then
            table.insert(plan.entities, new_signal(job, layer, spot, spot.up, s.chain, s.twin))
        elseif not there or there.chain ~= s.chain then
            local signal = new_signal(job, layer, spot, spot.up, s.chain, s.twin)
            signal.foreign = true
            table.insert(work.foreign, signal)
        elseif not spot.up then
            job.occupied[cell_key(math.floor(spot.x), math.floor(spot.y))] = true -- (it's there, and stays)
        end
    end
    for _, r in ipairs(cross.removals) do
        rail_graph.free_tile(work.graph, r.spot)
        local instead = {}
        for i, spot in ipairs(r.instead) do instead[i] = { x = spot.x, y = spot.y, direction = spot.direction, up = spot.up } end
        table.insert(plan.removed_at, { x = r.spot.x, y = r.spot.y, size = 1, direction = r.spot.direction, up = r.spot.up, first = r.first, instead = instead })
    end
    for _, at in ipairs(cross.unsignalled) do table.insert(plan.unsignalled_at, { x = at.x, y = at.y, size = 2 }) end
    plan.unsignalled, plan.removed = #plan.unsignalled_at, #plan.removed_at
end

--- Signals along all the tracks, and where they cross each other or track that's
--- there already.
--- @param job PlannerJob
--- @param budget number
local function stage_signals(job, budget)
    local tracks, work = job.tracks --[[@as LaidTrack[] ]], signal_work(job)
    local g = work.graph
    local used, added = add_tracks(job, work, budget)
    if not added then return used end
    if not work.crossings then
        local ways = {}
        for t, track in ipairs(tracks) do
            local layer = track.layer
            ways[t] = {
                layer = layer.idx, on = lib.signals_crossings(layer), travel = track.travel or layer.direction_of_travel or 1,
                train = math.max(layer.signal_spacing or 0, lib.TRAIN) * lib.WAGON,
            }
        end
        work.crossings = crossings.new(g, ways)
    end
    local chain_name, support_name
    for _, track in ipairs(tracks) do
        chain_name = chain_name or track.layer.chain_signal_name
        support_name = support_name or lib.joins(track.layer) and track.layer.support_name or nil
    end
    local done, more = crossings.step(work.crossings, budget - used, function(spot, foreign)
        -- (Not over a new support: when one is built below track that's there, and just one
        -- of a pair of signals further along is built so far, the game drops the ghost of a
        -- signal above it that faces the other way. Nor over an old one: it's the same once
        -- this is built.)
        if spot.up and support_name and (work.below[cell_key(math.floor(spot.x), math.floor(spot.y))]
            or existing_track.over_support(job.world, support_name, spot)) then return false end
        return unoccupied(job, spot.x, spot.y, spot.up) and (not foreign or existing_track.fits(job.world, chain_name, spot))
    end)
    used = used + more
    if not done then return used end
    place_crossing_signals(job, work)
    for _, track in ipairs(tracks) do
        space_signals(job, track)
        used = used + #track.pieces
    end
    job.foreign = work.foreign
    -- (poles and the like keep off the track that's there)
    if job.world then job.there, g.work = g, 0 end
    job.tracks, job.signal_work = nil, nil
    job.stage, job.cursor = "rasterize", 1
    return used
end

lib.stage_rails = stage_rails
lib.stage_connect = stage_connect
lib.stage_signals = stage_signals

return lib
