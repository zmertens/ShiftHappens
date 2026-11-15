return function(suite, new_game)
  local json = require("json")
  local config = json.decode(assert(love.filesystem.read("init.json")))
  config.maze_file, config.seed = "test_mazes.json", 5678
  local game = new_game(config)
  game:resume_game()
  game.run.target = 1000000
  game.active_powers.shield = 1e9
  -- Isolate board-boundary movement from live device input.
  game.movement_input = function() return 0, 0 end
  local function place(id)
    game:enter_cell(id)
    local cell = game.cells[id]
    game.physics:spawn("player", cell.row, cell.column)
    game:update_camera()
  end
  local first = game.boards[1]
  local boundary = assert(game:cell_at(1, first.columns))
  place(boundary)
  suite:assert_equal(game:adjacent_cell(boundary, "right"), game.boards[2].start_cell,
    "Player may cross board boundaries without graph links")
  game:move("right")
  for _ = 1, 120 do game:update(1 / 60) end
  suite:assert_equal(game.active_board, 2, "Physics guidance crosses freely into the next board")
  local gap = assert(game:cell_at(4, 5))
  place(gap)
  suite:assert_equal(game:adjacent_cell(gap, "left"), nil, "Short-board gaps block movement")
  game.movement_input = function() return -1, 0 end
  for _ = 1, 60 do game:update(1 / 60) end
  suite:assert_true(game.physics.bodies.player.column >= 4.5, "Gap collisions clamp continuous coordinates")
  game.movement_input = function() return 0, 0 end
  local step = first.scoring_path[2]
  place(step)
  local earned, score = first.path_score, game.score
  place(game.boards[2].start_cell)
  place(step)
  suite:assert_equal(first.path_score, earned, "Board progress survives leaving and returning")
  suite:assert_equal(game.score, score, "Revisiting scored paths and collected cheese never farms points")
  local level = game.level
  for _, board in ipairs(game.boards) do
    if board.book_cell then
      local books = game.books_collected
      place(board.book_cell)
      suite:assert_equal(game.books_collected, books + 1, "Each board can contain an off-path book")
      place(board.book_cell)
      suite:assert_equal(game.books_collected, books + 1, "Books are not collected twice")
    end
  end
  suite:assert_equal(game.phase, "playing", "Collecting all books is not a win condition")
  suite:assert_true(game.level == level, "Exploring other boards does not regenerate the group")

  place(0)
  game.rotation_angle, game.rotation_turns = math.pi / 2, 1
  local original_draw, rotated = love.graphics.draw, {}
  love.graphics.draw = function(drawable, ...)
    local args = {...}
    for kind, sprite in pairs(game.entity_sprites) do
      if drawable == sprite.image then
        local x, y = args[2], args[3]
        local ax, ay = love.graphics.transformPoint(x, y)
        local bx, by = love.graphics.transformPoint(x + 1, y)
        rotated[kind] = math.abs(bx - ax) < 1e-5 and math.abs(by - ay - 1) < 1e-5
      end
    end
    return original_draw(drawable, ...)
  end
  game:draw()
  love.graphics.draw = original_draw
  suite:assert_true(rotated.mouse and rotated.snake,
    "Actual mouse and snake sprite transforms rotate with the level, without double rotation")
  game.music:stop()
  return game
end
