--- A tree of folders, as the drawings and the presets are kept in: nodes by id, ROOT
--- the folder that holds everything. A folder has `children` (ids, in order), any
--- other node is a leaf. One row of its manager window is marked: new nodes go in
--- that folder, or in that leaf's.
---
--- tree.of(fields) gives the operations for one tree of a controller; `fields` says
--- where the controller keeps it.
local lib = {}

--- The folder that holds everything.
lib.ROOT = 1

--- @class TreeNode
--- @field id integer|nil          # (nil: not in the tree)
--- @field name string
--- @field parent integer|nil      # its folder (nil: ROOT)
--- @field children integer[]|nil  # a folder's nodes, in order (nil: a leaf)
--- @field collapsed true|nil      # a folder's rows are hidden in the manager

--- @class TreeFields
--- @field nodes string     # controller[nodes]: the nodes, by id
--- @field next string      # controller[next]: the next id
--- @field mark string      # controller.ui[mark]: the marked row (nil: ROOT)
--- @field new_folder fun(): table  # a folder's own fields, without children
--- @field closed string|nil  # controller[closed]: a folder that new nodes and copies don't go in, but in the root

--- @param list integer[]
--- @param id integer
--- @return integer|nil
local function index_of(list, id)
    for i, other in ipairs(list) do
        if other == id then return i end
    end
    return nil
end

--- Whether node a comes before node b in the tree's order (neither the root).
--- @param nodes table<integer, table>
--- @param a integer
--- @param b integer
--- @return boolean
local function is_above(nodes, a, b)
    local function first(folder)
        for _, id in ipairs(folder.children) do
            if id == a or id == b then return id end
            local found = nodes[id].children and first(nodes[id])
            if found then return found end
        end
        return nil
    end
    return first(nodes[lib.ROOT]) == a
end

