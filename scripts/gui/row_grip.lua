--- Rows dragged by a grip and dropped on another row: the layer list and the managers.
---
--- The game has no drag events for rows (LuaGuiElement.drag_target moves the whole
--- window), but this can be told from the hover events. It isn't documented: seen in
--- the real client, 2.1. An empty-widget raises on_gui_click when the button goes
--- down. While it's held, only the grip itself raises hover events. When it's let go,
--- the element under the mouse raises on_gui_hover, then the grip on_gui_leave: its
--- second in a row, if the mouse had left it. After a plain click the grip raises
--- on_gui_leave once, and the next elements theirs.
---
--- A list's group (interactions.lua) has the actions `grab` (the press on a grip, which
--- calls lib.start) and `drop`.
local state = require("scripts.state")

local lib = {}

--- @class RowDrag
--- @field group string        # the list's group
--- @field grip integer        # the pressed grip's element index
--- @field id integer          # its row: a node's id, a layer's index
--- @field left true|nil       # the mouse is off the grip
--- @field over {id: integer, into: boolean|nil}|nil  # the row under the mouse

--- The tags that make an element a part of a row, for rows to be dropped on.
--- @param tags table           # added to these
--- @param group string
--- @param id integer
--- @param into boolean|nil     # dropped here: into this folder, not beside it
--- @return table tags
function lib.target(tags, group, id, into)
    tags.row = { group = group, id = id, into = into }
    return tags
end

--- @param parent LuaGuiElement
--- @param name string
--- @param group string
--- @param id integer
--- @param tooltip string
function lib.add(parent, name, group, id, tooltip)
    parent.add {
        type = "empty-widget", name = name, style = "bezierio_row_grip", tooltip = { "tooltip." .. tooltip },
        tags = lib.target({ group = group, action = "grab" }, group, id), raise_hover_events = true,
    }
end

--- A grip was pressed.
--- @param e EventData.on_gui_click
--- @return integer id  # its row
function lib.start(e)
    local row = e.element.tags.row --[[@as table]]
    state.ui(e.player_index).row_drag = { group = row.group, grip = e.element.index, id = row.id }
    return row.id
end

--- @param drag RowDrag
--- @param element LuaGuiElement
function lib.hover(drag, element)
    if element.index == drag.grip then
        drag.left, drag.over = nil, nil
    else
        local row = element.tags.row --[[@as table|nil]]
        drag.over = row and row.group == drag.group and { id = row.id, into = row.into } or nil
    end
end

--- @param drag RowDrag
--- @param element LuaGuiElement
--- @return boolean over  # the drag ended: dropped on drag.over, if that's set
function lib.leave(drag, element)
    if element.index ~= drag.grip then -- (it wasn't held: just clicked)
        drag.over = nil
        return true
    end
    if drag.left then return true end
    drag.left = true
    return false
end

return lib
