local json = require("json")
local Game = require("game")
local default_new = Game.new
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
  return default_new(config)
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
suite:assert_true(game.rule_checker ~= nil, "RuleChecker initialized")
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
local fire = game.entities:spawn("fire", 5)
suite:assert_true(fire ~= nil, "Entity spawned in cell")
suite:assert_equal(fire.type, "fire", "Entity type is fire")
suite:assert_true(game.entities:find("fire") ~= nil, "Entity findable by type")
suite:assert_true(game.entities:find("mouse") ~= nil, "A mouse spawned with the level")
suite:assert_true(game.entities:find("snake") ~= nil, "A snake spawned with the level")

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

print("\nTesting entity collision events...")
local events = game.entities:player_entered(5)
local saw_fire = false
for _, event in ipairs(events) do
  if event == "fire" then saw_fire = true end
end
suite:assert_true(saw_fire, "Entering a fire cell produces a fire event")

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
local hazard_points = game.grader:apply_ruleset("fire", -5)
suite:assert_equal(hazard_points, -5, "Hazard penalty applied")
suite:assert_equal(#game.grader:get_ledger(), hazard_event_before + 1, "Hazard event logged")
suite:assert_equal(require("grader").new("fan"):apply_ruleset("snake_constricts", -25), -18.75,
  "Non-classic graders weight hazards by their hazard penalty")

print("\nTesting RuleChecker win condition...")
game.book_collected = true
game.path_score = game.path_score_total
local is_win, msg = game.rule_checker:check_win(game.book_collected)
suite:assert_true(is_win, "Win condition detected when path complete and book collected")
suite:assert_true(game.rule_checker:check_win(true, false), "Book alone wins without path completion")
suite:assert_true(not game.rule_checker:check_win(false, true), "Completed path without a book does not win")

print("\nTesting RuleChecker loss condition...")
local is_loss = game.rule_checker:check_loss(game.rule_checker.negative_shift_limit + 1, 0)
suite:assert_true(is_loss, "Loss condition detected when negative shifts exceed limit")
local score_loss = game.rule_checker:check_loss(0, -1)
suite:assert_true(score_loss, "Loss condition detected when score drops below zero")
suite:assert_true(not game.rule_checker:check_loss(0, 0), "No loss with zero shifts and score")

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

print("\nTesting shift controls...")
local shift_game = Game.new()
shift_game.score = 0
suite:assert_true(shift_game:shift_up(), "Shift up allowed with zero points")
suite:assert_equal(shift_game.score, 0, "Shift up has no point penalty")
suite:assert_equal(shift_game.score_events[#shift_game.score_events].raw_points, 0,
  "Shift up remains recorded as a zero-point event")
suite:assert_equal(shift_game.positive_shifts, 1, "Positive shift recorded")
suite:assert_equal(shift_game.phase, "transitioning", "Manual shift uses the reveal transition")
shift_game:update(1.2)
suite:assert_equal(shift_game.rows, 12, "Board grew after shifting up")
suite:assert_true(shift_game:shift_down(), "Shift down allowed")
shift_game:update(1.2)
suite:assert_equal(shift_game.negative_shifts, 1, "Negative shift recorded")
suite:assert_equal(shift_game.rows, 10, "Board shrank after shifting down")
suite:assert_equal(shift_game.score, 0, "Shift down still has no direct point penalty")
shift_game.score = 250
suite:assert_true(shift_game:shift_up(), "Shift up allowed with positive points")
shift_game:update(1.2)
suite:assert_equal(shift_game.score, 250, "Shift up preserves accumulated points")
suite:assert_equal(shift_game.negative_shifts, 1, "Shift up does not erase negative progression")
while shift_game.shift_index < #require("level").SHIFTS do
  suite:assert_true(shift_game:shift_up(), "Shift up advances through the existing level sequence")
  shift_game:update(1.2)
end
suite:assert_equal(shift_game.rows, 20, "Existing level sequence still ends at the 20-cell board")
local shifts_before = shift_game.positive_shifts
local events_before = #shift_game.score_events
suite:assert_true(not shift_game:shift_up(), "Shift up remains capped at the largest level")
suite:assert_equal(shift_game.positive_shifts, shifts_before, "Capped shift does not increment progression")
suite:assert_equal(#shift_game.score_events, events_before, "Capped shift does not record an event")
suite:assert_equal(shift_game.score, 250, "Repeated free shifts preserve points")
shift_game:start_level(3)
shift_game.book_collected = true
shift_game:advance_level()
shift_game:update(1.2)
suite:assert_equal(shift_game.shift_index, 4, "Automatic shift up still advances after a win")
suite:assert_equal(shift_game.score, 250, "Automatic shift up is also free")
shift_game.phase = "paused"
suite:assert_true(not shift_game:shift_up(), "Paused shift up remains disabled")
shift_game.phase = "playing"
shift_game.negative_shifts = 0
for _ = 1, shift_game.rule_checker.negative_shift_limit do
  suite:assert_true(shift_game:shift_down(), "Shift down remains allowed through the negative-shift limit")
  shift_game:update(1.2)
end
suite:assert_true(not shift_game:shift_down(), "Exceeding the negative-shift limit still causes loss")
suite:assert_equal(shift_game.phase, "loss", "Negative progression retains its loss outcome")
shift_game:recover_from_loss()
suite:assert_equal(shift_game.shift_index, 1, "Loss recovery still returns to Tutorial Hell")
suite:assert_equal(shift_game.score, 0, "Tutorial recovery still resets points")
suite:assert_equal(shift_game.negative_shifts, 0, "Tutorial recovery still resets negative progression")
suite:assert_true(shift_game.scoreboard:is_empty(), "Tutorial recovery starts a fresh scoreboard")

print("\nTesting run scoring integration...")
local score_path = shift_game.config.scores
suite:assert_true(score_path ~= nil, "init.json configures a score history file")
local saved_history = require("json").decode(score_files[score_path])
local loss_run = saved_history.runs[#saved_history.runs]
suite:assert_equal(loss_run.outcome, "loss", "Negative-shift loss saves the run")
suite:assert_true(loss_run.manual_shifts > 0, "Saved run records manual shifts")
suite:assert_equal(loss_run.levels, 0, "Manually shifted levels are not graded")
suite:assert_true(shift_game:get_status_text():find("Game over") == nil, "Recovered game resumes play")
local scored_game = Game.new()
local par = scored_game:level_par()
suite:assert_equal(par, scored_game.path_score_total + 50 + 500, "Classic par is path, book, and win points")
local shift_before = scored_game.shift_index
scored_game.active_powers = {shield = 1e9} -- shield hazards so random spawns cannot end the walk
local path_cells = scored_game.scoring_path
for index = 2, #path_cells do scored_game:enter_cell(path_cells[index]) end
suite:assert_equal(#scored_game.scoreboard.levels, 1, "Collecting every book grades the level")
local level_entry = scored_game.scoreboard.levels[1]
suite:assert_equal(level_entry.difficulty, shift_before, "Graded level records its difficulty")
suite:assert_true(level_entry.percent > 0 and level_entry.percent <= 100, "Graded level is a percentage of par")
suite:assert_equal(scored_game.scoreboard.total, require("scoring").round(scored_game.score),
  "Scoreboard total tracks game points")
scored_game:update(1.2)
suite:assert_equal(scored_game.shift_index, shift_before + 1, "Scoring leaves the automatic shift unchanged")
suite:assert_true(scored_game:shift_down(), "Manual shift down still works with scoring")
scored_game:update(1.2)
suite:assert_equal(scored_game.shift_index, shift_before, "Manual shift keeps player-controlled difficulty")
suite:assert_equal(#scored_game.scoreboard.levels, 1, "Manual shift does not grade a partial level")
local runs_before = #require("json").decode(score_files[score_path]).runs
scored_game:quit()
local quit_history = require("json").decode(score_files[score_path])
suite:assert_equal(#quit_history.runs, runs_before + 1, "Quitting saves an in-progress run")
suite:assert_equal(quit_history.runs[#quit_history.runs].grade,
  require("scoring").letter(level_entry.percent), "Saved run grade matches its graded levels")
scored_game:quit()
suite:assert_equal(#require("json").decode(score_files[score_path]).runs, runs_before + 1,
  "A finished run is saved only once")

print("\nTesting level grade formula...")
shift_game.positive_shifts = 3
shift_game.negative_shifts = 2
shift_game.books_collected = 1
shift_game.score = 100
suite:assert_equal(shift_game:compute_level_grade(), "4.0", "Grade is p(p+1)/(2n) + books^points")
shift_game.negative_shifts = 0
suite:assert_equal(shift_game:compute_level_grade(), "7.0", "Zero negative shifts keeps the shift term undivided")

suite:assert_true(Game.swap_teleport == nil and Game.move_to_cell == nil,
  "Teleportation entry points are removed")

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
suite:assert_true(physics.bodies.test_entity.column - col < 0.01, "Position integrates in cells rather than pixels")
suite:assert_equal(new_col, col, "Small acceleration does not jump a whole cell")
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
suite:assert_true(driven_speed > 0 and driven_speed <= 3, "Acceleration respects the maximum speed")
suite:assert_true(coast_speed < driven_speed, "Releasing steering damps velocity")
suite:assert_true(math.abs(position_60 - position_120) < 0.1, "Motion is comparable at 60 and 120 Hz")

print("\nTesting player physics integration...")
local Entities = require("entities")
physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)
for id, cell in pairs(physics_game.cells) do
  cell.links = {}
  if cell.column > 1 then cell.links.left = id - 1 end
  if cell.column < physics_game.columns then cell.links.right = id + 1 end
  if cell.row > 1 then cell.links.up = id - physics_game.columns end
  if cell.row < physics_game.rows then cell.links.down = id + physics_game.columns end
end
local original_keyboard = love.keyboard.isDown
local original_joysticks = love.joystick.getJoysticks
local held_keys, joysticks = {}, {}
love.keyboard.isDown = function(...)
  for index = 1, select("#", ...) do
    if held_keys[select(index, ...)] then return true end
  end
  return false
end
love.joystick.getJoysticks = function() return joysticks end

local function reset_player()
  physics_game.phase = "playing"
  physics_game.level_transition = nil
  physics_game.resume_phase = nil
  physics_game.player_cell = 0
  physics_game.score = 100
  physics_game.book_collected = false
  physics_game.movement_path = nil
  physics_game.cells[0].links.right = 1
  physics_game.cells[1].links.left = 0
  physics_game:set_scoring_path(0, physics_game.goal_cell)
  physics_game.physics:spawn("player", 1, 1, 32)
  held_keys, joysticks = {}, {}
end
local function run_frames(count, dt)
  for _ = 1, count do physics_game:update(dt or 1 / 60) end
end

reset_player()
held_keys.right = true
run_frames(30)
local body = physics_game.physics.bodies.player
local moving_position, moving_speed = body.column, body.vx
suite:assert_true(moving_position > 1.5 and moving_position < 2, "Held keyboard input accelerates smoothly across a cell boundary")
suite:assert_equal(physics_game.player_cell, 1, "Crossed cell synchronizes gameplay")
suite:assert_true(physics_game.visited_path_cells[1], "Physical traversal awards scoring-path points")
held_keys.right = nil
run_frames(6)
suite:assert_true(body.column > moving_position, "Player coasts after key release")
suite:assert_true(body.vx > 0 and body.vx < moving_speed, "Coasting decelerates")
physics_game:open_menu()
local paused_position, paused_speed = body.column, body.vx
run_frames(60)
suite:assert_equal(body.column, paused_position, "Paused physics does not move")
suite:assert_equal(body.vx, paused_speed, "Paused physics preserves velocity")
local original_draw = love.graphics.draw
local drawn_player
love.graphics.draw = function(image, quad, x, y, rotation, scale_x, scale_y, ...)
  if image == physics_game.player_image then
    drawn_player = {x = x, y = y, scale_x = scale_x, scale_y = scale_y}
  end
  return original_draw(image, quad, x, y, rotation, scale_x, scale_y, ...)
end
physics_game:draw()
love.graphics.draw = original_draw
local layout = physics_game:get_layout()
local player_size = layout.tile_width * 0.65
local _, _, frame_width, frame_height = physics_game.player_quad:getViewport()
suite:assert_true(math.abs(drawn_player.x - (layout.x + (body.column - 1) * layout.tile_width
  + (layout.tile_width - player_size) / 2)) < 1e-6, "Drawn player position matches fractional physics position")
suite:assert_true(math.abs(drawn_player.scale_x * frame_width - player_size) < 1e-6,
  "Sprite scaling uses the animation frame rather than the entire sheet")
suite:assert_true(math.abs(drawn_player.scale_y * frame_height - player_size) < 1e-6,
  "Sprite height matches the intended player size")
physics_game.phase = "playing"
physics_game:update(1 / 60)
suite:assert_true(body.column > paused_position, "Physics resumes after pause")

reset_player()
physics_game.cells[0].links.right = nil
physics_game.cells[1].links.left = nil
held_keys.right = true
physics_game:update(2)
body = physics_game.physics.bodies.player
suite:assert_true(physics_game.player_cell > 0, "Movement crosses an unlinked maze wall, even on a long frame")
suite:assert_true(body.column > 1.5, "Maze walls do not clamp the physical position")
suite:assert_true(body.vx > 0, "Maze walls do not cancel velocity")
suite:assert_true(physics_game.visited_path_cells[1], "Crossing a maze wall still awards path points")
reset_player()
physics_game.cells[0].links.down = nil
physics_game.cells[10].links.up = nil
held_keys = {down = true}
run_frames(30)
suite:assert_equal(physics_game.player_cell, 10, "Vertical movement also crosses unlinked maze walls")
physics_game.cells[0].links.down = 10
physics_game.cells[10].links.up = 0

reset_player()
held_keys.left = true
run_frames(60)
suite:assert_equal(physics_game.player_cell, 0, "Outer board boundary blocks movement")
suite:assert_true(physics_game.physics.bodies.player.column > 0.5, "Player stays inside the board")
for _, edge in ipairs({
  {direction = "right", cell = physics_game.columns - 1, axis = "column", limit = physics_game.columns + 0.5},
  {direction = "up", cell = 0, axis = "row", limit = 0.5},
  {direction = "down", cell = (physics_game.rows - 1) * physics_game.columns,
    axis = "row", limit = physics_game.rows + 0.5},
}) do
  reset_player()
  local cell = physics_game.cells[edge.cell]
  physics_game.player_cell = edge.cell
  body = physics_game.physics:spawn("player", cell.row, cell.column)
  held_keys[edge.direction] = true
  run_frames(120)
  suite:assert_equal(physics_game.player_cell, edge.cell, edge.direction .. " board boundary blocks movement")
  suite:assert_true(math.abs(body[edge.axis] - edge.limit) < 0.001,
    edge.direction .. " boundary clamps the physical position")
end

reset_player()
physics_game.cells[0].links.right = nil
physics_game:move_toward_cell(3, 1)
suite:assert_equal(physics_game.player_cell, 0, "Mouse destination does not teleport immediately")
run_frames(240)
suite:assert_equal(physics_game.player_cell, 2, "Mouse guidance reaches its destination through physics")
suite:assert_true(physics_game.visited_path_cells[1], "Mouse guidance visits intermediate scoring cells")
suite:assert_true(physics_game.movement_path == nil, "Mouse guidance stops at its destination")
suite:assert_equal(physics_game.physics.bodies.player.vx, 0, "Guided movement stops at the target center")

reset_player()
physics_game.cells[0].links.right = nil
physics_game:move_toward_cell(3, 2)
suite:assert_equal(#physics_game.movement_path, 1, "Mouse guidance targets a cell directly, without maze routing")
run_frames(300)
suite:assert_equal(physics_game.player_cell, 12, "Diagonal mouse guidance crosses walls to reach its destination")
suite:assert_true(physics_game.movement_path == nil, "Diagonal guidance stops at its destination")

reset_player()
physics_game.cells[0].links.right = nil
physics_game:move("right")
run_frames(120)
suite:assert_equal(physics_game.player_cell, 1, "Discrete swipe movement crosses an unlinked wall")

local pad_buttons, pad_axes = {}, {leftx = 0, lefty = 0}
local pad = {
  isGamepad = function() return true end,
  isGamepadDown = function(_, button) return pad_buttons[button] or false end,
  getGamepadAxis = function(_, axis) return pad_axes[axis] end,
}
reset_player()
physics_game.cells[0].links.right = nil
joysticks = {pad}
pad_buttons.dpright = true
run_frames(30)
suite:assert_equal(physics_game.player_cell, 1, "Held D-pad input crosses an unlinked wall")
pad_buttons.dpright = nil
local pad_speed = physics_game.physics.bodies.player.vx
run_frames(6)
suite:assert_true(physics_game.physics.bodies.player.vx < pad_speed, "D-pad release coasts instead of continuing acceleration")
reset_player()
physics_game.cells[0].links.right = nil
joysticks = {pad}
pad_axes.leftx = 1
run_frames(30)
suite:assert_equal(physics_game.player_cell, 1, "Held analog stick crosses an unlinked wall")
pad_axes.leftx = 0
pad_speed = physics_game.physics.bodies.player.vx
run_frames(6)
suite:assert_true(physics_game.physics.bodies.player.vx < pad_speed, "Neutral analog stick releases steering")
physics_game.cells[0].links.right = 1
physics_game.cells[1].links.left = 0

reset_player()
held_keys.right = true
run_frames(45, 1 / 30)
local at_30_hz = physics_game.physics.bodies.player.column
reset_player()
held_keys.right = true
run_frames(180, 1 / 120)
suite:assert_true(math.abs(at_30_hz - physics_game.physics.bodies.player.column) < 1e-6,
  "Player movement is identical at 30 and 120 Hz")
suite:assert_true(physics_game.visited_path_cells[1] and physics_game.visited_path_cells[2],
  "Longer movement visits every crossed scoring cell")

reset_player()
physics_game.cells[0].links.right = nil
physics_game.entities:spawn("fire", 1)
local snake = physics_game.entities:spawn("snake", 2)
suite:assert_equal(snake.trail, nil, "Snakes do not create trail hazards")
physics_game.entities:spawn("cheese", 3)
local contact_events_before = #physics_game.score_events
held_keys.right = true
physics_game:update_player_physics(3)
local contacts = {}
for index = contact_events_before + 1, #physics_game.score_events do
  local event = physics_game.score_events[index]
  contacts[event.event] = event.raw_points
end
suite:assert_equal(contacts.fire, -5, "Cross-wall movement still applies fire penalties")
suite:assert_equal(contacts.snake_constricts, -25, "Cross-wall movement still applies snake contact penalties")
suite:assert_equal(contacts.snake_bite, nil, "Cross-wall movement does not apply snake trail penalties")
suite:assert_equal(contacts.cheese_collected, 25, "Cross-wall movement still collects items")
physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)
physics_game.cells[0].links.right = 1

reset_player()
physics_game:move_toward_cell(physics_game.columns, physics_game.rows)
for _ = 1, 2400 do
  physics_game:update(1 / 60)
  if physics_game.phase ~= "playing" then break end
end
suite:assert_equal(physics_game.player_cell, physics_game.goal_cell, "Free movement can reach the goal directly")
suite:assert_true(physics_game.book_collected, "Goal shortcut collects the book without path completion")
suite:assert_equal(physics_game.phase, "transitioning", "Book collection starts automatic progression")
physics_game:update(1.2)
suite:assert_equal(physics_game.phase, "playing", "Book collection resumes automatically without confirmation")
suite:assert_equal(physics_game.player_cell, 0, "New board starts the player at the entrance")
physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)
for id, cell in pairs(physics_game.cells) do
  cell.links = {}
  if cell.column > 1 then cell.links.left = id - 1 end
  if cell.column < physics_game.columns then cell.links.right = id + 1 end
  if cell.row > 1 then cell.links.up = id - physics_game.columns end
  if cell.row < physics_game.rows then cell.links.down = id + physics_game.columns end
end

print("\nTesting seamless tile rendering...")
reset_player()
physics_game.visited_path_cells[0] = true
physics_game.entities:spawn("fire", 1).trail[0] = true
physics_game.phase = "paused"
local original_rectangle = love.graphics.rectangle
for _, show_walls in ipairs({false, true}) do
  physics_game.config.show_tile_walls = show_walls
  layout = physics_game:get_layout()
  local rectangles, correctly_sized = 0, 0
  love.graphics.rectangle = function(mode, x, y, width, height, ...)
    if mode == "fill" and width <= layout.tile_width and height <= layout.tile_height then
      rectangles = rectangles + 1
      local gap = show_walls and 1 or 0
      if width == layout.tile_width - gap and height == layout.tile_height - gap then
        correctly_sized = correctly_sized + 1
      end
    end
    return original_rectangle(mode, x, y, width, height, ...)
  end
  physics_game:draw()
  suite:assert_equal(physics_game.tile_batch:getCount(), physics_game.rows * physics_game.columns + 1,
    "Tile batch covers all board cells and the visited overlay")
  suite:assert_equal(rectangles, 1, "Only the hazard trail uses an immediate tile rectangle")
  suite:assert_equal(correctly_sized, rectangles,
    show_walls and "Wall option restores one-pixel seams on all tile layers"
      or "Disabled walls leave no gaps in board, visited tiles, or hazard trails")
end
love.graphics.rectangle = original_rectangle
physics_game.config.show_tile_walls = false
physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)

reset_player()
print("\nTesting visual jump and book powers...")
physics_game:gamepadpressed("a")
body = physics_game.physics.bodies.player
suite:assert_equal(physics_game.jump_elapsed, 0, "Gamepad A starts a jump")
suite:assert_true(not physics_game:jump(), "Jump cannot restart while airborne")
physics_game:update(0.25)
suite:assert_true(math.abs(physics_game:jump_height(50) - 20) < 1e-6, "Jump has a visible peak height")
suite:assert_equal(body.column, 1, "Visual hop does not change horizontal position")
suite:assert_equal(body.row, 1, "Visual hop does not change grid row")
suite:assert_equal(body.vx, 0, "Visual hop does not alter velocity")
physics_game:open_menu()
physics_game:update(1)
suite:assert_equal(physics_game.jump_elapsed, 0.25, "Jump animation freezes during pause")
drawn_player = nil
love.graphics.draw = function(image, quad, x, y, rotation, scale_x, scale_y, ...)
  if image == physics_game.player_image then drawn_player = {y = y} end
  return original_draw(image, quad, x, y, rotation, scale_x, scale_y, ...)
end
physics_game:draw()
love.graphics.draw = original_draw
layout = physics_game:get_layout()
player_size = layout.tile_width * 0.65
suite:assert_true(math.abs(drawn_player.y - (layout.y + (layout.tile_height - player_size) / 2
  - layout.tile_height * 0.4)) < 1e-6, "Actual player rendering rises with the visual hop")
physics_game.phase = "playing"
physics_game:update(0.25)
suite:assert_true(physics_game.jump_elapsed == nil, "Jump lands after half a second")
physics_game:keypressed("space")
suite:assert_equal(physics_game.jump_elapsed, 0, "Space starts a jump")
physics_game.jump_elapsed = nil
physics_game:mousepressed(0, 0, 2)
suite:assert_equal(physics_game.jump_elapsed, 0, "Right click jumps instead of teleporting")
local before_hazard = physics_game.score
physics_game:apply_score_event("fire")
suite:assert_equal(physics_game.score, before_hazard - 5, "Visual jump does not protect from hazards")

physics_game.book_inventory = {}
suite:assert_true(not physics_game:activate_ability(), "No books means no special ability")
physics_game.book_inventory = {"shield"}
physics_game:gamepadpressed("b")
suite:assert_true(physics_game.active_powers.shield ~= nil, "Gamepad B activates the shield book")
suite:assert_equal(physics_game.ability_cooldown, 60, "Ability activation starts a 60-second cooldown")
suite:assert_equal(#physics_game.book_inventory, 1, "Ability does not spend books")
before_hazard = physics_game.score
local before_ledger = #physics_game.score_events
for _, hazard in ipairs({"fire", "snake_bite", "snake_constricts"}) do
  suite:assert_true(not physics_game:apply_score_event(hazard), "Shield blocks " .. hazard)
end
suite:assert_equal(physics_game.score, before_hazard, "Shield preserves score")
suite:assert_equal(#physics_game.score_events, before_ledger, "Shield does not record blocked penalties")
physics_game.entities:spawn("fire", 1)
physics_game.entities:spawn("snake", 1)
physics_game:enter_cell(1)
suite:assert_true(physics_game.score >= before_hazard, "Shield also protects cell-entry collisions")
physics_game:apply_score_event("cheese_collected")
suite:assert_true(physics_game.score > before_hazard, "Shield does not block collection rewards")
suite:assert_true(#physics_game.effects.texts > 0, "Score gains spawn floating numbers")
suite:assert_true(physics_game.combo >= 1, "Score gains build a combo")
suite:assert_true(not physics_game:activate_ability(), "Cooldown blocks a second activation")
physics_game:open_menu()
physics_game:update(60)
suite:assert_equal(physics_game.ability_cooldown, 60, "Ability cooldown freezes during pause")
physics_game:start_level(4)
suite:assert_true(physics_game.active_powers.shield ~= nil, "Shield survives ordinary level changes")
suite:assert_equal(physics_game.ability_cooldown, 60, "Level changes do not bypass cooldown")
physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)
local original_entity_update = physics_game.entities.update
physics_game.entities.update = function() return {"fire", "snake_bite", "snake_constricts"} end
before_hazard = physics_game.score
physics_game:update(0)
suite:assert_equal(physics_game.score, before_hazard, "Shield protects hazards moving onto the player")
physics_game.entities.update = original_entity_update
physics_game:update(14)
suite:assert_true(physics_game.active_powers.shield == nil, "Powers expire after their duration")
suite:assert_true(physics_game.ability_cooldown > 0, "Cooldown outlasts the power")
physics_game:update(46)
physics_game.book_inventory = {"surge"}
physics_game:keypressed("b")
suite:assert_true(physics_game.active_powers.surge ~= nil, "Keyboard B activates the surge book")
before_hazard = physics_game.score
physics_game:apply_score_event("cheese_collected")
suite:assert_equal(physics_game.score, before_hazard + 50, "Surge doubles positive points")
suite:assert_equal(physics_game.player_cell, 0, "Ability never teleports")
physics_game:recover_from_loss()
suite:assert_equal(next(physics_game.active_powers), nil, "Tutorial recovery removes powers")
suite:assert_equal(#physics_game.book_inventory, 0, "Tutorial recovery clears collected books")
suite:assert_equal(physics_game.ability_cooldown, 0, "Tutorial recovery clears cooldown")
physics_game:start_level(3)
physics_game.book_inventory = {"speed", "speed", "speed"}
physics_game:mousepressed(0, 0, 3)
suite:assert_true(physics_game.active_powers.speed ~= nil, "Middle click activates a random book ability")
physics_game:start_level(2)
suite:assert_true(physics_game.active_powers.speed ~= nil, "Powers survive shifting to a non-tutorial level")
physics_game:shift_down()
physics_game:update(1.2)
suite:assert_equal(next(physics_game.active_powers), nil, "Manual return to Tutorial Hell also removes powers")

local picked = {}
for _ = 1, 200 do
  physics_game.ability_cooldown = 0
  physics_game.active_powers = {}
  physics_game.book_inventory = {"shield", "speed", "surge"}
  physics_game:activate_ability()
  picked[next(physics_game.active_powers)] = true
end
suite:assert_true(picked.shield and picked.speed and picked.surge, "Activation randomly picks among collected books")
suite:assert_true(#physics_game.book_defs > 0 and physics_game.boards[1].book_def.ability ~= nil,
  "Books load from init.json with abilities")

physics_game.entities = Entities.new(physics_game.cells, physics_game.rows, physics_game.columns)
for id, cell in pairs(physics_game.cells) do
  cell.links = {}
  if cell.column > 1 then cell.links.left = id - 1 end
  if cell.column < physics_game.columns then cell.links.right = id + 1 end
  if cell.row > 1 then cell.links.up = id - physics_game.columns end
  if cell.row < physics_game.rows then cell.links.down = id + physics_game.columns end
end
reset_player()
physics_game.books_collected = 0
physics_game.active_powers = {}
held_keys.right = true
run_frames(30)
local normal_distance = physics_game.physics.bodies.player.column - 1
reset_player()
physics_game.book_inventory = {"speed"}
physics_game.ability_cooldown = 0
suite:assert_true(physics_game:activate_ability(), "Speed book can be activated")
held_keys.right = true
run_frames(30)
suite:assert_true(math.abs((physics_game.physics.bodies.player.column - 1) / normal_distance - 1.5) < 1e-6,
  "Speed ability increases actual displacement by 50 percent")
reset_player()
physics_game.cells[0].links.right = nil
held_keys.right = true
physics_game:update(2)
suite:assert_true(physics_game.player_cell > 0, "Speed boost also crosses maze walls")
held_keys.left = true
held_keys.right = nil
physics_game:update(6)
suite:assert_equal(physics_game.player_cell, 0, "Speed boost still respects the outer board boundary")
physics_game.cells[0].links.right = 1

reset_player()
physics_game.active_powers = {}
physics_game.ability_cooldown = 0
physics_game.book_inventory = {"shield"}
local original_time = love.timer.getTime
local now = 100
love.timer.getTime = function() return now end
physics_game:touchpressed("long", 10, 10)
now = 103
physics_game:touchreleased("long")
suite:assert_true(physics_game.active_powers.shield ~= nil, "Three-second touch long press activates powers")
suite:assert_equal(physics_game.phase, "playing", "Touch long press no longer pauses")
physics_game:touchpressed("tap1", 10, 10)
physics_game:touchreleased("tap1")
now = 103.2
physics_game:touchpressed("tap2", 10, 10)
physics_game:touchreleased("tap2")
suite:assert_equal(physics_game.jump_elapsed, 0, "Touch double-tap jumps")
local bottom = love.graphics.getHeight() * 0.9
for index = 1, 3 do physics_game:touchpressed(index, 10, bottom) end
for index = 1, 3 do physics_game:touchmoved(index, 10, bottom - 60) end
suite:assert_equal(physics_game.phase, "paused", "Three-finger upward swipe still pauses")
physics_game:gamepadpressed("a")
suite:assert_equal(physics_game.phase, "playing", "Gamepad A retains menu selection behavior")
physics_game:open_menu()
physics_game.jump_elapsed = nil
suite:assert_true(not physics_game:jump() and not physics_game:activate_ability(),
  "Jump and special ability are disabled while paused")
love.timer.getTime = original_time

print("\nTesting automatic book transitions and phase isolation...")
held_keys, joysticks = {}, {}
local transition_game = Game.new()
transition_game.entities = Entities.new(transition_game.cells, transition_game.rows, transition_game.columns)
transition_game.score = 100
transition_game.active_powers = {shield = 5}
transition_game.ability_cooldown = 30
local old_cells = transition_game.cells
local old_goal = transition_game.goal_cell
local goal_bonus = transition_game.path_step_by_cell[old_goal]
transition_game.physics:spawn("player", transition_game.rows, transition_game.columns)
transition_game:enter_cell(old_goal)
suite:assert_equal(transition_game.books_collected, 1, "First book is counted once")
suite:assert_equal(transition_game.score, 100 + goal_bonus + 50 + 500,
  "Book awards book and win points without completing the path")
suite:assert_true(transition_game.path_score < transition_game.path_score_total,
  "Winning does not require highlighting the scoring path")
suite:assert_equal(transition_game.phase, "transitioning", "Win enters a transition instead of a completion screen")
suite:assert_equal(transition_game.shift_index, 3, "Outgoing board remains until the transition peak")
suite:assert_equal(transition_game.positive_shifts, 1, "Automatic upgrade records one positive shift")
suite:assert_true(transition_game:get_status_text():find("Book collected", 1, true) ~= nil,
  "Status box describes book collection")
suite:assert_true(transition_game:get_status_text():find("Tricky", 1, true) ~= nil,
  "Status box names the destination level")
local transition_score = transition_game.score
local transition_events = #transition_game.score_events
transition_game:enter_cell(old_goal)
transition_game:keypressed("return")
transition_game:gamepadpressed("a")
transition_game:wheelmoved(0, 1)
suite:assert_equal(transition_game.phase, "transitioning", "Confirm and shift inputs cannot bypass the transition")
suite:assert_true(not transition_game:advance_level(), "Repeated advancement is ignored during a transition")
suite:assert_equal(transition_game.books_collected, 1, "Repeated goal contact cannot award another book")
suite:assert_equal(#transition_game.score_events, transition_events, "Repeated inputs cannot duplicate rewards")
local old_body = transition_game.physics.bodies.player
transition_game:update(0.3)
suite:assert_equal(old_body.column, transition_game.cells[old_goal].column, "Outgoing player stays still")
suite:assert_equal(transition_game.ability_cooldown, 30, "Powers do not tick during the reveal")
transition_game:keypressed("escape")
suite:assert_equal(transition_game.phase, "paused", "Keyboard can pause a transition")
suite:assert_equal(transition_game.resume_phase, "transitioning", "Pause remembers the transition phase")
local elapsed_before_pause = transition_game.level_transition.elapsed
local gradient_before_pause = transition_game.transition_elapsed
transition_game:update(5)
suite:assert_equal(transition_game.level_transition.elapsed, elapsed_before_pause, "Paused transition timer is frozen")
suite:assert_equal(transition_game.transition_elapsed, gradient_before_pause, "Paused visual gradients are frozen")
suite:assert_true(transition_game.cells == old_cells, "Pause cannot swap the level")
suite:assert_true(transition_game:get_status_text():find("on hold", 1, true) ~= nil,
  "Status box explains a paused transition")
transition_game:gamepadpressed("a")
suite:assert_equal(transition_game.phase, "transitioning", "Menu Continue resumes the transition, not gameplay")
transition_game:update(0.31)
suite:assert_equal(transition_game.shift_index, 4, "Board swaps at the transition midpoint")
suite:assert_true(transition_game.cells ~= old_cells, "Midpoint generates a fresh level")
suite:assert_equal(transition_game.phase, "transitioning", "New board remains protected during the reveal")
suite:assert_equal(transition_game.player_cell, 0, "New player starts at the entrance")
suite:assert_true(not transition_game.book_collected, "Per-level book flag resets at the board swap")
suite:assert_true(transition_game.active_powers.shield ~= nil, "Book powers survive the automatic upgrade")
suite:assert_equal(transition_game.ability_cooldown, 30, "Automatic upgrade preserves cooldown")
transition_game:gamepadpressed("start")
transition_game:update(5)
suite:assert_equal(transition_game.phase, "paused", "Gamepad Start pauses the reveal")
transition_game:gamepadpressed("start")
suite:assert_equal(transition_game.phase, "transitioning", "Gamepad Start resumes the reveal")
transition_game:update(0.59)
suite:assert_equal(transition_game.phase, "playing", "Reveal finishes without a confirmation input")
suite:assert_true(transition_game.level_transition == nil, "Finished transition clears its state")
suite:assert_equal(transition_game.score, transition_score, "Transition itself preserves accumulated score")
suite:assert_equal(transition_game.books_collected, 1, "Book inventory survives a new level")
transition_game.entities = Entities.new(transition_game.cells, transition_game.rows, transition_game.columns)
transition_game:enter_cell(1)
suite:assert_equal(transition_game.phase, "playing", "Owned books do not auto-win an uncollected level")
suite:assert_equal(transition_game.books_collected, 1, "Ordinary cell entry does not collect another book")
suite:assert_true(transition_game:get_status_text():find("Playing", 1, true) ~= nil, "Playing status is shown")
transition_game:enter_cell(transition_game.goal_cell)
suite:assert_equal(transition_game.books_collected, 2, "Second level awards its own book")
transition_game:update(5)
suite:assert_equal(transition_game.shift_index, 5, "Long frame performs exactly one upgrade")
suite:assert_equal(transition_game.player_cell, 0, "Long transition frame does not move the new player")
suite:assert_equal(transition_game.phase, "playing", "Long frame completes both transition halves")

transition_game:start_level(#require("level").SHIFTS)
transition_game.entities = Entities.new(transition_game.cells, transition_game.rows, transition_game.columns)
old_cells = transition_game.cells
local positive_before_cap = transition_game.positive_shifts
transition_game:enter_cell(transition_game.goal_cell)
transition_game:update(1.2)
suite:assert_equal(transition_game.shift_index, #require("level").SHIFTS, "Automatic progression respects the size cap")
suite:assert_true(transition_game.cells ~= old_cells, "At the cap, a book still generates a fresh board")
suite:assert_equal(transition_game.positive_shifts, positive_before_cap, "Capped replay does not invent a positive shift")
transition_game.entities = Entities.new(transition_game.cells, transition_game.rows, transition_game.columns)
held_keys.right = true
transition_game:update(0.1)
suite:assert_true(transition_game.physics.bodies.player.column > 1, "Held steering resumes on the new board")
held_keys = {}
transition_game.score = -1
transition_game:check_loss()
transition_game:gamepadpressed("start")
transition_game:keypressed("down")
suite:assert_equal(transition_game.phase, "loss", "Menu controls cannot turn a loss into gameplay")
suite:assert_true(transition_game:get_status_text():find("Game over", 1, true) ~= nil, "Loss status is shown")
transition_game:keypressed("return")
suite:assert_equal(transition_game.phase, "playing", "Loss confirmation still recovers to gameplay")
suite:assert_equal(transition_game.shift_index, 1, "Loss recovery returns to Tutorial Hell")
transition_game:shift_down()
suite:assert_equal(transition_game.level_transition.direction, -1, "Tutorial shift-down still uses the downshift palette")
transition_game:update(1.2)
transition_game:open_menu()
transition_game:gamepadpressed("dpdown")
suite:assert_equal(transition_game.menu_selection, 2, "Gamepad D-pad navigates the paused menu")
transition_game:gamepadpressed("dpup")
suite:assert_equal(transition_game.menu_selection, 1, "Gamepad D-pad returns to Continue")
transition_game:keypressed("down")
transition_game:keypressed("down")
transition_game:keypressed("down")
suite:assert_equal(transition_game.menu_selection, 4, "Paused menu navigates to Exit")
local original_quit = love.event.quit
local quit_requested = false
love.event.quit = function()
  quit_requested = true
end
transition_game:keypressed("return")
love.event.quit = original_quit
suite:assert_true(quit_requested, "Selecting Exit requests application quit")

local original_printf = love.graphics.printf
local status_drawn = false
local status_layout = transition_game:get_layout()
love.graphics.printf = function(text, x, y, ...)
  if y == status_layout.status_y + 50 and text == transition_game:get_status_text() then
    status_drawn = true
  end
  return original_printf(text, x, y, ...)
end
transition_game:draw()
love.graphics.printf = original_printf
suite:assert_true(status_drawn, "Actual rendering writes phase status into the status box")

love.keyboard.isDown = original_keyboard
love.joystick.getJoysticks = original_joysticks

print("\nTesting shader system...")
local Shaders = require("shaders")
local shaders = Shaders.new()
suite:assert_true(shaders.programs ~= nil, "Shaders module initialized")
suite:assert_true(shaders:set_active("wave"), "Wave shader activated")
suite:assert_equal(shaders.active, "wave", "Active shader set to wave")
shaders:update_uniforms(0.016, 0.5)
suite:assert_true(shaders.uniforms.phase ~= nil, "Shader uniforms updated")
suite:assert_true(shaders.programs.shift ~= nil, "Vivid shift shader compiles on the actual runtime")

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
suite:assert_true(transition_game.background == persistent_background, "Book progression keeps the original background")
transition_game:recover_from_loss()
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

print("\nTesting snake current-tile contact...")
local snake_cells = {
  [0] = {row = 1, column = 1, links = {right = 1}},
  [1] = {row = 1, column = 2, links = {}},
}
local snake_entities = Entities.new(snake_cells, 1, 2, game.entity_sprites)
local moving_snake = snake_entities:spawn("snake", 0)
suite:assert_equal(snake_entities:player_entered(0)[1], "snake_constricts",
  "Entering the snake's current tile causes contact damage")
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

print("\nTesting animated fire and persistent trails...")
local fire_sprite = game.entity_sprites.fire
suite:assert_equal(#fire_sprite.quads[1], 9, "Fire atlas loads nine animation frames")
for index, quad in ipairs(fire_sprite.quads[1]) do
  local x, y, width, height = quad:getViewport()
  suite:assert_true(math.abs(x - (index - 1) % 3 * 512 / 3) < 0.001
      and math.abs(y - math.floor((index - 1) / 3) * 512 / 3) < 0.001
      and math.abs(width - 512 / 3) < 0.001 and math.abs(height - 512 / 3) < 0.001,
    "Fire frame " .. index .. " covers its row-major atlas region")
end
local fire_cells = {
  [0] = {row = 1, column = 1, links = {right = 1}},
  [1] = {row = 1, column = 2, links = {}},
}
local fire_entities = Entities.new(fire_cells, 1, 2, game.entity_sprites)
local moving_fire = fire_entities:spawn("fire", 0)
fire_entities:update(1)
suite:assert_equal(moving_fire.cell, 1, "Animated fire retains existing movement")
suite:assert_true(moving_fire.trail[0], "Moving fire leaves a persistent hazardous trail")
local fire_canvas = love.graphics.newCanvas(64, 32)
local fire_layout = {x = 0, y = 0, tile_width = 32, tile_height = 32, tile_gap = 0,
  visible_cells = {[0] = true, [1] = true}}
local original_fire_draw = love.graphics.draw
local fire_draws = {}
love.graphics.draw = function(drawable, x, y, rotation, sx, sy, ...)
  if drawable == fire_entities.fire_system then
    local _, _, _, alpha = love.graphics.getColor()
    fire_draws[#fire_draws + 1] = {x = x, y = y, scale = sx, alpha = alpha}
  end
  return original_fire_draw(drawable, x, y, rotation, sx, sy, ...)
end
local function render_fire()
  fire_draws = {}
  love.graphics.push("all")
  love.graphics.setCanvas(fire_canvas)
  love.graphics.clear(0, 0, 0, 0)
  fire_entities:draw(fire_layout)
  love.graphics.pop()
  return fire_canvas:newImageData():getString()
end
local fire_pixels = render_fire()
suite:assert_equal(#fire_draws, 2, "Fire draws its active cell and trail using the shared particle system")
suite:assert_true(fire_draws[1].x == 16 and fire_draws[2].x == 48
    and math.abs(fire_draws[1].scale / fire_draws[2].scale - 0.55) < 0.001
    and math.abs(fire_draws[1].alpha - 0.45) < 0.001 and fire_draws[2].alpha == 1,
  "Trail flames are centered, smaller, and dimmer than active fire")
fire_entities:update(0.1)
suite:assert_true(render_fire() ~= fire_pixels, "Fire animation changes actual rendered pixels")
fire_entities:update(10)
suite:assert_true(moving_fire.trail[0], "Old fire trails do not silently expire")
suite:assert_equal(fire_entities:player_entered(0)[1], "fire", "Fire trail retains its contact damage event")
suite:assert_equal(#fire_entities:player_entered(0), 0, "Fire trail contact retains its once-per-trail semantics")
suite:assert_equal(fire_entities:player_entered(1)[1], "fire", "Active fire retains its contact event")
fire_layout.visible_cells = {[1] = true}
render_fire()
suite:assert_equal(#fire_draws, 1, "Offscreen fire trails are culled")
love.graphics.draw = original_fire_draw
game:open_menu()
local paused_fire_count = game.entities.fire_system:getCount()
game:update(5)
suite:assert_equal(game.entities.fire_system:getCount(), paused_fire_count, "Pause freezes fire particles")
game:resume_game()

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
