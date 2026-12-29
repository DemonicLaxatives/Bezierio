--- Turns a curve and a layer stack into a build plan, as a resumable job.
---
--- Layers become bands of grid distance from the curve (see geometry.lua): layer 0
--- is centred, layers 1, 2, ... stack outward on the right of the direction of
--- travel, -1, -2, ... on the left. Each band is a half-open range [lo, hi) of grid
--- distance, and every cell near the curve is assigned to at most one band (by its
--- centre), so layers never overlap. The exception are underlay tile layers
--- ("under entities"): they take no room, so the next layer out starts where they
--- start, and their tiles go under whatever the other bands place in the same cells.
---
--- The job is plain data (no closures, no coroutines), so it can live in `storage`
--- and continue after save/load. `step` does a bounded amount of work; call it
--- until it returns true. Placements are appended to `job.plan` as they are found,
--- so consumers (preview) can follow along.
---
--- A preset can follow the rails (`follow`): one track is fitted along the curve, and
--- all layers are laid out from that instead (plan/guide.lua).
---
--- The stages live in build/plan/ (curve, bands, guide, track, raster, lines, joins,
--- spaced; shared pieces in plan/common.lua); this module makes the job and runs
--- them in order.
local curve_lib = require("scripts.curve.curve")
local registry = require("scripts.layers.registry")
local C = require("scripts.build.plan.common")
local curve_stages = require("scripts.build.plan.curve")
local bands = require("scripts.build.plan.bands")
local guide = require("scripts.build.plan.guide")
local track = require("scripts.build.plan.track")
local raster = require("scripts.build.plan.raster")
local lines = require("scripts.build.plan.lines")
local joins = require("scripts.build.plan.joins")
local spaced = require("scripts.build.plan.spaced")
local existing_track = require("scripts.build.existing_track")

local lib = {}

