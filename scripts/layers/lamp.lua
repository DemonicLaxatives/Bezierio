local common = require("scripts.layers.common")
local colormap_data = require("scripts.colormap_data")

--- Lamps, spaced along the middle of their band, in one colour set as RGB, a
--- cyclic colormap repeating along the curve (its length and phase set), or a
--- colormap stretched once over the whole curve. Optionally always on.
--- @type LayerType

--- Hue (0..1) to a fully saturated colour.
--- @param h number
--- @return Color
local function hue(h)
    local function f(n)
        local k = (n + h * 6) % 6
        return 1 - math.max(0, math.min(k, 4 - k, 1))
    end
    return { r = f(5), g = f(3), b = f(1) }
end

--- A sampled colormap (colormap_data) at t (0..1), between its samples.
--- @param name string
--- @param t number
--- @return Color
local function sample(name, t)
    local samples = colormap_data[name] or colormap_data.viridis
    local x = math.max(0, math.min(1, t)) * (#samples - 1)
    local i = math.min(#samples - 2, math.floor(x)) -- (t = 1: the last pair, at its end)
    local f = x - i
    local a, b = samples[i + 1], samples[i + 2]
    return { r = a[1] + (b[1] - a[1]) * f, g = a[2] + (b[2] - a[2]) * f, b = a[3] + (b[3] - a[3]) * f }
end

--- Cyclic colormaps, in menu order (labels: bezierio-cyclic-colormap.<name>). Rainbow
--- goes round the hues; twilight is cyclic itself; the others are sequential maps
--- there and back (end to end, then back to the start).
local CYCLIC = { "rainbow", "twilight", "viridis", "plasma", "inferno", "magma", "cividis", "turbo" }

--- Colormaps stretched over the curve, in menu order (labels:
--- bezierio-stretched-colormap.<name>). Rainbow runs from red to violet.
local STRETCHED = { "viridis", "plasma", "inferno", "magma", "cividis", "turbo", "coolwarm", "spectral", "rainbow" }

--- A cyclic colormap at t (any number: one cycle per unit).
--- @param name string
--- @param t number
--- @return Color
local function cyclic(name, t)
    t = t % 1
    if name == "rainbow" then return hue(t) end
    if name == "twilight" then return sample(name, t) end
    return sample(name, 1 - math.abs(2 * t - 1))
end

--- A stretched colormap at t (0: the start of the curve, 1: its end).
--- @param name string
--- @param t number
--- @return Color
local function stretched(name, t)
    t = math.max(0, math.min(1, t))
    if name == "rainbow" then return hue(t * 5 / 6) end
    return sample(name, t)
end

--- The RGB colour a layer sets (sliders 0..255, white when unset).
--- @param layer Layer
--- @return Color
local function rgb(layer)
    return {
        r = (layer.color_red or 255) / 255,
        g = (layer.color_green or 255) / 255,
        b = (layer.color_blue or 255) / 255,
    }
end

--- A cyclic lamp's colour, `arc` tiles along the curve: the cycle repeats every
--- cycle_length tiles, starting cycle_phase percent of the way into it.
--- @param layer Layer
--- @param arc number
--- @return Color
local function cyclic_at(layer, arc)
    return cyclic(layer.cyclic_colormap or "rainbow", arc / (layer.cycle_length or 64) + (layer.cycle_phase or 0) / 100)
end

--- Bars in the preview strip: with a cyclic colormap, the first lamps along the
--- curve (a long cycle shows only its start); stretched, the whole map.
local PREVIEW_SEGMENTS = 24

--- What the preview swatch shows: the colour; the first lamps' colours (one every
--- spacing tiles from the start, as the planner aims them); or the stretched map
--- from the start of the curve to its end.
--- @param layer Layer
--- @return Color[]
local function preview(layer)
    local colors = {}
    if layer.color == "cyclic" then
        local spacing = math.max(1, layer.spacing or 1)
        for i = 1, PREVIEW_SEGMENTS do colors[i] = cyclic_at(layer, (i - 1) * spacing) end
    elseif layer.color == "stretched" then
        for i = 1, PREVIEW_SEGMENTS do
            colors[i] = stretched(layer.stretched_colormap or "viridis", (i - 1) / (PREVIEW_SEGMENTS - 1))
        end
    else
        colors[1] = rgb(layer)
    end
    return colors
end

--- Lamp colours before they were RGB values or colormaps (0.2.3 and older): the
--- named colours, 0..255 ("default", the lamp's own colour: white). Saves are
--- converted by migrations/0.2.4.lua; this is for export strings and blueprints.
local LEGACY_COLORS = {
    default = { 255, 255, 255 }, white = { 255, 255, 255 }, grey = { 140, 140, 140 }, black = { 13, 13, 13 },
    red = { 255, 26, 26 }, orange = { 255, 128, 26 }, amber = { 255, 217, 51 }, green = { 51, 217, 51 },
    teal = { 51, 204, 191 }, blue = { 26, 77, 179 }, sky = { 89, 179, 255 }, violet = { 128, 0, 255 },
    magenta = { 230, 51, 204 }, crimson = { 128, 0, 51 },
}

--- An imported layer's settings in the old form, in the current one: a named
--- colour as its RGB values, the rainbow as the cyclic colormap "rainbow".
--- @param entry table  # a layer from export data
local function upgrade(entry)
    if entry.color == "rainbow" then
        entry.color, entry.cyclic_colormap = "cyclic", "rainbow"
        entry.cycle_length, entry.rainbow_length = entry.rainbow_length, nil
    elseif type(entry.color) == "string" and LEGACY_COLORS[entry.color] then
        local rgb = LEGACY_COLORS[entry.color]
        entry.color = "rgb"
        entry.color_red, entry.color_green, entry.color_blue = rgb[1], rgb[2], rgb[3]
    end
end

--- @param layer Layer
--- @return boolean
local function is_rgb(layer) return layer.color ~= "cyclic" and layer.color ~= "stretched" end
--- @param layer Layer
--- @return boolean
local function is_cyclic(layer) return layer.color == "cyclic" end
--- @param layer Layer
--- @return boolean
local function is_stretched(layer) return layer.color == "stretched" end

--- One of the colour sliders (0..255), shown when the colour is set as RGB.
--- @param name string
--- @return LayerField
local function channel(name)
    return { name = name, widget = "slider", min = 0, max = 255, default = 255, visible_if = is_rgb }
end

return {
    name = "lamp",
    entity_types = { "lamp" },
    placement = "spaced",
    output = "entity",
    priority = 30,
    fields = {
        common.spacing(function() return 32 end, function() return 4 end),
        {
            name = "color", widget = "choice", options = { "rgb", "cyclic", "stretched" },
            label_prefix = "bezierio-lamp-color", default = "rgb",
        },
        channel("color_red"),
        channel("color_green"),
        channel("color_blue"),
        {
            name = "cyclic_colormap", widget = "choice", options = CYCLIC,
            label_prefix = "bezierio-cyclic-colormap", default = "rainbow", visible_if = is_cyclic,
        },
        { name = "cycle_length", widget = "slider", min = 8, max = 512, default = 64, visible_if = is_cyclic },
        { name = "cycle_phase", widget = "slider", min = 0, max = 99, default = 0, visible_if = is_cyclic },
        {
            name = "stretched_colormap", widget = "choice", options = STRETCHED,
            label_prefix = "bezierio-stretched-colormap", default = "viridis", visible_if = is_stretched,
        },
        { name = "color_preview", widget = "swatch", colors = preview },
        { name = "always_on", widget = "checkbox", default = false },
    },
    --- @param layer Layer
    --- @param entity PlannedEntity
    --- @param info PlacementInfo
    decorate = function(layer, entity, info)
        if layer.color == "cyclic" then
            entity.color = cyclic_at(layer, info.arc or 0)
        elseif layer.color == "stretched" then
            entity.color = stretched(layer.stretched_colormap or "viridis", info.along or 0)
        else
            entity.color = rgb(layer)
        end
        if layer.always_on then entity.always_on = true end
    end,
    upgrade = upgrade,
    cyclic = cyclic,
    stretched = stretched,
    CYCLIC = CYCLIC,
    STRETCHED = STRETCHED,
    PREVIEW_SEGMENTS = PREVIEW_SEGMENTS,
}
