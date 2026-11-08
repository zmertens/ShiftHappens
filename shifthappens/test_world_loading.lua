return function(suite)
  local Level = require("level")
  local World = require("world")
  local json = require("json")
  local source = assert(love.filesystem.read("test_mazes.json"))
  local configs = Level.load_configs("test_mazes.json")
  local world = World.generate(configs, 3, 1)
  suite:assert_equal(#world.boards, 3, "Every JSON configuration generates a board")
  suite:assert_equal(world.rows, 5, "World height is the largest board height")
  suite:assert_equal(world.columns, 38, "World width sums the horizontal strip")
  suite:assert_equal(#world.distances, 170, "All boards have contiguous global distance values")
  local count, links_owned, distances_complete = 0, true, true
  for id, cell in pairs(world.cells) do
    count = count + 1
    distances_complete = distances_complete and type(cell.distance) == "number"
      and world.distances[id + 1] == cell.distance
    for _, neighbor in pairs(cell.links) do
      links_owned = links_owned and world.cells[neighbor].board_id == cell.board_id
    end
  end
  suite:assert_equal(count, 170, "Global cell IDs do not overwrite cells on other boards")
  suite:assert_true(links_owned, "Scoring/entity links stay inside their owning board")
  suite:assert_true(distances_complete, "Every global cell has its own numeric distance")
  local Entities = require("entities")
  local entities = Entities.new(world.cells, world.rows, world.columns)
  for _, board in ipairs(world.boards) do entities:spawn("snake", board.start_cell) end
  for _ = 1, 100 do entities:update(1, world.boards[2].start_cell) end
  local entity_ownership = true
  for _, entity in ipairs(entities.list) do
    entity_ownership = entity_ownership and entity.board_id == world.cells[entity.cell].board_id
    suite:assert_equal(entity.trail, nil, "Hunting snakes do not leave trails")
  end
  suite:assert_true(entity_ownership, "Hunting snakes remain on their own board")
  suite:assert_equal(World.cell_at(world, 4, 4), nil, "Holes below shorter boards have no cell")
  suite:assert_equal(World.cell_at(world, 1, 5), 12, "Boundary lookup resolves the next board's global ID")
  suite:assert_equal(World.cell_at(world, 0, 5), nil, "World rejects rows above the field")
  suite:assert_equal(World.cell_at(world, 1, 39), nil, "World rejects columns beyond the field")

  local original_read = love.filesystem.read
  local read_path
  love.filesystem.read = function(path)
    if path == "virtual-package.json" then read_path = path; return source end
    return original_read(path)
  end
  local virtual = Level.load_configs("virtual-package.json")
  suite:assert_equal(read_path, "virtual-package.json", "Maze source uses LÖVE's virtual filesystem")
  suite:assert_equal(#World.generate(virtual, 3, 1).boards, 3,
    "Virtual/package JSON generates without native DLL file access")
  local invalid_sources = {
    "[]", "[null]", '[{"rows":2,"columns":2,"seed":1,"algo":"bogus"}]',
    '[{"rows":200,"columns":2,"seed":1,"algo":"dfs"}]',
    '[{"rows":2,"columns":2,"seed":1,"algo":"dfs","distances":false}]',
    '[{"rows":2,"columns":2,"seed":1,"algo":"dfs","levels":2}]',
    '[{"rows":2,"columns":2,"seed":1,"algo":"dfs","output":"stdout"}]',
    '[{"rows":2.5,"columns":2,"seed":1,"algo":"dfs"}]',
    '[{"rows":2,"columns":2,"seed":1,"algo":"dfs","typo":true}]',
  }
  for index, invalid in ipairs(invalid_sources) do
    love.filesystem.read = function() return invalid end
    local ok, err = pcall(Level.load_configs, "invalid.json")
    suite:assert_true(not ok and #tostring(err) > 0, "Invalid JSON configuration fails explicitly " .. index)
  end
  love.filesystem.read = function() return '{"rows":3,"columns":4,"seed":123,"algo":"dfs"}' end
  suite:assert_equal(#Level.load_configs("single.json"), 1, "Single-object JSON is also supported")
  love.filesystem.read = original_read
  suite:assert_equal(json.decode("[null,1]")[2], 1, "JSON null never silently drops an array configuration")

  local large_config = {rows=200, columns=100, seed=42, algo="sidewinder"}
  local large = Level.generate_config(large_config, 1)
  local repeated = Level.generate_config(large_config, 1)
  suite:assert_equal(large.rows, 200, "Oversized sidewinder preserves the requested 200 rows")
  suite:assert_equal(#large.distances, 20000, "Oversized sidewinder generates all 20000 cells")
  suite:assert_equal(large.backend, "lua-sidewinder", "Oversized sidewinder reports its non-clamping backend")
  suite:assert_equal(table.concat(large.distances, ","), table.concat(repeated.distances, ","),
    "Large board seed is deterministic")
  suite:assert_true(#Level.shortest_path(large.cells, 0, 19999) > 0,
    "Large board links connect entrance to the final book")
end
