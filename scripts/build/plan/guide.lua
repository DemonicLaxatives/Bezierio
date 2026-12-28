--- Planner: the guide stage, for presets that follow the rails (planner.new_job's
--- `follow`). One track is fitted along the curve, and the frames are made anew along
--- it, so everything after (rails, bands, lines, spaced layers) is laid out from the
--- track instead of the curve as drawn. Distances are then geometry.square_distance's:
--- what tracks beside each other keep (rails.parallel).
local geometry = require("scripts.build.geometry")
local registry = require("scripts.layers.registry")
local rails = require("scripts.build.rails")
local bands = require("scripts.build.plan.bands")
local C = require("scripts.build.plan.common")

local lib = {}

--- @class Guide
--- @field drawn RailLine     # the curve
--- @field line RailLine|nil  # ... rounded where rails can't turn as tightly
--- @field fit RailFit        # the track along it
--- @field widened RailFit|nil  # the one leaving room for every track, when that one strayed (`fit`: one without)
--- @field opts table         # the fit's options
--- @field piece integer      # next piece to make frames along
--- @field at integer         # next sample of `drawn` to compare the track with
--- @field away {x: number, y: number, d: number}|nil  # the furthest from it in the stretch the track is away from the curve

--- Whether the track didn't get to the end of the curve, or round the loop.
--- @param job PlannerJob
--- @param fit RailFit
--- @return boolean
local function lost(job, fit) return fit.stalled or (job.closed and not fit.closed) or false end

--- How badly a fit went: worst if it got lost, else its ends off the line.
--- @param job PlannerJob
--- @param fit RailFit
--- @return number
local function trouble(job, fit) return lost(job, fit) and math.huge or #fit.off end

--- @param job PlannerJob
--- @return Guide
local function new_guide(job)
    local need, ramps = { [1] = 0, [-1] = 0 }, false
    -- (all rail layers, those not placed too: placing one or not moves nothing else)
    for _, band in ipairs(bands.bands(job.layers, true)) do
        local layer, d = band.layer, (band.lo + band.hi) / 2
        if registry.type_of(layer).placement == "rail" then
            need[1], need[-1] = math.max(need[1], d), math.max(need[-1], -d)
            ramps = ramps or (layer.elevated == true and layer.can_elevate == true and layer.ramps ~= false and not job.closed)
        end
    end
    local opts = { elevated = ramps, ramps = ramps, smoothing = job.follow, need = need }
    local line = C.line_at(job, 0)
    rails.round_line(line)
    return { drawn = C.line_at(job, 0), line = line, opts = opts, fit = rails.new_fit(line, opts), piece = 1, at = 1 }
end

--- The frames along a piece: a cubic between its ends, along their headings.
--- @param job PlannerJob
--- @param piece RailPiece
--- @return number used
local function add_frames(job, piece)
    local frames, a, b = job.frames, piece.from, piece.goal
    local dx, dy = b.x - a.x, b.y - a.y
    local len = math.sqrt(dx * dx + dy * dy)
    local ax, ay = rails.heading(a.direction)
    local bx, by = rails.heading(b.direction)
    ax, ay, bx, by = ax * len, ay * len, bx * len, by * len
    local n = math.ceil(len / C.SAMPLE_STEP)
    for k = frames[1] and 1 or 0, n do
        local t = k / n
        local s = t * t * (3 - 2 * t)
        local p = { x = a.x + s * dx + t * (1 - t) * ((1 - t) * ax - t * bx), y = a.y + s * dy + t * (1 - t) * ((1 - t) * ay - t * by) }
        local ds = 6 * t * (1 - t)
        local da, db = (1 - t) * (1 - 3 * t), t * (3 * t - 2)
        local tx, ty = ds * dx + da * ax + db * bx, ds * dy + da * ay + db * by
        local tl = math.sqrt(tx * tx + ty * ty)
        -- (n and w come with finish_frame; the rest is grid_distance_near's, not used here)
        ---@diagnostic disable-next-line: missing-fields
        local f = { p = p, t = { x = tx / tl, y = ty / tl } } --[[@as CurveFrame]]
        geometry.finish_frame(f)
        frames[#frames + 1] = f
        geometry.index_add(job.index, frames, #frames)
        local last = frames[#frames - 1]
        if last then job.plan.length = job.plan.length + math.sqrt((p.x - last.p.x) ^ 2 + (p.y - last.p.y) ^ 2) end
    end
    return n * C.COST.frame
end

--- Compare the next sample of the curve as drawn with the track: a warning for each
--- stretch the track is further away from than it may stray, where it's furthest.
--- @param job PlannerJob
--- @param guide Guide
--- @return number used
local function check_sample(job, guide)
    local drawn, i, frames = guide.drawn, guide.at, job.frames
    local c = { x = drawn.xs[i], y = drawn.ys[i] }
    local j, d2 = geometry.nearest_frame(frames, job.index, c)
    -- (an open track may start and end a little short of the curve)
    local beyond = not job.closed and (j == 1 or j == #frames)
    local far = not beyond and d2 > guide.fit.tolerance ^ 2
    if far and (not guide.away or d2 > guide.away.d) then guide.away = { x = c.x, y = c.y, d = d2 } end
    if guide.away and (not far or i == drawn.n) then
        C.warn_bend(job.plan, guide.away)
        guide.away = nil
    end
    guide.at = i + 1
    return C.COST.cell
end

--- @param job PlannerJob
--- @param budget number
local function stage_guide(job, budget)
    local used = 0
    if not job.guide then
        job.guide = new_guide(job)
        used = used + job.guide.line.n
    end
    local guide = job.guide --[[@as Guide]]
    while guide.line and used < budget do
        used = used + rails.step(guide.fit, guide.line, job.closed)
        if guide.fit.done then
            local ruled = guide.widened
            if not ruled and trouble(job, guide.fit) > 0 then
                -- A bend too tight for every track beside this one: is it better off
                -- without room for them? (Those that don't fit are fitted on their own.)
                guide.widened, guide.opts.need = guide.fit, nil
                guide.fit = rails.new_fit(guide.line, guide.opts)
            else
                if ruled and trouble(job, ruled) <= trouble(job, guide.fit) then guide.fit = ruled end
                guide.widened, guide.line = nil, nil
                local fit = guide.fit
                -- (shorter than a piece of track, or that got lost: laid out from the curve)
                if not fit.pieces[1] or lost(job, fit) then
                    job.follow, job.guide = nil, nil
                    job.stage, job.cursor = "bends", 1
                    return used
                end
                job.frames, job.index, job.plan.length = {}, {}, 0
            end
        end
    end
    while not guide.line and used < budget do
        local piece = guide.fit.pieces[guide.piece]
        if piece then
            used = used + add_frames(job, piece)
            guide.piece = guide.piece + 1
        elseif guide.at <= guide.drawn.n then
            used = used + check_sample(job, guide)
        else
            for _, off in ipairs(guide.fit.off) do C.warn_bend(job.plan, off) end
            job.stage, job.cursor = "rails", 1
            break
        end
    end
    return used
end

lib.stage_guide = stage_guide

return lib
