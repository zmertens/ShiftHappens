return function(suite, new_game)
  local json = require("json")
  local config = json.decode(assert(love.filesystem.read("init.json")))
  config.maze_file = "test_large_mazes.json"
  local game = new_game(config)
  game:resume_game()
  suite:assert_equal(#game.boards, 4, "Large maze_file loads all four boards")
  suite:assert_equal(game.rows, 200, "Large world reports 200 rows without DLL truncation")
  suite:assert_equal(game.columns, 234, "Large world reports its complete 234-column strip")
  suite:assert_equal(#game.distances, 26916, "Large world contains every requested cell")
  local texture = game.background.texture
  local level = game.level
  local function place(row, column)
    local id = assert(game:cell_at(row, column))
    game.player_cell = id
    game:select_board(game.cells[id].board_id)
    game.physics:spawn("player", row, column, 32)
    game:update_camera()
  end
  place(90, 150)
  local layout = game:get_layout()
  suite:assert_equal(layout.tile_width, 32, "Scrolling field retains readable 32-pixel tiles")
  suite:assert_true(game.camera.x > 0 and game.camera.y > 0, "Camera follows the player horizontally and vertically")
  local x, y = game:cell_center(game.player_cell)
  game:mousepressed(x, y, 1)
  suite:assert_equal(game.movement_path[1], game.player_cell, "Mouse input converts scrolling screen coordinates to global cells")
  local original_mouse = love.mouse.isDown
  love.mouse.isDown = function() return true end
  game:mousemoved(x + 32, y)
  suite:assert_equal(game.movement_path[1], game:cell_at(90, 151), "Mouse drag mapping follows the scrolling camera")
  love.mouse.isDown = original_mouse
  game:mousereleased(1)
  game.movement_path = nil
  game:mousepressed(20, layout.status_y + 1, 1)
  suite:assert_equal(game.movement_path, nil, "Status-bar clicks do not target hidden world cells")
  local visible_count = 0
  for _ in pairs(game:visible_cells(layout)) do visible_count = visible_count + 1 end
  suite:assert_true(visible_count < 1000 and visible_count > 0, "Viewport culls the 26916-cell world to fewer than 1000 cells")
  local original_colors = game.compute_colors
  game.compute_colors = function() error("Full-world colors recomputed during update") end
  local ok, err = pcall(game.update, game, 1 / 60)
  suite:assert_true(ok, "Frame updates interpolate cached colors without traversing the world: " .. tostring(err))
  game.compute_colors = original_colors

  local width, height = love.graphics.getDimensions()
  local canvas = love.graphics.newCanvas(width, height)
  for index, board in ipairs(game.boards) do
    place(math.min(2, board.rows), board.column_offset + math.floor(board.columns / 2))
    local visible = game:visible_cells(game:get_layout())
    local rectangles, original_rectangle = 0, love.graphics.rectangle
    love.graphics.rectangle = function(mode, rx, ry, rw, rh, ...)
      if mode == "fill" and rw == 32 and rh == 32 then rectangles = rectangles + 1 end
      return original_rectangle(mode, rx, ry, rw, rh, ...)
    end
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    game.phase = "playing"
    local started = love.timer.getTime()
    game:draw()
    local elapsed = love.timer.getTime() - started
    love.graphics.pop()
    love.graphics.rectangle = original_rectangle
    local pixels = canvas:newImageData()
    local _, _, _, alpha = pixels:getPixel(math.floor(width / 2), math.floor(height / 3))
    suite:assert_true(alpha > 0.99, "Real GPU drawing fills board viewport " .. index)
    suite:assert_true(rectangles < 1500, "GPU drawing culls offscreen board cells " .. index)
    local expected_sprites = 0
    for id, cell in pairs(visible) do
      expected_sprites = expected_sprites + 1
      if game.boards[cell.board_id].path_step_by_cell[id] ~= nil then expected_sprites = expected_sprites + 1 end
    end
    suite:assert_equal(game.tile_batch:getCount(), expected_sprites, "GPU tile batch culls offscreen board cells " .. index)
    suite:assert_true(visible[game.player_cell] ~= nil, "Player remains visible on board " .. index)
    print(("World board %d GPU draw: %.2fms, %d tile rectangles"):format(index, elapsed * 1000, rectangles))
  end
  require("test_sprite_batch")(suite, game)
  local tile_batch, book_batch = game.tile_batch, game.book_batch
  game:begin_transition("new_game", "Game won")
  game:update(0.6)
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  game:draw()
  love.graphics.pop()
  suite:assert_equal(game.phase, "transitioning", "Large-world GPU transition renders its midpoint")
  game:open_menu()
  local cx, cy = game.camera.x, game.camera.y
  game:update(3)
  game:draw()
  suite:assert_true(game.camera.x == cx and game.camera.y == cy, "Pause keeps the scrolling camera stable")
  game:resume_game()
  game:update(0.6)
  local original_dimensions = love.graphics.getDimensions
  love.graphics.getDimensions = function() return 1024, 768 end
  game:update_camera()
  local resized = game:get_layout()
  suite:assert_true(resized.tile_width == 32 and game.camera.x >= 0 and game.camera.y >= 0,
    "Resize reclamps the camera without shrinking world tiles")
  love.graphics.getDimensions = original_dimensions
  game:update_camera()
  suite:assert_true(game.background.texture == texture, "World shifts and resize preserve the cached background")
  suite:assert_true(level ~= game.level, "Large-world shift replaces the entire configured group")
  suite:assert_true(game.tile_batch == tile_batch and game.book_batch == book_batch, "World shifts preserve reusable sprite batches")
  game.music:stop()
end
