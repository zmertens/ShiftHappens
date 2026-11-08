-- Level generation: wraps the maze FFI library, parses its output, and maps
-- shift difficulty to maze dimensions. The cdef lives at module scope so the
-- prototype is only declared once even when many levels are generated.
local ffi = require("ffi")
local json = require("json")

ffi.cdef[[
  char *maze(const char *args);
  void maze_free(char *s);
]]

local maze_library = ffi.load("maze")

local Level = {}

-- Each shift step grows the board. More cells means more distance to cover,
-- more potential points, and more hazards (see Entities.spawn_plan).
Level.SHIFTS = {
  {rows = 6, columns = 6, name = "Tutorial Hell"},
  {rows = 8, columns = 8, name = "Warm Up"},
  {rows = 10, columns = 10, name = "Steady"},
  {rows = 12, columns = 12, name = "Tricky"},
  {rows = 16, columns = 16, name = "Hairy"},
  {rows = 20, columns = 20, name = "Snaek Pit"},
}

function Level.clamp_shift(index)
  return math.max(1, math.min(#Level.SHIFTS, index))
end

local function parse_lines(text)
  local lines = {}
  for line in text:gmatch("[^\r\n]+") do
    lines[#lines + 1] = line
  end
  return lines
end

local function parse_maze(lines, rows, columns)
  local cell_rows = {}
  local horizontal_walls = {}
  for _, line in ipairs(lines) do
    if line:sub(1, 1) == "|" then
      cell_rows[#cell_rows + 1] = line
    elseif line:sub(1, 1) == "+" then
      horizontal_walls[#horizontal_walls + 1] = line
    end
  end

  assert(#cell_rows == rows, "Maze output has an unexpected number of cell rows")
  assert(#horizontal_walls == rows + 1, "Maze output has unexpected horizontal walls")
  for _, line in ipairs(cell_rows) do
    assert(#line == columns * 4 + 1, "Maze DLL output width differs from requested columns")
  end
  for _, line in ipairs(horizontal_walls) do
    assert(#line == columns * 4 + 1, "Maze DLL wall width differs from requested columns")
  end

  local cells = {}
  local distances = {}
  for row = 1, rows do
    for column = 1, columns do
      local id = (row - 1) * columns + column - 1
      local start = 2 + (column - 1) * 4
      local distance = tonumber(cell_rows[row]:sub(start, start + 2), 36)
      assert(distance, "Invalid maze distance for cell " .. id)

      local cell = {id = id, row = row, column = column, distance = distance, links = {}}
      if column < columns then
        local wall = cell_rows[row]:sub(start + 4, start + 4)
        if wall ~= "|" then
          cell.links.right = id + 1
        end
      end
      if row < rows then
        local wall_start = 2 + (column - 1) * 4
        local wall = horizontal_walls[row + 1]:sub(wall_start, wall_start + 2)
        if wall:match("^%s*$") then
          cell.links.down = id + columns
        end
      end
      cells[id] = cell
      distances[id + 1] = distance
    end
  end

  for _, cell in pairs(cells) do
    if cell.links.right then
      cells[cell.links.right].links.left = cell.id
    end
    if cell.links.down then
      cells[cell.links.down].links.up = cell.id
    end
  end

  return cells, distances
end

function Level.shortest_path(cells, start_cell, end_cell)
  assert(cells[start_cell], "Invalid shortest-path start cell: " .. tostring(start_cell))
  assert(cells[end_cell], "Invalid shortest-path end cell: " .. tostring(end_cell))

  local queue = {start_cell}
  local queue_index = 1
  local previous = {[start_cell] = false}
  local directions = {"up", "right", "down", "left"}
  while queue_index <= #queue and previous[end_cell] == nil do
    local cell_id = queue[queue_index]
    queue_index = queue_index + 1
    for _, direction in ipairs(directions) do
      local neighbor = cells[cell_id].links[direction]
      if neighbor ~= nil and previous[neighbor] == nil then
        previous[neighbor] = cell_id
        queue[#queue + 1] = neighbor
      end
    end
  end

  assert(previous[end_cell] ~= nil, "No linked path between selected cells")
  local reverse = {}
  local cell_id = end_cell
  while cell_id do
    reverse[#reverse + 1] = cell_id
    cell_id = previous[cell_id]
  end
  local path = {}
  for i = #reverse, 1, -1 do path[#path + 1] = reverse[i] end
  return path
end

local ALGORITHMS = {dfs = true, prims = true, sidewinder = true, binary_tree = true}

function Level.load_configs(path)
  local contents, err = love.filesystem.read(path)
  assert(contents, "Unable to read maze_file " .. tostring(path) .. ": " .. tostring(err))
  local configs = json.decode(contents)
  assert(type(configs) == "table", "maze_file must contain a JSON object or array")
  if configs.rows then configs = {configs} end
  assert(#configs > 0, "maze_file must contain at least one maze")
  for index, config in ipairs(configs) do
    local label = "Maze configuration " .. index .. ": "
    assert(type(config) == "table", label .. "expected an object")
    for key in pairs(config) do
      assert(({rows=true, columns=true, levels=true, seed=true, algo=true,
        output=true, distances=true})[key], label .. "unsupported setting " .. tostring(key))
    end
    for _, key in ipairs({"rows", "columns"}) do
      local value = config[key]
      assert(type(value) == "number" and value % 1 == 0 and value >= 2 and value <= 512,
        label .. key .. " must be an integer from 2 to 512")
    end
    assert(config.levels == nil or config.levels == 1, label .. "levels must be 1; use multiple objects for multiple boards")
    assert(type(config.seed) == "number" and config.seed % 1 == 0 and config.seed >= 0
      and config.seed <= 2147483647, label .. "seed must be an integer from 0 to 2147483647")
    assert(ALGORITHMS[config.algo], label .. "unsupported algorithm")
    assert(config.output == nil or config.output == "b64", label .. "output must be b64")
    assert(config.distances == nil or config.distances == true, label .. "distances must be true")
    assert((config.rows <= 100 and config.columns <= 100) or config.algo == "sidewinder",
      label .. "dimensions above DLL limit 100 require sidewinder (Lua backend)")
  end
  return configs
end

-- The shipped DLL clamps dimensions at 100. Sidewinder's row-local algorithm
-- allows exact larger boards without truncating the user's configuration.
local function sidewinder(rows, columns, seed)
  local cells, distances = {}, {}
  local rng = love.math.newRandomGenerator(seed)
  for row = 1, rows do
    for column = 1, columns do
      local id = (row - 1) * columns + column - 1
      cells[id] = {id=id, row=row, column=column, links={}}
    end
  end
  local function link(a, b, forward, back)
    cells[a].links[forward], cells[b].links[back] = b, a
  end
  for row = 1, rows do
    local run_start = 1
    for column = 1, columns do
      local id = (row - 1) * columns + column - 1
      if column == columns or (row > 1 and rng:random(0, 1) == 0) then
        if row > 1 then
          local member = (row - 1) * columns + rng:random(run_start, column) - 1
          link(member, member - columns, "up", "down")
        end
        run_start = column + 1
      else link(id, id + 1, "right", "left") end
    end
  end
  local queue, next_index = {0}, 1
  cells[0].distance = 0
  while next_index <= #queue do
    local cell = cells[queue[next_index]]
    next_index = next_index + 1
    distances[cell.id + 1] = cell.distance
    for _, neighbor in pairs(cell.links) do
      if cells[neighbor].distance == nil then
        cells[neighbor].distance = cell.distance + 1
        queue[#queue + 1] = neighbor
      end
    end
  end
  return cells, distances
end

function Level.generate_config(config, generation)
  local seed = (config.seed + (generation or 1) - 1) % 2147483648
  local cells, distances, lines, backend
  if config.rows > 100 or config.columns > 100 then
    cells, distances = sidewinder(config.rows, config.columns, seed)
    lines, backend = {}, "lua-sidewinder"
  else
    -- Read JSON through LÖVE, then pass one validated configuration at a time:
    -- DLL -j arrays return only the final maze, and native file I/O cannot read .love.
    local args = ("-r %d -c %d -l 1 -s %d -a %s -d -o b64")
      :format(config.rows, config.columns, seed, config.algo)
    local pointer = maze_library.maze(args)
    assert(pointer ~= nil, "maze DLL returned NULL")
    local encoded = ffi.string(pointer)
    maze_library.maze_free(pointer)
    assert(#encoded > 0, "maze DLL returned empty output")
    lines = parse_lines(love.data.decode("string", "base64", encoded))
    cells, distances = parse_maze(lines, config.rows, config.columns)
    backend = "maze.dll"
  end
  return {rows=config.rows, columns=config.columns, seed=seed, cells=cells,
    distances=distances, lines=lines, backend=backend, algo=config.algo}
end

function Level.generate(shift_index, seed)
  local index = Level.clamp_shift(shift_index)
  local shift = Level.SHIFTS[index]
  seed = seed or math.random(1, 1048576)
  local args = ("--rows=%d --columns=%d --algo=dfs -s %d -d -o b64")
    :format(shift.rows, shift.columns, seed)
  local pointer = maze_library.maze(args)
  if pointer == nil then
    return nil, "maze generation failed"
  end
  local encoded = ffi.string(pointer)
  maze_library.maze_free(pointer)
  if #encoded == 0 then
    return nil, "maze() returned no output"
  end

  local decoded = love.data.decode("string", "base64", encoded)
  local lines = parse_lines(decoded)
  local cells, distances = parse_maze(lines, shift.rows, shift.columns)
  return {
    shift_index = index,
    name = shift.name,
    rows = shift.rows,
    columns = shift.columns,
    seed = seed,
    lines = lines,
    cells = cells,
    distances = distances,
  }
end

return Level
