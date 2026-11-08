return function(suite, new_game)
  local json = require("json")
  local Entities = require("entities")
  local config = json.decode(assert(love.filesystem.read("init.json")))
  config.maze_file = "test_mazes.json"
  local game = new_game(config)
  game.entities = Entities.new(game.cells, game.rows, game.columns)
  game.score = 100
  local function place(row, column)
    local id = assert(game:cell_at(row, column))
    game:enter_cell(id)
    game.physics:spawn("player", row, column, 32)
    game:update_camera()
    return id
  end
  local boundary = place(1, 4)
  suite:assert_equal(game:adjacent_cell(boundary, "right"), game.boards[2].start_cell,
    "Player may cross board boundaries without graph links")
  game:move("right")
  for _ = 1, 90 do game:update(1 / 60) end
  suite:assert_equal(game.active_board, 2, "Physics movement crosses freely into the next board")
  suite:assert_equal(game.player_cell, game.boards[2].start_cell, "Crossing resolves the correct global ID")
  place(4, 5)
  suite:assert_equal(game:adjacent_cell(game.player_cell, "left"), nil,
    "Short-board gap blocks horizontal movement")
  game:move("left")
  for _ = 1, 60 do game:update(1 / 60) end
  suite:assert_equal(game.cells[game.player_cell].column, 5, "Physics cannot enter a gap")
  suite:assert_true(game.physics.bodies.player.column >= 4.5, "Gap collision clamps continuous coordinates")
  local first = game.boards[1]
  local step = first.scoring_path[2]
  game:enter_cell(step)
  local earned, score = first.path_score, game.score
  place(1, 5)
  game:enter_cell(step)
  suite:assert_equal(first.path_score, earned, "Board scoring progress survives leaving and returning")
  suite:assert_equal(game.score, score, "Revisiting a scored cell never awards points twice")
  game:enter_cell(first.goal_cell)
  suite:assert_true(first.book_collected, "Each board stores its own collected book")
  suite:assert_equal(game.phase, "playing", "First book does not shift while other boards remain")
  local books, book_score = game.books_collected, game.score
  game:enter_cell(first.goal_cell)
  suite:assert_equal(game.books_collected, books, "Duplicate book entry does not collect twice")
  suite:assert_equal(game.score, book_score, "Duplicate book entry does not score twice")
  game:enter_cell(game.boards[2].goal_cell)
  suite:assert_equal(game.phase, "playing", "Penultimate book leaves the group active")
  local generation = game.generation
  game:enter_cell(game.boards[3].goal_cell)
  suite:assert_equal(game.phase, "transitioning", "Last book automatically starts a new game")
  suite:assert_equal(game.group_books_collected, 3, "Group records every collected book")
  suite:assert_equal(game.positive_shifts, 1, "All books trigger exactly one upward shift")
  game:enter_cell(game.boards[3].goal_cell)
  suite:assert_equal(game.positive_shifts, 1, "Transition cannot trigger a duplicate upward shift")
  local background = game.background
  game:open_menu()
  game:update(2)
  suite:assert_equal(game.generation, generation, "Pause holds the group transition before regeneration")
  game:resume_game()
  game:update(0.6)
  suite:assert_equal(game.generation, generation + 1, "Transition regenerates the entire group once")
  suite:assert_equal(#game.boards, 3, "New difficulty retains all configured boards")
  suite:assert_equal(game.rows, 5, "JSON difficulty preserves exact configured heights")
  suite:assert_equal(game.columns, 38, "JSON difficulty preserves exact configured widths")
  suite:assert_equal(game.boards[1].seed, 124, "Next game increments each configured seed")
  suite:assert_equal(game.group_books_collected, 0, "New game restores every board book")
  suite:assert_equal(game.books_collected, 3, "Lifetime books and abilities persist across games")
  suite:assert_equal(game.entities.move_interval, 1, "Difficulty four increases hazard movement speed")
  game:update(0.6)
  suite:assert_equal(game.phase, "playing", "Group transition resumes normal gameplay")
  suite:assert_true(game.background == background, "Group regeneration retains shader background")
  game:shift_down()
  game:update(1.2)
  suite:assert_equal(game.shift_index, 3, "Manual shift down changes game difficulty, not board selection")
  suite:assert_equal(game.active_board, 1, "Manual shift restarts at the first board")
  suite:assert_equal(#game.boards, 3, "Manual shift regenerates every configured maze")
  suite:assert_true(math.abs(game.entities.move_interval - 1.2) < 1e-9,
    "Lower difficulty slows per-board hazards")
  game:start_level(6)
  suite:assert_true(not game:shift_up(), "Manual upward shifts stop at difficulty six")
  game.entities = Entities.new(game.cells, game.rows, game.columns)
  game.score = 100
  for _, board in ipairs(game.boards) do game:enter_cell(board.goal_cell) end
  game:update(1.2)
  suite:assert_equal(game.shift_index, 6, "Final difficulty regenerates a fresh group rather than wrapping")
  suite:assert_equal(game.group_books_collected, 0, "Final difficulty still replenishes every book")
  game:recover_from_loss()
  suite:assert_equal(game.shift_index, 1, "Loss returns the whole group to Tutorial Hell difficulty")
  suite:assert_equal(#game.boards, 3, "Loss recovery keeps the configured world intact")
  game.music:stop()
  return game
end
