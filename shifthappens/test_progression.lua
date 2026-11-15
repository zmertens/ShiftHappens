local json = require("json")
local Run = require("run")
local UI = require("game_ui")
local Scoring = require("scoring")

return function(suite, new_game)
  local function fixture()
    local config = json.decode(assert(love.filesystem.read("init.json")))
    config.maze_file, config.seed, config.scores = "test_mazes.json", 12345, "progression-tests.json"
    local game = new_game(config)
    game.music:stop()
    return game
  end
  local function place(game, id)
    game:enter_cell(id)
    local cell = game.cells[game.player_cell]
    game.physics:spawn("player", cell.row, cell.column)
  end
  print("\nTesting guide paths, checkpoint recovery and run lifecycle...")
  local game = fixture()
  suite:assert_equal(game.phase, "paused", "A new application starts on the menu")
  suite:assert_equal(UI.options(game)[1], "Start", "Menu offers Start before collecting cheese")
  suite:assert_equal(game.player_cell, 0, "New games begin at the top-left tile")
  suite:assert_equal(game.score, 25, "New games begin with 25 points")
  suite:assert_true(game.run.target >= 100 and game.run.target <= 150, "First game has a finite random point target")
  local position = game.physics.bodies.player.row
  game:update(3)
  suite:assert_equal(game.physics.bodies.player.row, position, "Startup menu freezes gameplay")
  game:keypressed("return")
  suite:assert_equal(game.phase, "playing", "Start enters gameplay")
  game.run.target = 1000000
  for _, board in ipairs(game.boards) do
    for _, id in ipairs(board.cheese_cells) do
      suite:assert_true(board.path_step_by_cell[id] ~= nil, "Every cheese checkpoint belongs to a yellow path")
    end
    suite:assert_equal(board.cheese_cells[1], board.scoring_path[2], "First cheese is one path step from the start")
    suite:assert_true(not board.book_cell or board.path_step_by_cell[board.book_cell] == nil,
      "Bonus books are off the yellow path")
  end
  local board = game.boards[1]
  local mouse = board.mouse
  local next_id = board.scoring_path[math.min(mouse.path_index + 1, #board.scoring_path)]
  game.guide:update(1 / 3.3 + 1e-8, 3, game.score, -1, game.entities)
  suite:assert_true(board.visited_path_cells[next_id], "The guide illuminates yellow tiles as it traverses them")
  suite:assert_equal(game.score, 25, "Guide illumination does not give the player free path points")
  local points = game.guide:visit(next_id)
  suite:assert_equal(points, board.path_step_by_cell[next_id], "Player still earns points on a guide-lit tile")
  suite:assert_equal(game.guide:visit(next_id), 0, "Path points can only be collected once")
  local initial_speed = game.run:speed_multiplier()
  game:award_points("path_step", 50)
  suite:assert_true(game.run:speed_multiplier() > initial_speed, "Player speed increases with points")
  game.active_powers.speed = 15
  game:update_player_physics(1 / 120)
  game.guide:update(0, game.physics:speed_limit("player"), game.score, game.player_cell, game.entities)
  suite:assert_true(math.abs(board.mouse.speed / game.physics:speed_limit("player") - 1.1) < 1e-9,
    "Mouse remains exactly ten percent faster, including the speed book")
  suite:assert_equal(board.mouse.points, game.score, "Mouse keeps the current player point counter")

  place(game, board.cheese_cells[1])
  local checkpoint, saved_score, saved_progress = game.run.checkpoint, game.score, game.run.progress
  suite:assert_true(checkpoint ~= nil, "Collecting cheese creates a checkpoint")
  suite:assert_equal(UI.options(game)[1], "Continue", "Menu offers Continue after collecting cheese")
  local old_mouse = board.mouse
  place(game, old_mouse.cell)
  suite:assert_true(board.mouse ~= old_mouse, "Catching a mouse replaces it with a new guide")
  suite:assert_equal(board.mouse.path_index,
    math.min(#board.scoring_path, game.guide:nearest_index(board, old_mouse.cell) + 4),
    "Replacement guide spawns four path tiles ahead")
  suite:assert_true(game.score > saved_score, "Touching the guide awards points")
  if board.book_cell then
    local books = game.books_collected
    place(game, board.book_cell)
    suite:assert_equal(game.books_collected, books + 1, "Off-path books remain collectable bonuses")
    suite:assert_equal(game.phase, "playing", "Books do not determine game completion")
  end
  local world, generation, score, inventory = game.level, game.generation, game.score, #game.book_inventory
  game:shift_down()
  suite:assert_equal(game.phase, "transitioning", "Manual Shift uses the existing shader transition")
  game:update(0.6)
  suite:assert_true(game.level == world and game.generation == generation, "Checkpoint Shift does not regenerate levels")
  suite:assert_equal(game.player_cell, checkpoint.cell, "Shift teleports to the last cheese")
  suite:assert_equal(game.score, score, "Manual Shift preserves current points")
  suite:assert_equal(#game.book_inventory, inventory, "Manual Shift preserves collected bonuses")
  game:update(0.6)
  game:award_points("snake_constricts", -game.score)
  game:check_outcome()
  suite:assert_equal(game.phase, "loss", "Exactly zero points opens the loss scoreboard")
  local peak = game.run.peak_score
  local history = assert(Scoring.load(game.config.scores, require("game").scores_filesystem))
  suite:assert_equal(history.best.peak_score, peak, "Loss persists the peak score rather than depleted points")
  local original_printf, scoreboard_text = love.graphics.printf, nil
  love.graphics.printf = function(text, ...)
    if type(text) == "string" and text:find("Highest score:", 1, true) then scoreboard_text = text end
    return original_printf(text, ...)
  end
  game:draw()
  love.graphics.printf = original_printf
  suite:assert_true(scoreboard_text and scoreboard_text:find("Highest score: " .. peak, 1, true)
      and scoreboard_text:find("Games won:", 1, true) and scoreboard_text:find("Levels played:", 1, true),
    "The rendered loss scoreboard displays high score, games won, and levels played")
  game:update(4)
  suite:assert_equal(game.phase, "loss", "Loss waits for player input")
  game:keypressed("escape")
  suite:assert_equal(game.phase, "paused", "Escape on the scoreboard opens the menu")
  game:keypressed("return")
  suite:assert_equal(game.phase, "transitioning", "Continue uses the recovery shift animation")
  game:update(1.2)
  suite:assert_equal(game.phase, "playing", "Recovery skips the main menu")
  suite:assert_true(game.level == world, "Recovery preserves the same set of levels")
  suite:assert_equal(game.player_cell, checkpoint.cell, "Recovery restores the cheese position")
  suite:assert_equal(game.score, saved_score, "Recovery restores the cheese's saved points")
  suite:assert_equal(game.run.progress, saved_progress, "Restored points do not create new target progress")
  suite:assert_equal(#game.run.point_vector, checkpoint.vector_size, "Recovery restores the saved point vector")
  suite:assert_equal(game.scoreboard.total, game.score, "Checkpoint recovery keeps score representations synchronized")

  game = fixture()
  game:resume_game()
  game.run.target = 1000000
  game:shift_up()
  game:update(1.2)
  suite:assert_equal(game.player_cell, 0, "Shift falls back to the start when no cheese was collected")
  for _, event in ipairs({"key", "button", "axis", "click", "touch", "wheel"}) do
    game:award_points("snake_constricts", -game.score)
    game:check_outcome()
    if event == "key" then game:keypressed("z")
    elseif event == "button" then game:gamepadpressed("x")
    elseif event == "axis" then game:gamepadaxis("leftx", 1)
    elseif event == "click" then game:mousepressed(10, 10, 1)
    elseif event == "touch" then game:touchpressed(1, 10, 10)
    else game:wheelmoved(0, 1) end
    suite:assert_equal(game.phase, "transitioning", event .. " input restarts from the scoreboard")
    game:update(1.2)
    suite:assert_equal(game.score, 25, "Recovery without cheese restores starting points")
  end

  game = fixture()
  game:resume_game()
  for _, current in ipairs(game.boards) do game.run:visit_board(current.id) end
  local target, old_vector, old_world = game.run.target, game.run.point_vector, game.level
  game:award_points("path_step", target)
  game:check_outcome()
  suite:assert_equal(game.phase, "transitioning", "Reaching the total target automatically starts the win transition")
  suite:assert_equal(game.last_run.outcome, "win", "A win is recorded before the next game starts")
  suite:assert_true(game.last_run.wins == 1 and game.last_run.outcomes == "W", "Winning summaries include the W result")
  history = assert(Scoring.load(game.config.scores, require("game").scores_filesystem))
  local wins, levels = history.totals.games_won, history.totals.levels_played
  suite:assert_true(wins > 0 and levels >= #game.boards, "Lifetime games won and levels played are persisted")
  game:check_outcome()
  suite:assert_equal(game.score_history.totals.games_won, wins, "Win processing is idempotent")
  game:update(0.6)
  suite:assert_true(game.level ~= old_world, "Win transition creates a fresh set of levels at its midpoint")
  suite:assert_true(game.run.target >= math.ceil(target * 1.25), "The next game's target grows by at least 25 percent")
  suite:assert_true(game.run.point_vector ~= old_vector and #game.run.point_vector == 0,
    "Every new game gets a fresh point vector")
  suite:assert_equal(game.score, 25, "Automatic new games reset starting points")
  suite:assert_equal(game.run.progress, 0, "Starting points do not count toward the new target")
  suite:assert_equal(game.player_cell, 0, "The new game starts at the top-left")
  game:update(0.6)
  suite:assert_equal(game.phase, "playing", "Winning restarts directly into gameplay")

  game = fixture()
  local height = game:get_layout().status_y
  game:mousepressed(love.graphics.getWidth() / 2, height * 0.4 + 5, 1)
  suite:assert_equal(game.phase, "playing", "Mouse menu selection can start gameplay")
  game.run.target = 1000000
  game.active_powers.shield = 1e9
  local body = game.physics.bodies.player
  local movement_input = game.movement_input
  game.movement_input = function() return 1, 0 end
  game:update_player_physics(0.1)
  suite:assert_true(math.abs(body.column - 1.3) < 1e-9 and body.row == 1,
    "Arcade steering moves smoothly at running speed without falling")
  game.movement_input = function() return 0, 0 end
  local column, row, speed = body.column, body.row, game.physics:speed_limit("player")
  game:keypressed("space")
  suite:assert_true(game.jump_elapsed == 0 and game.physics:speed_limit("player") == speed,
    "A visual hop does not increase movement speed")
  suite:assert_true(not game:jump(), "Hops cannot be retriggered in midair")
  game:update(0.175)
  local height_at_peak = game:jump_height(40)
  suite:assert_true(math.abs(height_at_peak - 16) < 1e-9, "The short hop reaches its peak after 0.175 seconds")
  suite:assert_true(body.column == column and body.row == row and body.vx == 0 and body.vy == 0,
    "Hopping and releasing input add no thrust, gravity or drift")
  game:update(0.18)
  suite:assert_true(game.jump_elapsed == nil and game:jump_height(40) == 0, "Hops land after 0.35 seconds")
  game:award_points("path_step", 50)
  game:jump()
  game:update(0.175)
  suite:assert_true(math.abs(game:jump_height(40) - height_at_peak) < 1e-9,
    "More points do not change hop height or timing")
  game:move("right")
  game:keypressed("right")
  suite:assert_equal(game.movement_path, nil, "Keyboard input does not leave a waypoint after release")
  game:gamepadpressed("dpright")
  game:gamepadaxis("leftx", 0.8)
  suite:assert_equal(game.movement_path, nil, "Gamepad input does not leave a waypoint after release")
  game:keypressed("e")
  game:update_rotation(0.05)
  suite:assert_equal(game:screen_direction("right"), "right",
    "Swipe directions use the visible rotation rather than jumping ahead to its target")
  game.movement_input = movement_input
  local is_down, joysticks = love.keyboard.isDown, love.joystick.getJoysticks
  love.keyboard.isDown = function(...) return select(1, ...) == "right" end
  love.joystick.getJoysticks = function() return {} end
  game:update_player_physics(0.01)
  love.keyboard.isDown, love.joystick.getJoysticks = is_down, joysticks
  local c, s = math.cos(game.rotation_angle), math.sin(game.rotation_angle)
  suite:assert_true(math.abs(body.vx * c - body.vy * s - game.physics:speed_limit("player")) < 1e-9
      and math.abs(body.vx * s + body.vy * c) < 1e-9,
    "Held right input stays screen-right throughout the rotation animation")
  game.movement_input = function() return 0, 0 end
  game:update_rotation(2)
  column, row = body.column, body.row
  game:update_player_physics(1)
  suite:assert_true(body.column == column and body.row == row,
    "A rotated view applies no passive forces to an idle player")
  suite:assert_equal(game:screen_direction("right"), "up", "Directional controls remain screen-relative after rotation")
  game:move_toward_cell(2, 1)
  game:update_player_physics(1)
  suite:assert_true(math.abs(body.column - 2) < 1e-9 and math.abs(body.row - 1) < 1e-9
      and game.movement_path == nil and body.vx == 0 and body.vy == 0,
    "Pointer waypoints still reach their cell center and stop without overshooting")
  game.book_inventory, game.ability_cooldown = {"shield"}, 0
  game.active_powers = {}
  game:keypressed("b")
  suite:assert_true(game.active_powers.shield ~= nil and not game:apply_score_event("snake_constricts"),
    "Bonus books still grant working shield abilities")
  game:open_menu()
  local grader = game.grader.key
  game.menu_selection = 2
  game:keypressed("return")
  suite:assert_true(game.grader.key ~= grader and game.phase == "paused", "The grader menu option remains available")
  game.menu_selection = 3
  game:keypressed("return")
  suite:assert_true(game.about_open, "The About / Rules menu option remains available")
  game:keypressed("return")
  suite:assert_true(not game.about_open and #UI.options(game) == 4, "About returns to all four menu options")

  local Guide = require("guide")
  local tiny_cells = {
    [0] = {row = 1, column = 1, board_id = 1},
    [1] = {row = 1, column = 2, board_id = 1},
    [2] = {row = 2, column = 1, board_id = 1},
    [3] = {row = 2, column = 2, board_id = 1},
  }
  local tiny = {id = 1, id_offset = 0, rows = 2, columns = 2,
    start_cell = 0, goal_cell = 2, scoring_path = {0, 1, 3, 2}}
  Guide.new({tiny}, tiny_cells)
  suite:assert_equal(tiny.book_cell, nil, "A board with no off-path tiles does not place a book on the guide path")

  local run = Run.new(100)
  run:visit_board(1)
  run:add("cheese_collected", 25)
  run:save_checkpoint(1)
  run:add("snake_constricts", -50)
  local summary = run:summary("loss", 1)
  run.reported_levels = run.levels_played
  run:restore()
  suite:assert_equal(run.progress, 25, "Checkpoint restoration never awards an extra 25 target points")
  suite:assert_equal(run:summary("win", 1).levels_played_delta, 0,
    "Replaying an existing checkpoint does not count the same level twice")
  suite:assert_equal(summary.peak_score, 50, "Peak score survives a losing segment")
end