-- (the stages' settings, here for callers and tests)
lib.SAMPLE_STEP = C.SAMPLE_STEP
lib.END_PROBE_STEP = C.END_PROBE_STEP
lib.COST = C.COST
lib.WAGON = track.WAGON
lib.reads_track = track.reads_track
lib.LINK_WINDOW = raster.LINK_WINDOW
lib.MAX_REROUTES = lines.MAX_REROUTES
lib.MIN_SCRAP = lines.MIN_SCRAP
lib.bands = bands.bands

--- @class PlannedEntity
--- @field name string
--- @field quality string
--- @field position Vector
--- @field size integer
--- @field layer integer
--- @field frame integer|nil   # spaced entities: the curve sample they were placed at
--- @field direction integer|nil  # defines.direction (0..15), if not north
--- @field arrow false|nil        # no arrow in the preview: a direction that tells the player nothing (rail supports)
--- @field color Color|nil        # lamps
--- @field always_on true|nil     # lamps: on even without a circuit condition, day and night
--- @field auto_targeting false|nil  # artillery: doesn't fire at enemies on its own (on: nil, the game's default)
--- @field ammo {name: string, quality: string, count: integer, inventory: string}|nil  # turrets: ammo to request
--- @field belt_type "input"|"output"|nil  # underground belts
--- @field w integer|nil          # footprint when not size x size (pumps)
--- @field h integer|nil
--- @field power boolean|nil      # needs power although its layer doesn't (pumps)
--- @field gate string|nil         # walls: the gate to build instead where a rail crosses
--- @field track {from: Vector, to: Vector}|nil  # rails: the piece's two ends (for the preview)
--- @field rail_layer "elevated"|nil  # signals on elevated track
--- @field twin {x: number, y: number, direction: integer}|nil  # signals of a pair: the other one, from this one's place
--- @field foreign true|nil      # signals beside track that isn't planned (after all the others)
--- @field priority_targets string[]|nil  # turrets: what to shoot first, in order
--- @field ignore_unprioritised boolean|nil  # turrets: shoot nothing else

--- @class PlannedTile
--- @field name string
--- @field x integer
--- @field y integer
--- @field layer integer

--- @class PlanMark
--- @field x number      # entity centre
--- @field y number
--- @field size number
--- @field w number|nil     # footprint, when not size x size
--- @field h number|nil
--- @field icon string|nil  # "ammo" or "fluid" (unfed)

--- @class RemovedSignal: PlanMark  # a signal beside track that's there already, needless with the new ones
--- @field direction integer
--- @field up boolean|nil      # on elevated track
--- @field first boolean|nil   # it stands where planned track goes: before that's built
--- @field instead {x: number, y: number, direction: integer, up: boolean|nil}[]  # what makes it needless: without these it stays

--- @class TrackRead  # the existing track a plan looked at
--- @field chunks {x: integer, y: integer}[]
--- @field hash number    # of what was there (existing_track.hash)
--- @field found boolean  # there was any

--- @class PlanChain
--- @field red boolean          # connect consecutive members with red wire too
--- @field green boolean        # ... and green
--- @field members integer[]    # indices into plan.entities, in order along the curve

--- @class BuildPlan
--- @field entities PlannedEntity[]
--- @field tiles PlannedTile[]
--- @field unsupported integer[]   # layer indices whose type can't be built yet
--- @field skipped integer         # spaced entities that found no free spot
--- @field length number           # curve length in tiles
--- @field counts table<integer, integer>   # placements per layer index (of the layer's own item)
--- @field extra_counts table<integer, table<string, integer>>  # other items per layer (undergrounds, pumps)
--- @field chains table<integer, PlanChain> # pole layers: poles in order, for wiring
--- @field links {a: integer, b: integer, red: boolean, green: boolean}[]  # other wires (indices into entities): land mines
--- @field gaps integer           # consecutive poles out of wire reach (no room for a pole between)
--- @field unpowered integer      # powered entities no smart pole line could reach
--- @field unfed integer          # turrets set to be fed that no belt or pipe line reaches
--- @field unpowered_at PlanMark[]  # where the unpowered ones are
--- @field unfed_at PlanMark[]      # ... and the unfed ones
--- @field broken integer         # places a belt line is broken (its lines squeezed into each other)
--- @field broken_at PlanMark[]     # the loose ends of each (a belt feeding nothing, or one fed by nothing)
--- @field unsignalled integer     # places where track crosses other track without signals
--- @field unsignalled_at PlanMark[]
--- @field unconnected integer     # places where turns to track that's there are left out
--- @field unconnected_at PlanMark[]
--- @field removed integer         # signals to remove
--- @field removed_at RemovedSignal[]
--- @field foreign_from integer|nil  # entities from here on belong to track that isn't planned (not in blueprints)
--- @field track_read TrackRead|nil
--- @field draft_from integer|nil  # entities from here on may still change (a smart pole line being refined)
--- @field warnings Vector[]       # where a bend is tighter than the layers on its inside
--- @field closed boolean        # the curve is a loop (pole chains close too)
--- @field done boolean

--- @class LayerBand
--- @field layer Layer
--- @field lo number
--- @field hi number
--- @field under boolean   # underlay tile band: shares its cells with the other bands

--- @alias PlannerStage "sample"|"tangents"|"fill"|"normals"|"bands"|"bends"|"guide"|"rails"|"connect"|"signals"|"rasterize"|"paths"|"joins"|"spaced"|"done"

--- @class SpacedWalk
--- @field i integer              # next frame
--- @field travelled number       # along the layer's line so far
--- @field next_at number         # where the next entity goes
--- @field aim number|nil         # where the current one was aimed
--- @field along number|nil       # ... as a fraction of the curve's length (0..1)
--- @field last Vector|nil        # the previous entity
--- @field first Vector|nil       # where the first one was aimed (closed loops: the seam)
--- @field centre number|nil      # along the centre line so far

--- @class CurveMove
--- @field by Similarity
--- @field point integer  # next sample to move
--- @field line integer   # next line of the drawn curve to move

--- @class PlannerJob
--- @field stage PlannerStage
--- @field layers table<integer, Layer>   # copied at creation; later edits don't affect the job
--- @field closed boolean                 # the curve is a loop
--- @field sampler CurveSampler|nil
--- @field points Vector[]                # curve samples (world coordinates)
--- @field source table|nil                # the curve they were sampled from (curve.snapshot)
--- @field moved Similarity|nil            # since sampled, moved, turned or scaled by this (jobs.lua)
--- @field move CurveMove|nil              # moving the samples and the drawn curve by `moved`'s latest step (draw.step_move)
--- @field frames CurveFrame[]
--- @field index FrameIndex
--- @field follow integer|nil              # follow the rails, with this Smoothing (nil: laid out from the curve)
--- @field smoothing integer|nil           # ... kept when the track gets lost and `follow` is dropped (plan/guide.lua)
--- @field guide Guide|nil                 # ... the track everything is laid out from (plan/guide.lua)
--- @field reach Reach                    # grid_distance_near's counts around buckets (rasterize)
--- @field cursor integer                 # position within the current stage
--- @field last_tangent Vector|nil
--- @field bands LayerBand[]
--- @field umin number
--- @field umax number
--- @field seen table<integer, boolean>    # cells already classified
--- @field waiting table<integer, WaitingCell[]>|nil  # rasterize: classified cells waiting for their frame
--- @field occupied table<integer, boolean|"rail">  # cells taken by entities ("rail": by a rail piece)
--- @field spaced integer[]               # indices into bands, in placement order
--- @field spaced_cursor integer
--- @field walk SpacedWalk|SmartWalk|nil
--- @field outer_plus number              # outermost built distance on the + side (grid units)
--- @field outer_minus number             # ... on the - side
--- @field last_warning Vector|nil
--- @field join_cells {x: integer, y: integer, band: LayerBand}[]|nil  # cells of layers that join corners, in order
--- @field join_at table<integer, integer>|nil  # cell -> layer index, for those layers
--- @field tiled table<integer, true>|nil       # cells with a (non-underlay) tile
--- @field recent table<integer, integer[]>|nil  # rasterize: latest band entities per wired layer (plan/raster.lua)
--- @field path_cells table<integer, table<integer, PathCell[]>>|nil  # rasterize: path layers' cells per line
--- @field rail_queue integer[]|nil             # rails: bands left to lay track in (plan/track.lua)
--- @field rail_line RailLine|nil               # rails: the band being fitted
--- @field rail_fit RailFit|nil
--- @field fits RailFit[]|nil                  # connect: the tracks fitted, not laid yet, when any connects
--- @field world TrackWorld|nil                 # connect, signals, spaced: where to read existing track (nil: there's none)
--- @field there RailGraph|nil                  # spaced: that track, to keep off it
--- @field tracks LaidTrack[]|nil               # connect, signals: the tracks, when any connects or has its crossings signalled
--- @field signal_work SignalWork|nil
--- @field foreign PlannedEntity[]|nil          # signals beside existing track, added to the plan last
--- @field path_setup {lines: {line: string, cells: PathCell[], belts: boolean}[], li: integer, ci: integer}|nil  # paths: filing the lines' cells (plan/lines.lua)
--- @field path_queue table[]|nil               # paths: route and emit items, in order
--- @field path_emits table[]|nil               # paths: the emit items, queued once routing is done
--- @field line_cells table<string, table<integer, PathCell>>|nil  # line -> its cells by key
--- @field line_of table<integer, string>|nil    # cell -> the line it belongs to
--- @field line_layer table<string, integer>|nil  # line -> its layer
--- @field locked table<integer, true>|nil       # corner cells taken from another line
--- @field routes table<string, PathCell[][]>|nil  # line -> its route
--- @field reroutes table<string, integer>|nil  # line -> times routed again
--- @field belt_cells table<integer, true>|nil   # cells of belt lines
--- @field part_starts table<integer, true>|nil  # cells where a belt part starts (paths: settling breaks)
--- @field part_feeds table<integer, true>|nil   # cells a belt part's last piece feeds
--- @field belt_breaks {out: PathPiece, inn: PathPiece}[]|nil  # gaps between belt parts: the loose end feeding on, the one fed
--- @field feed_pipes table<integer, string>|nil # plain pipe cells -> their line (turret feeds)
--- @field feed_pipe_names table<string, string>|nil  # line -> its pipe
--- @field feed_belts table<integer, true>|nil   # belt cells (turret feeds)
--- @field plan BuildPlan

--- @param curve Curve
--- @param layers table<integer, Layer>
--- @param follow integer|nil  # follow the rails, with this Smoothing (does nothing without a rail layer)
--- @param surface LuaSurface|nil  # where it will be built, for connecting to the track there and signalling crossings with it
--- @param force LuaForce|nil      # ... by whom
--- @return PlannerJob
function lib.new_job(curve, layers, follow, surface, force)
    local copy, has_rails, reads = {}, false, false
    for k, layer in pairs(layers) do
        has_rails = has_rails or registry.type_of(layer).placement == "rail"
        reads = reads or lib.reads_track(layer)
        local c = {}
        for field, value in pairs(layer) do c[field] = value end
        copy[k] = c
    end
    local sampler = curve_lib.new_sampler(curve, lib.SAMPLE_STEP)
    return {
        stage = sampler and "sample" or "done",
        layers = copy,
        follow = has_rails and follow or nil,
        smoothing = has_rails and follow or nil,
        world = reads and surface and force and existing_track.new(surface, force) or nil,
        closed = curve_lib.is_closed(curve),
        sampler = sampler,
        points = {},
        source = curve_lib.snapshot(curve),
        frames = {},
        index = {},
        reach = {},
        cursor = 1,
        last_tangent = nil,
        bands = {},
        umin = 0,
        umax = 0,
        seen = {},
        occupied = {},
        spaced = {},
        spaced_cursor = 1,
        walk = nil,
        outer_plus = 0,
        outer_minus = 0,
        last_warning = nil,
        plan = {
            entities = {}, tiles = {}, unsupported = {}, skipped = 0,
            length = 0, counts = {}, extra_counts = {}, chains = {}, links = {}, gaps = 0, unpowered = 0, unfed = 0, broken = 0, warnings = {},
            unpowered_at = {}, unfed_at = {}, broken_at = {}, unsignalled = 0, unsignalled_at = {}, unconnected = 0, unconnected_at = {}, removed = 0, removed_at = {},
            closed = curve_lib.is_closed(curve),
            done = sampler == nil,
        },
    }
end

local STAGES = {
    sample = curve_stages.stage_sample,
    tangents = curve_stages.stage_tangents,
    fill = curve_stages.stage_fill,
    normals = curve_stages.stage_normals,
    bands = bands.stage_bands,
    bends = bands.stage_bends,
    guide = guide.stage_guide,
    rails = track.stage_rails,
    connect = track.stage_connect,
    signals = track.stage_signals,
    rasterize = raster.stage_rasterize,
    paths = lines.stage_paths,
    joins = joins.stage_joins,
    spaced = spaced.stage_spaced,
}

--- What a finished job keeps: the rest is working data.
lib.KEEP_WHEN_DONE = { stage = true, layers = true, closed = true, points = true, plan = true }

--- Do up to about `budget` units of work.
--- @param job PlannerJob
--- @param budget number
--- @param until_stage PlannerStage|nil  # stop once this stage is reached (e.g. "tangents" = samples only)
--- @return boolean done, number used
function lib.step(job, budget, until_stage)
    local used = 0
    while job.stage ~= "done" and job.stage ~= until_stage and used < budget do
        used = used + STAGES[job.stage](job, budget - used)
    end
    if job.stage == "done" and not job.plan.done then
        if job.foreign and job.foreign[1] then
            job.plan.foreign_from = #job.plan.entities + 1
            for _, entity in ipairs(job.foreign) do table.insert(job.plan.entities, entity) end
        end
        local world = job.world
        if world then job.plan.track_read = { chunks = world.chunks, hash = world.hash, found = world.found } end
        job.plan.done = true
        -- Working data is no longer needed (it would stay in the save); keep
        -- `points` for drawing the curve.
        for field in pairs(job) do
            if not lib.KEEP_WHEN_DONE[field] then job[field] = nil end
        end
    end
    return job.stage == "done", used
end

--- Rough share of the work done, 0..1, for progress display.
--- @param job PlannerJob
--- @return number
function lib.progress(job)
    local stage = job.stage
    if stage == "done" then return 1 end
    if stage == "sample" then return 0.02 end
    local n = math.max(1, #job.frames)
    if stage == "tangents" or stage == "fill" or stage == "normals" or stage == "bands" or stage == "guide" then return 0.05 end
    if stage == "bends" then return 0.05 + 0.05 * job.cursor / n end
    if stage == "rails" or stage == "connect" or stage == "signals" then return 0.1 end
    if stage == "rasterize" then return 0.1 + 0.7 * job.cursor / n end
    if stage == "paths" or stage == "joins" then return 0.8 end
    local spaced = math.max(1, #job.spaced)
    local within = job.walk and job.walk.i / n or 0
    return 0.8 + 0.2 * ((job.spaced_cursor - 1) + within) / spaced
end

--- How far a layer's pattern goes before it repeats, in tiles: what's placed looks
--- the same moved by this. Nil: it never does (scattered mines).
--- @param layer Layer
--- @return integer|nil
local function period(layer)
    if layer.type == "straight-rail" then return 2 end -- (the rail grid)
    if layer.type == "land-mine" then return layer.pattern == "grid" and (layer.mine_spacing or 3) or nil end
    return math.max(1, 2 * math.abs(layer.checkerboard or 0))
end

--- Whether a plan with these layers, moved by (x, y), is what planning there gives.
--- @param layers table<integer, Layer>
--- @param x number
--- @param y number
--- @return boolean
function lib.can_shift(layers, x, y)
    if x == 0 and y == 0 then return true end
    for _, layer in pairs(layers) do
        local tiles = period(layer)
        if not tiles or x % tiles ~= 0 or y % tiles ~= 0 then return false end
    end
    return true
end

--- Work units per item moved by lib.shift.
lib.SHIFT_COST = 0.1

--- @class PlanShift
--- @field x integer
--- @field y integer
--- @field list integer|nil  # which of the plan's lists it's at
--- @field at integer|nil    # ... and the last item moved in it

--- Move a finished job's samples and plan by (move.x, move.y), up to `budget`; call
--- it until it's done. See lib.can_shift.
--- @param job PlannerJob
--- @param move PlanShift
--- @param budget number
--- @return boolean done, number used
function lib.shift(job, move, budget)
    local plan, x, y, used = job.plan, move.x, move.y, 0
    local lists = { job.points, plan.tiles, plan.entities, plan.warnings, plan.unpowered_at, plan.unfed_at, plan.broken_at, plan.unsignalled_at, plan.unconnected_at }
    -- (nothing to remove: a plan near existing track is made again instead, jobs.lua)
    move.list, move.at = move.list or 1, move.at or 0
    while lists[move.list] and used < budget do
        move.at = move.at + 1
        local list = lists[move.list]
        local item = list[move.at]
        if not item then
            move.list, move.at = move.list + 1, 0
        elseif item.position then
            -- (new tables: some may be shared)
            item.position = { x = item.position.x + x, y = item.position.y + y }
            local track = item.track
            if track then
                item.track = { from = { x = track.from.x + x, y = track.from.y + y }, to = { x = track.to.x + x, y = track.to.y + y } }
            end
        elseif list == job.points then
            list[move.at] = { x = item.x + x, y = item.y + y }
        else
            item.x, item.y = item.x + x, item.y + y
        end
        used = used + lib.SHIFT_COST
    end
    return lists[move.list] == nil, used
end

--- Plan in one go (tests, debugging).
--- @param curve Curve
--- @param layers table<integer, Layer>
--- @param follow integer|nil
--- @param surface LuaSurface|nil
--- @param force LuaForce|nil
--- @return BuildPlan
function lib.plan(curve, layers, follow, surface, force)
    local job = lib.new_job(curve, layers, follow, surface, force)
    lib.step(job, math.huge)
    return job.plan
end

return lib

