local json = require("json")
local Game = require("game")
local real_new = Game.new
local function default_new(config)
  config = config or json.decode(assert(love.filesystem.read("init.json")))
  config.platform_movement = false
  config.auto_run = false
  return real_new(config)
end
-- Keep test runs out of the player's real score history.
local score_files = {}
Game.scores_filesystem = {
  getInfo = function(path) return score_files[path] and {type = "file"} or nil end,
  read = function(path) return score_files[path] end,
  write = function(path, data) score_files[path] = data; return true end,
}
-- Legacy fixtures deliberately use the original single-board difficulty ladder,
-- independent of the player's JSON world and asset/audio selections.
Game.new = function(config)
  if not config then
    config = json.decode(assert(love.filesystem.read("init.json")))
    config.maze_file = nil
  end
  local game = default_new(config)
  game:start_level(3)
  game.run.target = 1000000
  return game
end

local TestSuite = {}
TestSuite.__index = TestSuite

function TestSuite:new()
  local self = setmetatable({}, TestSuite)
  self.tests_passed = 0
  self.tests_failed = 0
  self.results = {}
  return self
end

function TestSuite:assert_equal(actual, expected, message)
  if actual ~= expected then
    self.tests_failed = self.tests_failed + 1
    table.insert(self.results, {
      status = "FAIL",
      message = message or "Assertion failed",
      expected = expected,
      actual = actual,
    })
    return false
  else
    self.tests_passed = self.tests_passed + 1
    table.insert(self.results, {
      status = "PASS",
      message = message or "Assertion passed",
    })
    return true
  end
end

function TestSuite:assert_true(condition, message)
  if not condition then
    self.tests_failed = self.tests_failed + 1
    table.insert(self.results, {
      status = "FAIL",
      message = message or "Expected true",
    })
    return false
  else
    self.tests_passed = self.tests_passed + 1
    table.insert(self.results, {
      status = "PASS",
      message = message or "Condition true",
    })
    return true
  end
end

function TestSuite:print_summary()
  print("\n=== Test Summary ===")
  print(("Tests Passed: %d"):format(self.tests_passed))
  print(("Tests Failed: %d"):format(self.tests_failed))
  for i, result in ipairs(self.results) do
    print(("[%d] %s: %s"):format(i, result.status, result.message))
    if result.expected then
      print(("    Expected: %s, Got: %s"):format(tostring(result.expected), tostring(result.actual)))
    end
  end
end

local suite = TestSuite:new()

print("Testing Game initialization...")
local game = Game.new()

suite:assert_true(game ~= nil, "Game instance created")
suite:assert_equal(game.rows, 10, "Game has 10 rows")
suite:assert_equal(game.columns, 10, "Game has 10 columns")
suite:assert_equal(game.player_cell, 0, "Player starts at cell 0")
suite:assert_equal(game.goal_cell, 99, "Goal is at cell 99")
suite:assert_equal(next(game.active_powers), nil, "New game starts without active powers")
suite:assert_equal(game.ability_cooldown, 0, "New game starts without ability cooldown")
suite:assert_true(game.grader ~= nil, "Grader initialized")
suite:assert_true(game.run ~= nil, "Run state initialized")
suite:assert_equal(game.config.show_tile_walls, false, "Tile walls are hidden by default")

