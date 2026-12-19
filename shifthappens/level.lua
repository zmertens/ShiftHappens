-- Deterministic procedural maze generation. Cells are 0-based ids,
-- rows/columns are 1-based, and `links` maps up/down/left/right to neighbors.

local unpack = table.unpack or unpack
local Level = {}

-- Park-Miller generator: deterministic everywhere, no dependency on LÖVE.
function Level.rng(seed)
  local state = math.floor(seed) % 2147483646 + 1
  local rng = {}
  function rng:next()
    state = state * 16807 % 2147483647
    return (state - 1) / 2147483646
  end

  function rng:random(low, high)
    return low + math.floor(self:next() * (high - low + 1))
  end

  return rng
end

local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
local STEPS = { up = { -1, 0 }, down = { 1, 0 }, left = { 0, -1 }, right = { 0, 1 } }
local NAMES = { "up", "down", "left", "right" }

local function new_cells(rows, columns)
  local cells = {}
  for row = 1, rows do
    for column = 1, columns do
      local id = (row - 1) * columns + column - 1
      cells[id] = { id = id, row = row, column = column, links = {} }
    end
  end
  return cells
end

local function measure_distances(cells)
  local queue, head = { 0 }, 1
  cells[0].distance = 0
  while head <= #queue do
    local cell = cells[queue[head]]
    head = head + 1
    for _, neighbor in pairs(cell.links) do
      if cells[neighbor].distance == nil then
        cells[neighbor].distance = cell.distance + 1
        queue[#queue + 1] = neighbor
      end
    end
  end
end

local function backtracker(rows, columns, seed)
  local cells = new_cells(rows, columns)
  local rng = Level.rng(seed)
  local visited, stack = { [0] = true }, { 0 }
  while #stack > 0 do
    local cell = cells[stack[#stack]]
    local options = {}
    for _, name in ipairs(NAMES) do
      local row, column = cell.row + STEPS[name][1], cell.column + STEPS[name][2]
      if row >= 1 and row <= rows and column >= 1 and column <= columns then
        local id = (row - 1) * columns + column - 1
        if not visited[id] then options[#options + 1] = { name, id } end
      end
    end
    if #options == 0 then
      stack[#stack] = nil
    else
      local name, id = unpack(options[rng:random(1, #options)])
      cell.links[name], cells[id].links[OPPOSITE[name]] = id, cell.id
      visited[id] = true
      stack[#stack + 1] = id
    end
  end
  measure_distances(cells)
  return cells
end

function Level.generate(rows, columns, seed)
  return {
    rows = rows,
    columns = columns,
    seed = seed,
    cells = backtracker(rows, columns, seed),
    backend = "lua",
  }
end

return Level
