local common = require("scripts.layers.common")

--- Electric turrets (laser, tesla), spaced along the middle of their band. Ones
--- that can't turn all the way round face outward or inward.
--- @type LayerType
return {
    name = "electric-turret",
    entity_types = { "electric-turret" },
    placement = "spaced",
    output = "entity",
    priority = 50,
    fields = {
        common.turret_spacing,
        common.facing,
        common.priority_targets,
        common.ignore_unprioritised,
    },
    init = common.init_turret,
    decorate = common.decorate_turret,
}
