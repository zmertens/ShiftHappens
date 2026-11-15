return function(suite, new_game)
  local json = require("json")

  print("\nTesting seamless auto-run...")
  local config = json.decode(assert(love.filesystem.read("init.json")))
  config.maze_file = "test_mazes.json"
  config.platform_movement = true
  config.auto_run = true
  config.seed = 1357
  local game = new_game(config)
  game:resume_game()
  game.run.target = 1000000

  suite:assert_true(game.guide.auto_run and #game.guide.route > #game.boards[1].scoring_path,
    "Auto-run builds one route beyond the first board")
  for _, board in ipairs(game.boards) do
    suite:assert_true(game.guide.route_cells[board.start_cell]
        and game.guide.route_cells[board.goal_cell],
      "The seamless route includes every board endpoint")
  end

  local mouse_count = 0
  for _, entity in ipairs(game.entities.list) do
    if entity.type == "mouse" then mouse_count = mouse_count + 1 end
  end
  suite:assert_equal(mouse_count, 1, "Auto-run uses one guide mouse across all boards")

  local body = game.physics.bodies.player
  local start_row, start_column = body.row, body.column
  game:update_player_physics(0.25)
  suite:assert_true(body.row ~= start_row or body.column ~= start_column,
    "Auto-run advances the player without directional input")
  suite:assert_true(body.row >= 1 and body.row <= game.rows
      and body.column >= 1 and body.column <= game.columns,
    "Route tethering keeps the player inside the generated world")

  local mouse = game.guide.mouse
  local mouse_index = mouse.route_index
  game.guide:update(0.5, game.physics:speed_limit("player"), game.score, game.player_cell, game.entities)
  suite:assert_true(mouse.route_index ~= mouse_index or mouse.fraction > 0,
    "The guide mouse continues moving along the global route")

  game.auto_route_index = #game.guide.route
  game.auto_route_fraction = 0.95
  local final_id = game.guide.route[#game.guide.route]
  game.player_cell = final_id
  local final = game.cells[final_id]
  body.row, body.column = final.row, final.column
  game:update_player_physics(0.1)
  suite:assert_true(game.auto_route_index < #game.guide.route,
    "The final configured board loops seamlessly toward the first")
  suite:assert_equal(game.phase, "playing", "Looping the route does not stop or regenerate the game")

  local checkpoint = game.guide.route[math.min(3, #game.guide.route)]
  game.run:save_checkpoint(checkpoint)
  game:set_auto_route_cell(game.guide.route[#game.guide.route])
  game:shift_up()
  game:update(1.2)
  suite:assert_equal(game.player_cell, checkpoint,
    "Shift recovery places auto-run back on the checkpoint route")
  game.music:stop()
end