--- A name no other in the list has: `base`, else `base 2`, `base 3`, ...
--- @param list {name: string}[]
--- @param base string
--- @return string
function lib.unique_name(list, base)
    local used = {}
    for _, item in ipairs(list) do used[item.name] = true end
    if not used[base] then return base end
    local n = 2
    while used[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

lib.MAX_NAME = 40

--- @param name any
--- @return string  # "": not a name
function lib.clean_name(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("[\r\n]", " ")
    if #name > lib.MAX_NAME then name = name:sub(1, lib.MAX_NAME) end
    return name
end

--- @param fields TreeFields
--- @return Tree
function lib.of(fields)
    --- @class Tree
    local tree = {}
    local NODES, NEXT, MARK = fields.nodes, fields.next, fields.mark

    --- An empty tree: just the root folder.
    --- @param controller Controller
    function tree.init(controller)
        local root = fields.new_folder()
        root.id, root.name, root.children = lib.ROOT, "", {}
        controller[NODES], controller[NEXT] = { [lib.ROOT] = root }, lib.ROOT + 1
    end

    --- @param controller Controller
    --- @param node TreeNode
    --- @return table|nil folder
    function tree.parent(controller, node)
        return node.parent and controller[NODES][node.parent]
    end

    --- Every leaf under a node (the node itself, if it's one), in the tree's order.
    --- @param controller Controller
    --- @param fn fun(leaf: table)
    --- @param id integer|nil  # default: all
    function tree.each(controller, fn, id)
        local node = controller[NODES][id or lib.ROOT]
        if not node then return end
        if not node.children then return fn(node) end
        for _, child in ipairs(node.children) do tree.each(controller, fn, child) end
    end

    --- How many leaves are under a node.
    --- @param controller Controller
    --- @param id integer|nil
    --- @return integer
    function tree.count(controller, id)
        local n = 0
        tree.each(controller, function() n = n + 1 end, id)
        return n
    end

    --- Where a new node meant for a folder goes: there, or in the root if that's the
    --- closed folder, or in it.
    --- @param controller Controller
    --- @param folder table
    --- @return table folder
    local function open_folder(controller, folder)
        local closed = fields.closed and controller[fields.closed]
        local above = folder --[[@as table|nil]]
        while closed and above do
            if above.id == closed then return controller[NODES][lib.ROOT] end
            above = tree.parent(controller, above)
        end
        return folder
    end

    --- The folder new nodes go in: the marked one, or the marked leaf's (open_folder).
    --- @param controller Controller
    --- @return table folder
    function tree.folder(controller)
        local nodes = controller[NODES]
        local node = nodes[controller.ui[MARK] or lib.ROOT]
        if node and not node.children then return open_folder(controller, tree.parent(controller, node) --[[@as table]]) end
        return open_folder(controller, node or nodes[lib.ROOT])
    end

    --- A name no other node in the folder has.
    --- @param controller Controller
    --- @param folder table
    --- @param base string
    --- @return string
    function tree.free_name(controller, folder, base)
        local list = {}
        for i, id in ipairs(folder.children) do list[i] = controller[NODES][id] end
        return lib.unique_name(list, base)
    end

    --- Put a node into a folder, with a new id; its children, if it has any, are nodes
    --- too (a copy, an import), and go with it.
    --- @param controller Controller
    --- @param node table
    --- @param folder table
    --- @param at integer|nil  # its place (default: last)
    --- @return integer id
    function tree.insert(controller, node, folder, at)
        local id, children = controller[NEXT], node.children
        controller[NEXT] = id + 1
        if children then node.children = {} end
        node.id, node.parent = id, folder.id
        controller[NODES][id] = node
        table.insert(folder.children, at or #folder.children + 1, id)
        for _, child in ipairs(children or {}) do tree.insert(controller, child, node) end
        return id
    end

    --- Mark a row of the manager, opening the folders it's in: its buttons act on the
    --- marked row, so that one has to be in view.
    --- @param controller Controller
    --- @param id integer
    function tree.mark(controller, id)
        controller.ui[MARK] = id
        local folder = tree.parent(controller, controller[NODES][id])
        while folder do
            folder.collapsed = nil
            folder = tree.parent(controller, folder)
        end
    end

    --- Open or close a folder's rows in the manager. The marked row, closed away,
    --- gives its mark to the folder.
    --- @param controller Controller
    --- @param id integer
    function tree.toggle_collapsed(controller, id)
        local folder = controller[NODES][id]
        folder.collapsed = not folder.collapsed or nil
        local node = folder.collapsed and controller[NODES][controller.ui[MARK]]
        while node do
            if node == folder then controller.ui[MARK] = id end
            node = tree.parent(controller, node)
        end
    end

    --- A new folder in the marked one, marked.
    --- @param controller Controller
    --- @return integer id
    function tree.new_folder(controller)
        local folder, node = tree.folder(controller), fields.new_folder()
        node.name, node.children = tree.free_name(controller, folder, "Folder"), {}
        local id = tree.insert(controller, node, folder)
        tree.mark(controller, id)
        return id
    end

    --- @param controller Controller
    --- @param id integer
    --- @param name string
    --- @return boolean renamed  # false for an empty name
    function tree.rename(controller, id, name)
        name = lib.clean_name(name)
        local node = controller[NODES][id]
        if not node or id == lib.ROOT or name == "" then return false end
        node.name = name
        return true
    end

    --- Move a node where a row was dropped: into a folder, at its end (always, for the
    --- root), or beside another node: after it if that one was further down, else before
    --- it, so it takes that row's place either way.
    --- @param controller Controller
    --- @param id integer
    --- @param to integer         # the node it was dropped on
    --- @param into boolean|nil   # into that folder, not beside it
    --- @return boolean moved
    function tree.place(controller, id, to, into)
        local nodes = controller[NODES]
        local node, target = nodes[id], nodes[to]
        local from = node and tree.parent(controller, node)
        if not (from and target) then return false end
        local above = target -- (not into itself, or anything in it)
        while above do
            if above == node then return false end
            above = tree.parent(controller, above)
        end
        local folder = (to == lib.ROOT or into and target.children) and target or tree.parent(controller, target)
        local at = index_of(from.children, id) --[[@as integer]]
        local down = is_above(nodes, id, to)
        table.remove(from.children, at)
        local place = folder == target and #folder.children + 1 or index_of(folder.children, to) + (down and 1 or 0)
        table.insert(folder.children, place, id)
        node.parent = folder.id
        -- (a closed folder hides it: the marked row has to be in view)
        if folder.collapsed and controller.ui[MARK] == id then controller.ui[MARK] = folder.id end
        return folder ~= from or place ~= at
    end

    --- Copy a node, with everything in it, right after it (one in the closed folder:
    --- to the end of the root).
    --- @param controller Controller
    --- @param id integer
    --- @param copy_leaf fun(leaf: table): table
    --- @return integer|nil id  # the copy's
    function tree.copy(controller, id, copy_leaf)
        local nodes = controller[NODES]
        local folder = nodes[id] and tree.parent(controller, nodes[id])
        if not folder then return nil end
        local function copy_of(node)
            if not node.children then return copy_leaf(node) end
            local copy = {}
            for k, v in pairs(node) do copy[k] = v end
            copy.children = {}
            for i, child in ipairs(node.children) do copy.children[i] = copy_of(nodes[child]) end
            return copy
        end
        local copy = copy_of(nodes[id])
        local to = open_folder(controller, folder)
        copy.name = tree.free_name(controller, to, copy.name)
        return tree.insert(controller, copy, to, to == folder and index_of(folder.children, id) + 1 or nil)
    end

    --- Delete a node and everything in it (not the root). The marked row, if it was
    --- in there, becomes the folder it was in.
    --- @param controller Controller
    --- @param id integer
    --- @return integer[]|nil ids  # the deleted leaves
    function tree.delete(controller, id)
        local nodes = controller[NODES]
        local node = nodes[id]
        local folder = node and tree.parent(controller, node)
        if not folder then return nil end
        table.remove(folder.children, index_of(folder.children, id))
        local ids = {}
        local function drop(n)
            nodes[n.id] = nil
            if not n.children then ids[#ids + 1] = n.id end
            for _, child in ipairs(n.children or {}) do drop(nodes[child]) end
        end
        drop(node)
        if not nodes[controller.ui[MARK]] then controller.ui[MARK] = folder.id end
        return ids
    end

    return tree
end

return lib
