--- The presets every player gets, in the folder "Built-in": the data of a preset's
--- export string (presets.to_data; the export window's Plain JSON shows it), without
--- its format and version. They're read like an import, so items a game doesn't have
--- leave their layers empty.
return {
    {
        name = "early-game wall",
        description = "Gun turrets behind a stone wall, fed with ammo by inserters from a belt. Small poles power the inserters.",
        layers = {
            { idx = -3, item = "transport-belt", quality = "normal", offset = 0, lines = 1, line_gap = 0, flow = "forward", undergrounds = false },
            { idx = -2, item = "small-electric-pole", quality = "normal", offset = 0, spacing = 6, smart = true, red_wire = false, green_wire = false },
            { idx = -1, item = "gun-turret", quality = "normal", offset = 1, spacing = 3, facing = "outward", inserter = "inserter", pipe_feed = false, ammo_count = 10 },
            { idx = 0, item = "stone-wall", quality = "normal", offset = 0, checkerboard = 0, radius = 2, gates = false },
            { idx = 1, item = "stone-wall", quality = "normal", offset = 1, checkerboard = 1, radius = 3, gates = true },
        },
    },
    {
        name = "mid-game wall",
        description = "Flamethrower turrets behind a stone wall, fed by a pipe. Medium poles and roboports for repairs.",
        layers = {
            { idx = -4, item = "roboport", quality = "normal", offset = 0, spacing = 25 },
            { idx = -3, item = "medium-electric-pole", quality = "normal", offset = 0, spacing = 9, smart = true, red_wire = true, green_wire = false },
            { idx = -2, item = "pipe", quality = "normal", offset = 0, lines = 1, line_gap = 1, undergrounds = false, pumps = false, pump_spacing = 318, flow = "forward" },
            { idx = -1, item = "flamethrower-turret", quality = "normal", offset = 3, spacing = 7, facing = "inward", inserter = "inserter", pipe_feed = true, ammo_count = 10 },
            { idx = 0, item = "stone-wall", quality = "normal", offset = 0, checkerboard = 0, radius = 2, gates = false },
            { idx = 1, item = "stone-wall", quality = "normal", offset = 1, checkerboard = 1, radius = 3, gates = true },
        },
    },
    {
        name = "railway",
        description = "Two tracks, one each way, with signals. Big poles and roboports between them.",
        follow_rails = true,
        smoothing = 2,
        layers = {
            { idx = -2, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
            { idx = -1, item = "roboport", quality = "normal", offset = 0, spacing = 33 },
            { idx = 0, item = "big-electric-pole", quality = "normal", offset = 0, spacing = 31, smart = true, red_wire = true, green_wire = true },
            { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
        },
    },
    -- What each release brought, by release, oldest first: in the folder "release
    -- showcase" in "Built-in". Players who have "Built-in" already get each release's
    -- once (presets.give_showcase).
    showcase = {
        {
            version = "v0.5.0",
            presets = {
                {
                    name = "walled double track",
                    description = "Two tracks, one each way, with walls right beside them. Shows Follow the rails: the walls stay unbroken through bends.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = -2, item = "stone-wall", quality = "normal", offset = 0, checkerboard = 0, radius = 1, gates = true },
                        { idx = -1, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 0, item = "big-electric-pole", quality = "normal", offset = 0, spacing = 30, smart = false, red_wire = false, green_wire = false },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 2, item = "stone-wall", quality = "normal", offset = 0, checkerboard = 0, radius = 1, gates = true },
                    },
                },
                {
                    name = "four tracks",
                    description = "Two tracks each way with pairs of belts between them. Shows Follow the rails: the tracks stay evenly spaced.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = -3, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = -2, item = "transport-belt", quality = "normal", offset = 0, lines = 2, line_gap = 0, flow = "backward", undergrounds = false },
                        { idx = -1, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 0, item = "transport-belt", quality = "normal", offset = 0, lines = 2, line_gap = 0, flow = "forward", undergrounds = false },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 2, item = "transport-belt", quality = "normal", offset = 0, lines = 2, line_gap = 0, flow = "forward", undergrounds = false },
                        { idx = 3, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 4, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                    },
                },
                {
                    name = "signalled main line",
                    description = "Two tracks, one each way. Shows Signal crossings: draw it across track you have, or across itself, and every crossing gets its signals.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = -1, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 6, signal_crossings = true, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 0, item = "big-electric-pole", quality = "normal", offset = 0, spacing = 30, smart = false, red_wire = false, green_wire = false },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 6, signal_crossings = true, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                    },
                },
                {
                    name = "connected main line",
                    description = "Two tracks, one each way. Shows Connect to track: draw it across track you have, or end it there, and trains can turn from each onto the other.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = -1, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 6, signal_crossings = true, connect_track = true, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                        { idx = 0, item = "big-electric-pole", quality = "normal", offset = 0, spacing = 30, smart = false, red_wire = false, green_wire = false },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 6, signal_crossings = true, connect_track = true, smoothing = 2, wall_gates = true, elevated = false, ramps = true },
                    },
                },
                {
                    name = "elevated main line",
                    description = "Two elevated tracks, one each way (needs the Elevated Rails mod). Shows Other level: draw it across ground track, and trains can change between them, over a ramp for every turn.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = 0, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 6, signal_crossings = true, connect_levels = "each", smoothing = 2, wall_gates = true, elevated = true, ramps = true },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 6, signal_crossings = true, connect_levels = "each", smoothing = 2, wall_gates = true, elevated = true, ramps = true },
                    },
                },
                {
                    name = "elevated main line, shared ramps",
                    description = "Two elevated tracks, one each way (needs the Elevated Rails mod). Shows Other level: draw it across ground track, and trains can change between them, over one ramp up and one down.",
                    follow_rails = true,
                    smoothing = 2,
                    layers = {
                        { idx = 0, item = "rail", quality = "normal", offset = 0, direction_of_travel = -1, signal_spacing = 6, signal_crossings = true, connect_levels = "shared", smoothing = 2, wall_gates = true, elevated = true, ramps = true },
                        { idx = 1, item = "rail", quality = "normal", offset = 0, direction_of_travel = 1, signal_spacing = 6, signal_crossings = true, connect_levels = "shared", smoothing = 2, wall_gates = true, elevated = true, ramps = true },
                    },
                },
            },
        },
    },
}
