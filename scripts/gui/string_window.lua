--- The import / export window (group = "strings"): a curve, preset or drawings
--- string to copy, or a box to paste one into. One at a time: opening another replaces it.
--- It becomes the opened GUI, so Esc closes it; the main window stays usable.
---
--- Exports are encoded strings, or plain JSON with the string_raw checkbox (kept
--- in ui.export_raw); imports take either.
---
--- A preset's export also has a button for a blueprint of it, like the preset
--- book's (preset_export_blueprint, run by the preset group).
---
--- Element names: curve_string / preset_string and string_raw (export),
--- curve_import_text / preset_import_text and curve_import_confirm /
--- preset_import_confirm (import, run by the curve and preset groups); for the
--- drawings, drawing_... (the drawing manager's marked row, with everything in it),
--- and presets_string (the preset manager's).
local curve_lib = require("scripts.curve.curve")
local drawings = require("scripts.drawings")
local export_string = require("scripts.export_string")
local presets = require("scripts.presets")
local state = require("scripts.state")
local window = require("scripts.gui.window")

local lib = {}

lib.NAME = "bezierio_string_window"

--- @alias StringKind "curve"|"preset"|"presets"|"drawing"  # presets: export only
--- @alias StringMode "export"|"import"

--- @param player LuaPlayer
--- @return LuaGuiElement|nil
function lib.get(player)
    return player.gui.screen[lib.NAME]
end

--- The toolbar buttons, and what each opens.
local BUTTONS = {
    curve_export = "curve_export", curve_import = "curve_import",
    preset_export = "preset_export", preset_import = "preset_import",
    preset_manager_export = "presets_export", preset_manager_import = "preset_import",
    drawing_export = "drawing_export", drawing_import = "drawing_import",
}

--- Show which one is open on the toolbar buttons (curve_export, preset_import, ...).
--- @param player LuaPlayer
local function sync_buttons(player)
    local frame = lib.get(player)
    local open = frame and frame.tags.kind .. "_" .. frame.tags.mode
    for name, shows in pairs(BUTTONS) do
        local button = window.find(player, name)
        if button then button.toggled = shows == open end
    end
end

--- The string to copy: encoded, or plain JSON (ui.export_raw).
--- @param player LuaPlayer
--- @param kind StringKind
--- @return string
local function string_for(player, kind)
    local controller = state.get(player.index)
    local raw = controller.ui.export_raw == true
    if kind == "curve" then
        return export_string.encode(curve_lib.to_data(state.curve(player.index)), raw)
    end
    if kind == "drawing" then
        return export_string.encode(drawings.to_data(controller, controller.ui.node or drawings.ROOT), raw)
    end
    if kind == "presets" then
        return export_string.encode(presets.tree_to_data(controller, controller.ui.preset_node or presets.ROOT), raw)
    end
    return presets.export(controller.presets[controller.ui.preset_index], raw)
end

--- @param player LuaPlayer
function lib.close_window(player)
    local frame = lib.get(player)
    if not frame then return end
    frame.destroy()
    sync_buttons(player)
    window.focus_main(player, state.ui(player.index))
end

--- @param player LuaPlayer
--- @param kind StringKind
--- @param mode StringMode
function lib.open(player, kind, mode)
    if lib.get(player) then lib.get(player).destroy() end
    local frame = player.gui.screen.add {
        type = "frame", name = lib.NAME, direction = "vertical", tags = { kind = kind, mode = mode },
    }
    local title_bar = frame.add { type = "flow", direction = "horizontal" }
    title_bar.style.horizontal_spacing = 6
    title_bar.add { type = "label", style = "frame_title", caption = { "titles." .. kind .. "-" .. mode }, ignored_by_interaction = true }
    local dragger = title_bar.add { type = "empty-widget", style = "draggable_space_header" }
    dragger.style.horizontally_stretchable = true
    dragger.style.height = 24
    dragger.style.minimal_width = 16
    dragger.drag_target = frame
    title_bar.add {
        type = "sprite-button",
        name = "string_close_button",
        style = "frame_action_button",
        sprite = "utility/close",
        tooltip = { "tooltip.close-window" },
        tags = { group = "strings", action = "close" },
        mouse_button_filter = { "left" },
    }

    local content = frame.add { type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding" }
    content.add { type = "label", caption = { "label." .. kind .. "-" .. mode } }
    local box = content.add {
        type = "text-box",
        name = kind .. (mode == "export" and "_string" or "_import_text"),
        text = mode == "export" and string_for(player, kind) or "",
    }
    box.word_wrap = true
    box.style.width = 420
    box.style.height = 160
    box.style.top_margin = 4
    if mode == "export" then
        local raw = content.add {
            type = "checkbox",
            name = "string_raw",
            caption = { "checkbox.export-raw" },
            tooltip = { "tooltip.export-raw" },
            state = state.ui(player.index).export_raw == true,
            tags = { group = "strings", action = "raw" },
        }
        raw.style.top_margin = 4
    end

    local buttons = frame.add { type = "flow", direction = "horizontal", style = "dialog_buttons_horizontal_flow" }
    buttons.add {
        type = "button",
        name = "string_cancel",
        caption = { mode == "export" and "button.string-close" or "button.layer-cancel" },
        style = "back_button",
        tags = { group = "strings", action = "close" },
    }
    local filler = buttons.add { type = "empty-widget", style = "draggable_space" }
    filler.style.horizontally_stretchable = true
    filler.style.height = 32
    filler.drag_target = frame
    if mode == "export" and kind == "preset" then
        buttons.add {
            type = "button",
            name = "preset_export_blueprint",
            caption = { "button.preset-export-blueprint" },
            tooltip = { "tooltip.preset-export-blueprint" },
            tags = { group = "preset", action = "export_blueprint" },
        }
    end
    if mode == "import" then
        buttons.add {
            type = "button",
            name = kind .. "_import_confirm",
            caption = { "button." .. kind .. "-import" },
            tooltip = kind == "curve" and { "tooltip.curve-import-confirm" } or nil,
            style = "confirm_button",
            tags = { group = kind, action = "import" },
        }
    end

    frame.force_auto_center()
    player.opened = frame
    box.focus()
    if mode == "export" then box.select_all() end
    sync_buttons(player)
end

--- Open it, or close it if this one is already open (the toolbar button again).
--- @param player LuaPlayer
--- @param kind StringKind
--- @param mode StringMode
function lib.toggle(player, kind, mode)
    local frame = lib.get(player)
    if frame and frame.tags.kind == kind and frame.tags.mode == mode then
        lib.close_window(player)
    else
        lib.open(player, kind, mode)
    end
end

--- The plain JSON checkbox (exporting): the box shows the other form, selected
--- to copy. Kept for the next export.
--- @param e EventData.on_gui_checked_state_changed
lib["raw"] = function(e)
    local player = game.get_player(e.player_index)
    local frame = player and lib.get(player)
    if not (player and frame) then return end
    state.ui(player.index).export_raw = e.element.state or nil
    local box = window.find(player, frame.tags.kind .. "_string")
    if not box then return end
    box.text = string_for(player, frame.tags.kind --[[@as StringKind]])
    box.focus()
    box.select_all()
end

--- The close button, or Cancel.
--- @param e EventData.on_gui_click
lib["close"] = function(e)
    local player = game.get_player(e.player_index)
    if player then lib.close_window(player) end
end

return lib