print("\nTesting scoring path...")
suite:assert_true(#game.scoring_path > 0, "Scoring path calculated")
suite:assert_equal(game.scoring_path[1], 0, "Path starts at cell 0")
suite:assert_equal(game.scoring_path[#game.scoring_path], 99, "Path ends at goal cell 99")

print("\nTesting Grader ruleset...")
suite:assert_equal(game.grader.ruleset.name, "Classic", "Default grader is Classic")
suite:assert_equal(game.grader.ruleset.difficulty, 1.0, "Classic difficulty is 1.0")
suite:assert_equal(game.grader.ruleset.bonus_multiplier, 1.0, "Classic bonus multiplier is 1.0")

print("\nTesting event ledger...")
local test_points = game.grader:apply_ruleset("path_step", 10)
suite:assert_equal(test_points, 10, "Path step points recorded correctly")
suite:assert_equal(#game.grader:get_ledger(), 1, "Event added to ledger")

print("\nTesting entity placement...")
suite:assert_true(game.entities:find("mouse") ~= nil, "A mouse spawned with the level")
suite:assert_true(game.entities:find("snake") ~= nil, "A snake spawned with the level")
suite:assert_true(not pcall(game.entities.spawn, game.entities, "fire", 5),
  "Fire is no longer a board entity")

print("\nTesting entity sprites...")
local sprites = game.entity_sprites
suite:assert_true(game.entities.sprites == sprites, "Game entities use the loaded sprite cache")
suite:assert_equal(#sprites.snake.quads[1], 10, "Snake has ten animation frames in row one")
suite:assert_equal(#sprites.mouse.quads, 4, "Mouse has four directional rows")
suite:assert_equal(#sprites.mouse.quads[1], 3, "Mouse has three frames per direction")
local cheese_x, cheese_y, cheese_width, cheese_height = sprites.cheese.quads[1][1]:getViewport()
suite:assert_true(cheese_x == 16 and cheese_y == 96 and cheese_width == 16 and cheese_height == 16,
  "Cheese selects the 16-pixel tile at row seven, column two")
local Entities = require("entities")
suite:assert_equal(next(Entities.load_sprites({})), nil, "Legacy configurations retain entity markers")
local valid_sprite_dimensions, sprite_error = pcall(Entities.load_sprites,
  {snake_spritesheet = game.config.mouse_spritesheet})
suite:assert_true(not valid_sprite_dimensions
    and tostring(sprite_error):find("Invalid snake spritesheet dimensions", 1, true) ~= nil,
  "Incorrect configured sprite dimensions fail with an explanatory error")
local sprite_cells = {
  [0] = {row = 2, column = 2, links = {}},
  [1] = {row = 3, column = 2, links = {}},
  [2] = {row = 2, column = 1, links = {}},
  [3] = {row = 2, column = 3, links = {}},
  [4] = {row = 1, column = 2, links = {}},
}
local sprite_entities = Entities.new(sprite_cells, 3, 3, sprites)
local sprite_mouse = sprite_entities:spawn("mouse", 0)
sprite_entities:spawn("snake", 0)
sprite_entities:spawn("cheese", 0)
local sprite_layout = {x = 0, y = 0, tile_width = 32, tile_height = 32, visible_cells = {[0] = true}}
local sprite_canvas = love.graphics.newCanvas(96, 96)
local original_entity_draw = love.graphics.draw
local drawn_sprites = {}
love.graphics.draw = function(image, quad, x, y, rotation, sx, sy, ox, oy)
  drawn_sprites[image] = {quad = quad, x = x, y = y, sx = sx, sy = sy, ox = ox, oy = oy}
  return original_entity_draw(image, quad, x, y, rotation, sx, sy, ox, oy)
end
local function draw_sprite_entities()
  drawn_sprites = {}
  love.graphics.push("all")
  love.graphics.setCanvas(sprite_canvas)
  love.graphics.clear(0, 0, 0, 0)
  sprite_entities:draw(sprite_layout)
  love.graphics.pop()
end
draw_sprite_entities()
suite:assert_true(drawn_sprites[sprites.snake.image].quad == sprites.snake.quads[1][1],
  "Snake renders the first frame of row one")
suite:assert_true(drawn_sprites[sprites.mouse.image].quad == sprites.mouse.quads[1][1],
  "Mouse initially renders facing down")
local cheese_draw = drawn_sprites[sprites.cheese.image]
suite:assert_true(cheese_draw.x == 48 and cheese_draw.y == 48 and cheese_draw.sx == 2
    and cheese_draw.sy == 2 and cheese_draw.ox == 8 and cheese_draw.oy == 8,
  "Cheese is centered and scaled from 16 to 32 pixels")
local first_sprite_pixels = sprite_canvas:newImageData():getString()
sprite_entities:update(0.125)
draw_sprite_entities()
suite:assert_true(drawn_sprites[sprites.snake.image].quad == sprites.snake.quads[1][2],
  "Snake advances one frame after 0.125 seconds without moving cells")
suite:assert_true(drawn_sprites[sprites.mouse.image].quad == sprites.mouse.quads[1][2],
  "Mouse advances one frame after 0.125 seconds")
suite:assert_true(drawn_sprites[sprites.cheese.image].quad == sprites.cheese.quads[1][1],
  "Cheese remains unanimated")
suite:assert_true(sprite_canvas:newImageData():getString() ~= first_sprite_pixels,
  "Animated sprite frames change actual rendered pixels")
sprite_entities:update(1.125)
draw_sprite_entities()
suite:assert_true(drawn_sprites[sprites.snake.image].quad == sprites.snake.quads[1][1],
  "Snake loops after ten frames")
for row, facing in ipairs({"down", "left", "right", "up"}) do
  sprite_mouse.cell = 0
  sprite_cells[0].links = {next = row}
  sprite_entities.move_timer = 0
  sprite_entities:update(1)
  suite:assert_equal(sprite_mouse.facing, facing, "Mouse movement selects facing " .. facing)
  sprite_layout.visible_cells[row] = true
  draw_sprite_entities()
  local _, row_y = drawn_sprites[sprites.mouse.image].quad:getViewport()
  suite:assert_equal(row_y, (row - 1) * 32, "Mouse renders the directional row for " .. facing)
end
sprite_layout.visible_cells = {}
draw_sprite_entities()
suite:assert_equal(next(drawn_sprites), nil, "Offscreen entity sprites are culled")
love.graphics.draw = original_entity_draw
game:open_menu()
local paused_animation_elapsed = game.entities.animation_elapsed
game:update(1)
suite:assert_equal(game.entities.animation_elapsed, paused_animation_elapsed, "Pause freezes entity animations")
game:resume_game()

print("\nTesting movement to path cell...")
game:enter_cell(game.scoring_path[2])
suite:assert_equal(game.player_cell, game.scoring_path[2], "Player moved to cell")
suite:assert_true(game.visited_path_cells[game.scoring_path[2]], "Path cell marked as visited")

print("\nTesting score event application...")
local initial_score = game.score
local ledger_before = #game.grader:get_ledger()
game:apply_score_event("cheese_collected")
suite:assert_true(game.score > initial_score, "Score increased after event")
suite:assert_equal(#game.grader:get_ledger(), ledger_before + 1, "Event added to grader ledger")

print("\nTesting hazard penalties...")
local hazard_event_before = #game.grader:get_ledger()
local hazard_points = game.grader:apply_ruleset("snake_constricts", -25)
suite:assert_equal(hazard_points, -25, "Hazard penalty applied")
suite:assert_equal(#game.grader:get_ledger(), hazard_event_before + 1, "Hazard event logged")
suite:assert_equal(require("grader").new("fan"):apply_ruleset("snake_constricts", -25), -18.75,
  "Non-classic graders weight hazards by their hazard penalty")

print("\nTesting grader total score...")
local total = game.grader:total_score()
suite:assert_true(total >= 0, "Grader computes total score")

print("\nTesting grader mask corrections...")
local Grader = require("grader")
local mask = Grader.blank_mask(4, 4)
suite:assert_equal(#mask, 6, "Mask has rows plus border")
suite:assert_equal(#mask[1], 6, "Mask line has columns plus border")
local corrections = {{row = 2, column = 3, mark = "S"}, {row = 4, column = 4, mark = "$"}}
local annotated = game.grader:place_corrections(mask, corrections)
suite:assert_equal(annotated[3]:sub(4, 4), "S", "Snake spawn marked in mask")
suite:assert_equal(annotated[5]:sub(5, 5), "$", "Path end marked in mask")
local finalized = Grader.finalize_mask(annotated)
suite:assert_equal(finalized[3]:sub(4, 4), ".", "Marks finalize to traversable cells")
suite:assert_true(game.grader:predict_score(corrections) ~= 0, "Grader predicts a score from corrections")

print("\nTesting physics system...")
local physics_game = Game.new()
local Physics = require("physics")
local physics = Physics.new()
physics:spawn("test_entity", 5, 5, 32)
suite:assert_true(physics.bodies["test_entity"] ~= nil, "Physics body spawned successfully")
local row, col = physics:cell("test_entity")
suite:assert_equal(row, 5, "Physics body row initialized")
suite:assert_equal(col, 5, "Physics body column initialized")
physics:steer("test_entity", "right")
physics:update(0.016)
local new_row, new_col = physics:cell("test_entity")
suite:assert_true(physics.bodies.test_entity.column > col, "Steering produces fractional movement")
suite:assert_true(math.abs(physics.bodies.test_entity.column - col - 3 * 0.016) < 1e-9,
  "Running starts immediately and integrates in cells rather than pixels")
suite:assert_equal(new_col, col, "One movement frame does not jump a whole cell")
local offset_x, offset_y = physics:offset("test_entity")
suite:assert_true(offset_x ~= nil and offset_y ~= nil, "Physics offset computed correctly")
local scaled_x = physics:offset("test_entity", 64, 48)
suite:assert_true(math.abs(scaled_x - offset_x * 2) < 1e-9, "Visual offset uses the current tile width")

local function simulate_physics(fps)
  local system = Physics.new()
  local body = system:spawn("player", 1, 1)
  for _ = 1, fps do
    system:steer("player", "right")
    system:update(1 / fps)
  end
  local speed = body.vx
  for _ = 1, fps do system:update(1 / fps) end
  return body.column, body.vx, speed
end
local position_60, coast_speed, driven_speed = simulate_physics(60)
local position_120 = simulate_physics(120)
local position_30 = simulate_physics(30)
suite:assert_equal(driven_speed, 3, "Held input reaches the full running speed")
suite:assert_equal(coast_speed, 0, "Releasing input stops movement completely")
suite:assert_true(math.abs(position_60 - 4) < 1e-9, "Releasing input adds no coasting distance")
suite:assert_true(math.abs(position_60 - position_120) < 1e-9
    and math.abs(position_60 - position_30) < 1e-9, "Motion is consistent at 30, 60 and 120 Hz")
local diagonal = Physics.new()
local diagonal_body = diagonal:spawn("player", 1, 1)
diagonal:steer("player", "right")
diagonal:steer("player", "down")
diagonal:update(0.25)
local distance = math.sqrt((diagonal_body.row - 1) ^ 2 + (diagonal_body.column - 1) ^ 2)
suite:assert_true(math.abs(distance - 0.75) < 1e-9, "Diagonal input has no running speed advantage")
diagonal_body.speed_multiplier = 2
local start_column = diagonal_body.column
diagonal:steer("player", "right")
diagonal:update(0.25)
suite:assert_true(math.abs(diagonal_body.column - start_column - 1.5) < 1e-9
    and diagonal_body.vy == 0, "Speed multipliers affect running without retaining the old direction")

print("\nTesting shader system...")
local Shaders = require("shaders")
local shaders = Shaders.new()
suite:assert_true(shaders.programs ~= nil, "Shaders module initialized")
suite:assert_true(shaders:set_active("wave"), "Wave shader activated")
suite:assert_equal(shaders.active, "wave", "Active shader set to wave")
shaders:update_uniforms(0.016, 0.5)
suite:assert_true(shaders.uniforms.phase ~= nil, "Shader uniforms updated")
suite:assert_true(shaders.programs.shift ~= nil, "Vivid shift shader compiles on the actual runtime")
suite:assert_true(shaders.programs.blur ~= nil, "Blur shader compiles on the actual runtime")
suite:assert_true(shaders.programs.pixelate ~= nil, "Pixelate shader compiles on the actual runtime")

print("\nTesting transition shader pixels and graphics state...")
local output = love.graphics.newCanvas(64, 64)
local function render_test_scene()
  love.graphics.setColor(0.15, 0.25, 0.35, 1)
  love.graphics.rectangle("fill", 0, 0, 64, 64)
  love.graphics.setColor(0.8, 0.1, 0.2, 1)
  love.graphics.rectangle("fill", 0, 0, 32, 64)
end
local function transition_pixel(progress, direction)
  love.graphics.push("all")
  love.graphics.setCanvas(output)
  love.graphics.clear()
  love.graphics.setColor(0.3, 0.4, 0.5, 1)
  shaders:composite_with_effect(64, 64, render_test_scene, {
    progress = progress, origin = {0.5, 0.5}, direction = direction or 1,
  })
  suite:assert_true(love.graphics.getCanvas() == output, "Compositor restores the caller's canvas")
  local r, g, b = love.graphics.getColor()
  suite:assert_true(math.abs(r - 0.3) < 1e-6 and math.abs(g - 0.4) < 1e-6 and math.abs(b - 0.5) < 1e-6,
    "Compositor restores the caller's drawing color")
  suite:assert_true(love.graphics.getShader() == nil, "Compositor does not leak its shader into the status box")
  love.graphics.pop()
  local pixels = output:newImageData()
  return {pixels:getPixel(3, 32)}
end
local first = transition_pixel(0)
local cached_canvas = shaders.canvas
local peak = transition_pixel(0.5)
local last = transition_pixel(1)
local vivid = transition_pixel(0.25)
local down_peak = transition_pixel(0.5, -1)
suite:assert_true(shaders.canvas == cached_canvas, "Compositor reuses its canvas between frames")
suite:assert_true(math.abs(first[1] - 0.8) < 0.02 and math.abs(first[2] - 0.1) < 0.02,
  "Transition begins with the unmodified outgoing scene")
suite:assert_true(math.abs(last[1] - first[1]) < 0.02 and math.abs(last[3] - first[3]) < 0.02,
  "Transition finishes with the unmodified incoming scene")
suite:assert_true(math.abs(peak[1] - 1) < 0.02 and math.abs(peak[2] - 0.72) < 0.02
  and math.abs(peak[3] - 0.18) < 0.02, "Gold peak conceals the board swap")
suite:assert_true(math.abs(vivid[1] - first[1]) + math.abs(vivid[2] - first[2])
  + math.abs(vivid[3] - first[3]) > 0.02, "Transition produces measurable vivid color and ripple changes")
suite:assert_true(down_peak[3] > down_peak[1] and down_peak[1] > down_peak[2],
  "Downshift has a distinct purple palette")

print("\nTesting persistent procedural background and parallax...")
local Background = require("background")
local background = Background.new(1947)
local same_background = Background.new(1947)
local source_pixels = background.texture:newImageData()
suite:assert_equal(source_pixels:getString(), same_background.texture:newImageData():getString(),
  "Same background seed generates identical cached artwork")
suite:assert_equal(background.texture:getWidth(), 512, "Background uses a fixed-size cached texture")
suite:assert_true(shaders.programs.background ~= nil, "Background parallax shader compiles in LÖVE")
local transition_game = Game.new()
local persistent_background = transition_game.background
local persistent_texture = persistent_background.texture
local persistent_pixels = persistent_texture:newImageData():getString()
transition_game:start_level(3)
suite:assert_true(transition_game.background == persistent_background, "Level generation keeps the original background")
transition_game:shift_up()
transition_game:update(1.2)
suite:assert_true(transition_game.background.texture == persistent_texture, "Manual shifts do not recreate the texture")
transition_game.entities = Entities.new(transition_game.cells, transition_game.rows, transition_game.columns)
transition_game:enter_cell(transition_game.goal_cell)
transition_game:update(1.2)
suite:assert_true(transition_game.background == persistent_background, "Exploring keeps the original background")
transition_game:award_points("snake_constricts", -transition_game.score)
transition_game:check_outcome()
transition_game:recover_from_loss()
transition_game:update(1.2)
suite:assert_true(transition_game.background.texture == persistent_texture, "Loss recovery keeps the cached texture")
suite:assert_equal(persistent_texture:newImageData():getString(), persistent_pixels,
  "Background artwork remains unchanged throughout level transitions")
transition_game:open_menu()
local camera_x, camera_y = persistent_background.camera[1], persistent_background.camera[2]
transition_game:update(5)
suite:assert_equal(persistent_background.camera[1], camera_x, "Pause freezes horizontal parallax")
suite:assert_equal(persistent_background.camera[2], camera_y, "Pause freezes vertical parallax")
local stationary = {background.camera[1], background.camera[2]}
background:update(1, stationary[1], stationary[2])
suite:assert_equal(background.camera[1], stationary[1], "Stationary viewpoint does not animate the background")
background:update(0.1, 1, -1)
suite:assert_true(background.camera[1] > 0 and background.camera[1] < 1
  and background.camera[2] < 0 and background.camera[2] > -1, "Player viewpoint changes smoothly instead of jumping")

local function render_background(width, height)
  local target = love.graphics.newCanvas(width, height)
  love.graphics.push("all")
  love.graphics.setCanvas(target)
  love.graphics.clear()
  love.graphics.setColor(0.2, 0.3, 0.4, 1)
  background:draw(shaders.programs.background, width, height)
  suite:assert_true(love.graphics.getCanvas() == target, "Background drawing preserves the target canvas")
  suite:assert_true(love.graphics.getShader() == nil, "Background shader does not leak onto foreground sprites")
  local r, g, b = love.graphics.getColor()
  suite:assert_true(math.abs(r - 0.2) < 1e-6 and math.abs(g - 0.3) < 1e-6
    and math.abs(b - 0.4) < 1e-6, "Background drawing restores drawing colors")
  love.graphics.pop()
  return target:newImageData()
end
background.camera = {0, 0}
local neutral_pixels = render_background(160, 100)
local brightness_min, brightness_max = 1, 0
local opaque = true
for y = 10, 90, 4 do
  for x = 10, 150, 4 do
    local r, g, b, a = neutral_pixels:getPixel(x, y)
    local brightness = (r + g + b) / 3
    brightness_min = math.min(brightness_min, brightness)
    brightness_max = math.max(brightness_max, brightness)
    opaque = opaque and a == 1
  end
  suite:assert_true(opaque, "Background covers its viewport without transparent holes")
end
suite:assert_true(brightness_max - brightness_min > 0.04, "Generated maze produces a visible textured backdrop")
suite:assert_true(brightness_max < 0.5, "Backdrop remains subdued behind gameplay")
background.camera = {1, -1}
local shifted_pixels = render_background(160, 100)
suite:assert_true(neutral_pixels:getString() ~= shifted_pixels:getString(),
  "Parallax changes actual rendered pixels when the player viewpoint changes")
local repeat_pixels = render_background(160, 100)
suite:assert_equal(shifted_pixels:getString(), repeat_pixels:getString(),
  "Fixed viewpoint renders identically without time-based animation")
local original_texture = background.texture
local resized_pixels = render_background(200, 80)
suite:assert_true(background.texture == original_texture, "Resizing scales the cached pattern without regenerating it")
local _, _, _, resized_alpha = resized_pixels:getPixel(199, 79)
suite:assert_equal(resized_alpha, 1, "Resized background fills the new viewport")
suite:assert_equal(background.texture:newImageData():getString(), source_pixels:getString(),
  "Parallax rendering never modifies the generated texture")

require("test_scoring")(suite)
require("test_world_loading")(suite)
require("test_world_gameplay")(suite, default_new)
require("test_world_render")(suite, default_new)
require("test_player_aura")(suite, game)
require("test_random")(suite, default_new)
require("test_progression")(suite, default_new)
require("test_platform_movement")(suite, real_new)
require("test_auto_run")(suite, real_new)

print("\nTesting snake current-tile contact...")
for _, case in ipairs({{difficulty = 1, snakes = 2}, {difficulty = 3, snakes = 6}}) do
  local counts = {snake = 0}
  for _, spawn in ipairs(Entities.spawn_plan(20, 25, nil, case.difficulty)) do
    counts[spawn.type] = counts[spawn.type] + 1
  end
  suite:assert_equal(counts.snake, case.snakes, "Snake density is reduced at difficulty " .. case.difficulty)
end
local snake_cells = {
  [0] = {row = 1, column = 1, links = {right = 1}},
  [1] = {row = 1, column = 2, links = {}},
}
local snake_entities = Entities.new(snake_cells, 1, 2, game.entity_sprites)
local moving_snake = snake_entities:spawn("snake", 0)
suite:assert_equal(snake_entities:player_entered(0)[1], "snake_constricts",
  "Entering the snake's current tile causes contact damage")
suite:assert_equal(#snake_entities:update(1, 1), 0, "Snakes cause no movement contact on the first tick")
suite:assert_equal(moving_snake.cell, 0, "Snakes wait through the first movement tick")
suite:assert_equal(#snake_entities:update(1, 1), 0, "Snakes cause no movement contact on the second tick")
suite:assert_equal(moving_snake.cell, 0, "Snakes wait through the second movement tick")
local snake_movement_events = snake_entities:update(1, 1)
suite:assert_equal(snake_movement_events[1], "snake_constricts",
  "A snake moving onto the player causes contact damage")
suite:assert_equal(moving_snake.cell, 1, "Snake movement still advances its current tile")
suite:assert_equal(#snake_entities:player_entered(0), 0,
  "Previously occupied snake tiles are safe")
suite:assert_equal(snake_entities:player_entered(1)[1], "snake_constricts",
  "The snake's new current tile remains hazardous")
suite:assert_equal(moving_snake.trail, nil, "Snake movement leaves no trail to render")
suite:assert_equal(moving_snake.trail_consumed, nil, "Snake movement has no residual trail contact state")
suite:assert_equal(game.grader:predict_score({{mark = "S"}}),
  game.grader:apply_ruleset("snake_constricts", -25),
  "Snake mask scoring predicts current-tile contact damage")

local cached_entity_sprites = game.entity_sprites
game:start_level(game.shift_index)
suite:assert_true(game.entities.sprites == cached_entity_sprites,
  "Regenerating a level reuses loaded entity images and quads")

suite:print_summary()

if suite.tests_failed == 0 then
  print("\n✓ All tests passed!")
  os.exit(0)
else
  print(("\n✗ %d tests failed"):format(suite.tests_failed))
  os.exit(1)
end
