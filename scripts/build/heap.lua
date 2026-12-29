--- A binary heap: tables with a `cost`, the cheapest first. Plain data (an array).
local lib = {}

--- @class HeapNode
--- @field cost number

--- @param heap HeapNode[]
--- @param node HeapNode
function lib.push(heap, node)
    local i = #heap + 1
    while i > 1 do
        local up = math.floor(i / 2)
        if heap[up].cost <= node.cost then break end
        heap[i], i = heap[up], up
    end
    heap[i] = node
end

--- @generic T: HeapNode
--- @param heap T[]
--- @return T|nil  # the cheapest, taken out
function lib.pop(heap)
    local top, last = heap[1], table.remove(heap)
    local n = #heap
    if n == 0 then return top end
    local i = 1
    while 2 * i <= n do
        local k = 2 * i
        if k < n and heap[k + 1].cost < heap[k].cost then k = k + 1 end
        if heap[k].cost >= last.cost then break end
        heap[i], i = heap[k], k
    end
    heap[i] = last
    return top
end

return lib
