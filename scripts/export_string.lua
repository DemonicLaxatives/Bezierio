--- Export strings: a curve's or preset's data as JSON, encoded the way the game's
--- exchange strings are (helpers.encode_string), or as plain JSON, indented to
--- read. Imports take either. encode / decode are game-only (they use `helpers`).
local lib = {}

--- A list or object holding only plain values stays on one line up to this many
--- characters, indent included (a point: {"x": 1, "y": 2}).
lib.INLINE_WIDTH = 60

--- Index of the first character at or after i that isn't whitespace.
--- @param s string
--- @param i integer
--- @return integer
local function skip(s, i)
    return s:find("[^%s]", i) or #s + 1
end

--- @class JsonNode
--- @field open string   # "{" or "["
--- @field close string
--- @field items {key: string|nil, value: JsonNode|string}[]  # key: the quoted key (objects)

--- The value at s[i] (a node, or a plain value's text as written), and the index
--- after it. Errors on what isn't JSON.
--- @param s string
--- @param i integer
--- @return JsonNode|string, integer
local function parse(s, i)
    i = skip(s, i)
    local c = s:sub(i, i)
    if c == '"' then
        local j = i + 1
        while true do
            local at = s:find('["\\]', j)
            if not at then error("unterminated string") end
            if s:sub(at, at) == '"' then return s:sub(i, at), at + 1 end
            j = at + 2
        end
    elseif c == "{" or c == "[" then
        local node = { open = c, close = c == "{" and "}" or "]", items = {} }
        i = skip(s, i + 1)
        if s:sub(i, i) == node.close then return node, i + 1 end
        while true do
            local key, value
            if c == "{" then
                key, i = parse(s, i)
                if type(key) ~= "string" or key:sub(1, 1) ~= '"' then error("bad key") end
                i = skip(s, i)
                if s:sub(i, i) ~= ":" then error("expected :") end
                i = i + 1
            end
            value, i = parse(s, i)
            node.items[#node.items + 1] = { key = key, value = value }
            i = skip(s, i)
            local d = s:sub(i, i)
            if d == node.close then return node, i + 1 end
            if d ~= "," then error("expected , or " .. node.close) end
            i = i + 1
        end
    end
    local word = s:match("^[^,:%[%]{}%s\"]+", i)
    if not word then error("unexpected " .. c) end
    return word, i + #word
end

--- @param node JsonNode|string
--- @param indent string
--- @param lead integer  # characters before it on its line, after the indent (a key)
--- @param trail integer  # characters after it on its line (a comma)
--- @return string
local function render(node, indent, lead, trail)
    if type(node) == "string" then return node end
    if #node.items == 0 then return node.open .. node.close end
    local parts, flat = {}, true
    for k, item in ipairs(node.items) do
        if type(item.value) ~= "string" then flat = false break end
        parts[k] = (item.key and item.key .. ": " or "") .. item.value
    end
    if flat then
        local line = node.open .. table.concat(parts, ", ") .. node.close
        if #indent + lead + #line + trail <= lib.INLINE_WIDTH then return line end
    end
    local inner = indent .. "  "
    for k, item in ipairs(node.items) do
        local key = item.key and item.key .. ": " or ""
        parts[k] = inner .. key .. render(item.value, inner, #key, k < #node.items and 1 or 0)
    end
    return node.open .. "\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. node.close
end

--- JSON indented to read: two spaces a level, short lists and objects of plain
--- values on one line. Values are kept as written. Text that isn't JSON comes
--- back as it was.
--- @param json string
--- @return string
function lib.pretty(json)
    local ok, node, i = pcall(parse, json, 1)
    if not ok or skip(json, i) <= #json then return json end
    return render(node, "", 0, 0)
end

--- @param data table
--- @param raw boolean|nil  # the plain JSON (indented) instead of the encoded string
--- @return string
function lib.encode(data, raw)
    local json = helpers.table_to_json(data)
    if raw then return lib.pretty(json) end
    return helpers.encode_string(json) --[[@as string]]
end

--- The data in a pasted string: plain JSON (starts with `{` or `[`) or an
--- encoded string. nil when it's neither.
--- @param text string|nil
--- @return AnyBasic|nil
function lib.decode(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local first = text:sub(1, 1)
    -- (an encoded string may be broken over lines; JSON keeps its spaces, which
    -- can be inside names)
    local json = (first == "{" or first == "[") and text or helpers.decode_string((text:gsub("%s", "")))
    return json and helpers.json_to_table(json)
end

return lib
