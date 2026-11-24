-- Procedural maze generation. Uses the native maze library when present and
-- an equivalent Lua recursive backtracker otherwise. Cells are 0-based ids,
-- rows/columns are 1-based, and `links` maps up/down/left/right to neighbors.
local maze = require("maze")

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

local OPPOSITE = {up = "down", down = "up", left = "right", right = "left"}
local STEPS = {up = {-1, 0}, down = {1, 0}, left = {0, -1}, right = {0, 1}}
local NAMES = {"up", "down", "left", "right"}

local function new_cells(rows, columns)
  local cells = {}
  for row = 1, rows do
    for column = 1, columns do
      local id = (row - 1) * columns + column - 1
      cells[id] = {id = id, row = row, column = column, links = {}}
    end
  end
  return cells
end

local function measure_distances(cells)
  local queue, head = {0}, 1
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
  local visited, stack = {[0] = true}, {0}
  while #stack > 0 do
    local cell = cells[stack[#stack]]
    local options = {}
    for _, name in ipairs(NAMES) do
      local row, column = cell.row + STEPS[name][1], cell.column + STEPS[name][2]
      if row >= 1 and row <= rows and column >= 1 and column <= columns then
        local id = (row - 1) * columns + column - 1
        if not visited[id] then options[#options + 1] = {name, id} end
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

-- Parses the native library's ASCII output (cell rows start with "|", wall rows with "+").
local function parse_native(text, rows, columns)
  local cell_rows, wall_rows = {}, {}
  for line in text:gmatch("[^\r\n]+") do
    local first = line:sub(1, 1)
    if first == "|" then cell_rows[#cell_rows + 1] = line
    elseif first == "+" then wall_rows[#wall_rows + 1] = line end
  end
  assert(#cell_rows == rows and #wall_rows == rows + 1, "unexpected maze output size")

  local cells = new_cells(rows, columns)
  for row = 1, rows do
    for column = 1, columns do
      local cell = cells[(row - 1) * columns + column - 1]
      local start = 2 + (column - 1) * 4
      cell.distance = assert(tonumber(cell_rows[row]:sub(start, start + 2), 36), "invalid distance")
      if column < columns and cell_rows[row]:sub(start + 4, start + 4) ~= "|" then
        cell.links.right, cells[cell.id + 1].links.left = cell.id + 1, cell.id
      end
      if row < rows and wall_rows[row + 1]:sub(start, start + 2):match("^%s*$") then
        cell.links.down, cells[cell.id + columns].links.up = cell.id + columns, cell.id
      end
    end
  end
  return cells
end

local function native(rows, columns, seed)
  if not (maze and love and love.data) then return nil end
  local ok, cells = pcall(function()
    local args = ("--rows=%d --columns=%d --algo=dfs -s %d -d -o b64"):format(rows, columns, seed)
    local pointer = maze.lib.maze(args)
    assert(pointer ~= nil, "maze library returned NULL")
    local encoded = maze.ffi.string(pointer)
    maze.lib.maze_free(pointer)
    return parse_native(love.data.decode("string", "base64", encoded), rows, columns)
  end)
  return ok and cells or nil
end

function Level.generate(rows, columns, seed)
  local cells = native(rows, columns, seed)
  local backend = "native"
  if not cells then
    cells, backend = backtracker(rows, columns, seed), "lua"
  end
  return {rows = rows, columns = columns, seed = seed, cells = cells, backend = backend}
end

return Level
