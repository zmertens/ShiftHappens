return function(suite, new_game)
  local json = require("json")
  local Physics = require("physics")

  print("\nTesting platform movement prototype...")
  local physics = Physics.new()
  local body = physics:spawn("player", 1, 1, 32)
  local platforms = {
    {id = 10, row = 2, column = 1},
    {id = 11, row = 2, column = 2},
    {id = 12, row = 2, column = 3},
  }
  physics:enable_platformer("player", platforms)
  physics:place_on_platform("player", platforms[1])
  suite:assert_true(body.grounded and physics:platform_cell("player") == 10,
    "Platform bodies start grounded on a path tile")

  physics:drive("player", 1)
  physics:update(0.1)
  local moving_column, moving_velocity = body.column, body.vx
  suite:assert_true(moving_column > 1 and moving_velocity > 0,
    "Horizontal input accelerates the player along the path")
  physics:update(0.01)
  suite:assert_true(body.column > moving_column and body.vx > 0,
    "Releasing input preserves momentum instead of stopping immediately")
  suite:assert_true(physics:jump("player") and body.vy < 0 and not body.grounded,
    "Jumping applies an upward impulse only while grounded")
  suite:assert_true(not physics:jump("player"), "Platform jumps cannot be repeated in midair")
  local jump_row = body.row
  physics:update(0.05)
  suite:assert_true(body.row < jump_row, "Jump velocity moves the player above the path")

  for _ = 1, 240 do physics:update(1 / 120) end
  suite:assert_true(body.grounded and body.row < 2 and physics:platform_cell("player") ~= nil,
    "Gravity lands the player back on the path without tunneling")

  local rotations = {
    {turns = 0, tangent_x = 1, tangent_y = 0, gravity_x = 0, gravity_y = 1},
    {turns = 1, tangent_x = 0, tangent_y = -1, gravity_x = 1, gravity_y = 0},
    {turns = 2, tangent_x = -1, tangent_y = 0, gravity_x = 0, gravity_y = -1},
    {turns = 3, tangent_x = 0, tangent_y = 1, gravity_x = -1, gravity_y = 0},
  }
  for _, rotation in ipairs(rotations) do
    local rotated = Physics.new()
    local rotated_body = rotated:spawn("player", 2, 2, 32)
    rotated:enable_platformer("player", {{id = 20, row = 2, column = 2}})
    rotated:set_platform_rotation("player", rotation.turns)
    rotated:place_on_platform("player", {id = 20, row = 2, column = 2})
    rotated:drive("player", 1)
    rotated:update(0.01)
    local tangent_velocity = rotated_body.vx * rotation.tangent_x
      + rotated_body.vy * rotation.tangent_y
    suite:assert_true(tangent_velocity > 0,
      "Platform movement remains screen-horizontal after quarter-turn rotation")
    rotated:place_on_platform("player", {id = 20, row = 2, column = 2})
    suite:assert_true(rotated:jump("player"), "Rotated platform bodies can jump while grounded")
    local gravity_velocity = rotated_body.vx * rotation.gravity_x
      + rotated_body.vy * rotation.gravity_y
    suite:assert_true(gravity_velocity < 0,
      "Platform jumps always push opposite the current gravity")
    for _ = 1, 240 do rotated:update(1 / 120) end
    suite:assert_true(rotated_body.grounded and rotated:platform_cell("player") == 20,
      "Rotated gravity lands the player on the mouse path")
  end

  local config = json.decode(assert(love.filesystem.read("init.json")))
  config.maze_file = nil
  config.platform_movement = true
  config.auto_run = false
  config.seed = 2468
  local game = new_game(config)
  game:resume_game()
  game.run.target = 1000000
  local game_body = game.physics.bodies.player
  suite:assert_equal(game_body.mode, "platform", "Configured games enable platform physics")
  suite:assert_equal(#game_body.platforms, #game.boards[1].scoring_path,
    "The first board mouse path provides every platform tile")
  suite:assert_true(game_body.grounded and game_body.row < game.cells[game.player_cell].row,
    "The player is positioned on top of the first mouse-path tile")
  suite:assert_true(game:rotate_level(1) and game.rotation_turns == 1
      and game_body.gravity_turns == 1,
    "Platform rotation changes both the view and gravity")
  suite:assert_true(game:rotate_level(-1) and game.rotation_turns == 0
      and game_body.gravity_turns == 0,
    "Counter-rotation restores the original platform gravity")

  local start_cell = game.player_cell
  game_body.row = game.rows + 4
  game:update_player_physics(1 / 60)
  suite:assert_equal(game.player_cell, start_cell, "Falling outside the prototype respawns at the start")
  suite:assert_true(game_body.grounded and game_body.vx == 0 and game_body.vy == 0,
    "Fall recovery restores a stable grounded body")
  game.music:stop()

  config.maze_file = "test_mazes.json"
  local world = new_game(config)
  world:resume_game()
  world.run.target = 1000000
  world.movement_input = function() return 0, 0 end
  local Guide = require("guide")
  local function mouse_count()
    local count = 0
    for _, entity in ipairs(world.entities.list) do
      if entity.type == "mouse" then count = count + 1 end
    end
    return count
  end
  suite:assert_equal(mouse_count(), 1, "Only the first platform mouse spawns initially")
  suite:assert_true(world.boards[2].mouse == nil and world.boards[3].mouse == nil,
    "Later platform mice wait for the preceding mouse")
  local solid = {}
  for _, tile in ipairs(world.physics.bodies.player.platforms) do solid[tile.id] = true end
  for index, board in ipairs(world.boards) do
    local connected = true
    for step, id in ipairs(board.mouse_path) do
      connected = connected and solid[id] == true and world.guide.platform_cells[id] == true
      if step > 1 then
        local a, b = world.cells[board.mouse_path[step - 1]], world.cells[id]
        connected = connected and math.abs(a.row - b.row) + math.abs(a.column - b.column) == 1
      end
    end
    suite:assert_true(connected, "Every platform mouse path has adjacent, solid yellow tiles")
    local mouse = board.mouse
    world.guide:update((#board.mouse_path + 1) / Guide.SPEED_RATIO, 1, world.score,
      world.player_cell, world.entities)
    suite:assert_equal(mouse.cell, board.mouse_path[#board.mouse_path],
      "The platform mouse stops at its path endpoint")
    suite:assert_true(not world.guide:catch(mouse.cell, world.entities) and board.mouse == mouse,
      "Touching a platform mouse does not replace it")
    local next_board = world.boards[index + 1]
    if next_board then
      local next_mouse = next_board.mouse
      suite:assert_true(next_mouse ~= nil and next_mouse.path_index == 1 and next_mouse.fraction == 0,
        "The next mouse spawns at its entry without skipping ahead")
      local exit, entry = world.cells[mouse.cell], world.cells[next_mouse.cell]
      suite:assert_true(exit.row == entry.row and entry.column == exit.column + 1,
        "Mouse handoffs use adjacent cells for both taller and shorter boards")
      suite:assert_true(next_board.visited_path_cells[next_mouse.cell],
        "The next mouse illuminates its entry tile")
      world.physics:place_on_platform("player", entry)
      world.player_cell = exit.id
      world:select_board(index)
      world:update_player_physics(1 / 120)
      suite:assert_equal(world.active_board, index + 1,
        "Landing on the next mouse path advances the active board")
      suite:assert_true(world.physics.bodies.player.grounded,
        "The adjacent next-board path supports the player at the seam")
    end
    suite:assert_equal(mouse_count(), math.min(index + 1, #world.boards),
      "Each handoff adds exactly one mouse and retains completed mice")
  end
  local last = world.boards[#world.boards]
  local last_mouse = last.mouse
  world.guide:update(10, 1, world.score, world.player_cell, world.entities)
  suite:assert_true(last.mouse == last_mouse and last_mouse.cell == last.goal_cell,
    "The final mouse stays stopped without looping or spawning duplicates")
  world.run:save_checkpoint(last.mouse_path[1])
  world:teleport_to_checkpoint(false)
  suite:assert_true(last.mouse == last_mouse and mouse_count() == #world.boards,
    "Checkpoint recovery preserves mouse handoff progress")
  world.music:stop()
end
