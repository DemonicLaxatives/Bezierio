--- Keeps the actions of one build together in the undo stack, although the build
--- is spread over many ticks and the player may do other things in between; and
--- undoes / redoes a large build over many ticks.
---
--- The engine undoes a whole item in one tick, about 1.5 µs per action (bench-undo),
--- so a large build is recorded as several items in a row, with one id. The player
--- undoes the first; lib.notice sees it, and lib.step undoes the rest, one per
--- tick (redo likewise). The map setting bezierio-spread-undo turns all that off.
---
--- Undo items are addressed by position from the top of the stack (1 = latest),
--- and the stack holds at most 100: once full, a new item drops the oldest, so
--- its size says nothing. The build's items are found by a tag on their first action
--- instead (`bezierio_build`: the build's id, #, and what tells the item from its others), looked for from where the newest was last seen (items
--- the player adds push it down). To tell a new item from the one that was on top, the
--- top one gets a `bezierio_seen` tag before an action that may start ours.
local state = require("scripts.state")

local lib = {}

--- @class UndoTracking
--- @field id string|nil       # the newest item's tag, once there is one
--- @field at integer|nil      # where the newest was last seen, from the top
--- @field starting boolean|nil  # the next action may start an item of ours
--- @field limit number        # actions per item
--- @field max_items integer
--- @field items integer       # started so far
--- @field count integer       # actions in the newest

--- @class UndoJob  # the rest of a build being undone or redone
--- @field id string  # the build's
--- @field redo boolean

--- @class UndoSeen  # a player's stacks when last looked at
--- @field undo integer         # how many items
--- @field redo integer
--- @field top_undo string|nil  # the tag of the first, when it's a build's
--- @field top_redo string|nil

--- The most undo items a build may take (of the 100 a player has).
lib.MAX_ITEMS = 25

--- Builds aren't split into items smaller than this: about one tick's default work
--- budget (jobs.lua).
lib.MIN_ACTIONS = 1000

local OURS, SEEN = "bezierio_build", "bezierio_seen"

--- @return boolean
function lib.enabled()
    return settings.global["bezierio-spread-undo"].value == true
end

--- A tag of an item's first action. (An item another mod emptied has none, and
--- asking for its tags is an error.)
--- @param stack LuaUndoRedoStack
--- @param which "undo"|"redo"
--- @param item integer
--- @param name string
--- @return any  # a string for OURS, true for SEEN
local function tag(stack, which, item, name)
    local ok, value = pcall(which == "undo" and stack.get_undo_tag or stack.get_redo_tag, item, 1, name)
    return ok and value or nil
end

--- @param stack LuaUndoRedoStack
--- @param which "undo"|"redo"
--- @param item integer
--- @param name string
--- @param value AnyBasic
--- @return boolean  # false: the item is empty, or there's none
local function set_tag(stack, which, item, name, value)
    return (pcall(which == "undo" and stack.set_undo_tag or stack.set_redo_tag, item, 1, name, value))
end

--- The id of the build an item is of, from its tag.
--- @param item string|nil
--- @return string|nil
local function build_of(item)
    return item and string.match(item, "^[^#]*")
end

--- @param player LuaPlayer
--- @param planned integer  # about how many actions the build will take
--- @return UndoTracking
function lib.new(player, planned)
    local max_items = lib.enabled() and state.setting(player.index, "undo_items") or 1
    return { limit = math.max(lib.MIN_ACTIONS, math.ceil(planned / max_items)), max_items = max_items, items = 0, count = 0 }
end

--- `undo_index` to pass with the next action.
--- @param tracking UndoTracking
--- @param player LuaPlayer
--- @return integer
function lib.index(tracking, player)
    local stack = player.undo_redo_stack
    local n = stack.get_undo_item_count()
    if tracking.id then
        local found
        for i = math.min(tracking.at or 1, n), n do
            if i >= 1 and tag(stack, "undo", i, OURS) == tracking.id then
                found = i
                break
            end
        end
        if found then
            tracking.at = found
            -- (with something of the player's above it, a new item would go on top of
            -- that and split the build in two: the full one takes the rest)
            if found > 1 or tracking.count < tracking.limit or tracking.items >= tracking.max_items then
                tracking.starting = nil
                return found
            end
        else
            -- undone (or dropped off the bottom): start afresh, with a new id
            tracking.id, tracking.at, tracking.items, tracking.count = nil, nil, 0, 0
        end
    end
    -- No item yet, or the newest is full: this action starts one, on top of what's there now.
    set_tag(stack, "undo", 1, SEEN, true)
    tracking.starting = true
    return 0
end

--- Call after the action: notices when it started an item of ours.
--- @param tracking UndoTracking
--- @param player LuaPlayer
--- @param actions integer  # how many it was
function lib.after(tracking, player, actions)
    if tracking.starting then
        local stack = player.undo_redo_stack
        if stack.get_undo_item_count() == 0 or tag(stack, "undo", 1, SEEN) then return end
        local id = (build_of(tracking.id) or (game.tick .. ":" .. player.index)) .. "#" .. tracking.items + 1
        if not set_tag(stack, "undo", 1, OURS, id) then return end
        tracking.id, tracking.at, tracking.starting = id, 1, nil
        tracking.items, tracking.count = tracking.items + 1, 0
    end
    tracking.count = tracking.count + actions
end

-- Undoing and redoing ---------------------------------------------------------------

--- Remember the player's stacks, for lib.notice.
--- @param player LuaPlayer
--- @param work Work
function lib.remember(player, work)
    if not lib.enabled() then
        work.undo_seen = nil
        return
    end
    local stack = player.undo_redo_stack
    local undo, redo = stack.get_undo_item_count(), stack.get_redo_item_count()
    work.undo_seen = {
        undo = undo, redo = redo,
        top_undo = undo > 0 and tag(stack, "undo", 1, OURS) or nil,
        top_redo = redo > 0 and tag(stack, "redo", 1, OURS) or nil,
    }
end

--- Did the player undo or redo an item of a build since lib.remember? Then the rest
--- follows (also while a job runs, which this speeds up or turns round). Told from the
--- stacks, as items moved from the top of one to the other: for the game's events every
--- action of whatever is undone is copied, which can take longer than undoing it.
--- @param player LuaPlayer
--- @param work Work
function lib.notice(player, work)
    local seen, stack = work.undo_seen, player.undo_redo_stack
    if not seen or not lib.enabled() then return end
    local undo, redo = stack.get_undo_item_count(), stack.get_redo_item_count()
    local redone = redo < seen.redo
    -- (none left to redo: more likely a new action, which clears them)
    if (undo == seen.undo and redo == seen.redo) or (redone and redo == 0) then return end
    local from, to = "undo", "redo"
    local gone, moved, was = seen.undo - undo, redo - seen.redo, seen.top_undo
    if redone then from, to, gone, moved, was = to, from, seen.redo - redo, undo - seen.undo, seen.top_redo end
    if not was or moved < 1 then return end
    local top = tag(stack, from, 1, OURS)
    if top == was then return end -- (still there: something newer was undone)
    -- A build's items are all in a row: with more of it left, all that moved was the build's.
    -- Without, that's sure of the first only, and only if the engine skipped none.
    local id, more = build_of(was) --[[@as string]], build_of(top) == build_of(was)
    if not more and gone ~= moved then return end
    -- The engine drops an item's tags when it moves to the other stack.
    -- (the first to move is deepest now; several in a tick: tags of their own, from its)
    for i = more and 1 or moved, moved do set_tag(stack, to, i, OURS, i == moved and was or was .. "." .. i) end
    work.undo = { id = id, redo = redone }
end

--- Undo or redo one more item of the build in work.undo; the job ends when the next
--- isn't the build's.
--- @param player LuaPlayer
--- @param work Work
function lib.step(player, work)
    local job, stack = work.undo --[[@as UndoJob]], player.undo_redo_stack
    local from, to = "undo", "redo"
    if job.redo then from, to = to, from end
    if not lib.enabled() or build_of(tag(stack, from, 1, OURS)) ~= job.id then
        work.undo = nil
        return
    end
    local count = job.redo and stack.get_redo_item_count or stack.get_undo_item_count
    local before, ids = count(), {}
    for i = 1, before do ids[i] = tag(stack, from, i, OURS) end
    local applied = stack[from]()
    local id = ids[before - count()]
    if applied and id then set_tag(stack, to, 1, OURS, id) end
    -- An item with nothing left to undo (its ghosts are gone) is skipped, and the
    -- next one applied in its place: if that was something else, it's put back.
    local ours = build_of(id) == job.id
    if applied and not ours then
        stack[to]()
        if id then set_tag(stack, from, 1, OURS, id) end
    end
    if not applied or not ours then work.undo = nil end
end

-- With the ticks paused ----------------------------------------------------------------

--- The map editor can pause the ticks, and then nothing above runs: there the events
--- tell, and all of the build is undone or redone at once.
--- @param e EventData.on_undo_applied|EventData.on_redo_applied
local function on_applied(e)
    if not game.tick_paused then return end
    local player = game.get_player(e.player_index) --[[@as LuaPlayer]]
    local work = state.get(e.player_index).work
    lib.notice(player, work)
    if work.undo then
        lib.listen(false) -- (not to our own calls)
        while work.undo do lib.step(player, work) end
        lib.listen()
    end
    lib.remember(player, work)
end

--- Listen while someone is in the map editor only (see lib.notice for why), and the
--- map setting is on. On loading
--- a save too, as every machine must listen to the same events.
--- @param on boolean|nil  # false: not now
function lib.listen(on)
    local handler = on ~= false and storage.in_editor and lib.enabled() and on_applied or nil
    script.on_event(defines.events.on_undo_applied, handler)
    script.on_event(defines.events.on_redo_applied, handler)
end

--- Someone entered or left the map editor.
function lib.editor_toggled()
    storage.in_editor = nil
    for _, player in pairs(game.players) do
        if player.physical_controller_type == defines.controllers.editor then storage.in_editor = true end
    end
    lib.listen()
end

script.on_event(defines.events.on_player_toggled_map_editor, lib.editor_toggled)

return lib
