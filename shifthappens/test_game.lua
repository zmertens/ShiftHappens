-- Run with LÖVE (`love shifthappens --test`) or plain Lua (`lua test_game.lua`
-- from this directory). Exits 0 on success and 1 on failure.
local Board = require("board")
local Effects = require("effects")
local Level = require("level")
local Tween = require("tween")
local Game = require("game")

local function check(label, condition)
  if not condition then error("FAILED: " .. label, 0) end
end

local function run()
  -- Mazes are perfect: connected, and every cell links back to its neighbors.
  local level = Level.generate(6, 8, 42)
  local links, reached = 0, 0
  for id = 0, 47 do
    local cell = level.cells[id]
    check("cell has a distance", cell.distance ~= nil)
    reached = reached + 1
    for name, other in pairs(cell.links) do
      links = links + 1
      check("links are symmetric", level.cells[other].links[({up = "down", down = "up", left = "right", right = "left"})[name]] == id)
    end
  end
  check("every cell reachable", reached == 48)
  check("spanning tree edge count", links / 2 == 47)

  local function new_board(events, radii)
    return Board.new({rows = 6, columns = 8, seed = 42, brush_radii = radii,
      on_event = function(name, tile) events[#events + 1] = {name, tile} end})
  end

  -- Shift walks configured radii and contributes guaranteed completion progress.
  local shift_events = {}
  local board = new_board(shift_events, {0.75, 1.5, 2.5, 3.5})
  check("starts at first configured radius", board:radius() == 0.75)
  check("first shift advances radius", board:shift() and board:radius() == 1.5)
  check("first shift advances progress", math.abs(board:progress() - 1 / 3) < 1e-9)
  check("shift paints tiles outside brush", board.painted > 0)
  for _, tile in pairs(board.tiles) do
    local distance = math.sqrt((tile.column - board.player.x) ^ 2 + (tile.row - board.player.y) ^ 2)
    if distance <= board:radius() then
      check("shift leaves tiles inside brush unpainted", not tile.done)
    end
  end
  check("second shift advances radius", board:shift() and board:radius() == 2.5)
  check("final shift completes", board:shift() and board.complete and board:progress() == 1)
  check("final shift uses largest radius", board:radius() == 3.5)
  check("completed boards ignore shift", not board:shift())
  check("final shift paints the entire board", board.painted == board.total)
  local shift_seen = {}
  for _, event in ipairs(shift_events) do shift_seen[event[1]] = true end
  check("shift completion uses level event", shift_seen.level)

  local bonus_events = {}
  board = new_board(bonus_events, {0.5, 20, 20, 20})
  board:shift()
  check("shift retains progress when brush covers board", board.painted == 0 and board.completion_bonus > 0)
  for id = 0, 30 do
    local tile = board.tiles[id]
    board:paint_at(tile.column, tile.row, 0.5, 1)
  end
  check("painting below combined maximum does not complete", not board.complete and board:progress() < 1)
  local tile = board.tiles[31]
  board:paint_at(tile.column, tile.row, 0.5, 1)
  check("painting to combined maximum completes", board.complete and board:progress() == 1)
  check("combined completion clears bonus and paints all tiles",
    board.completion_bonus == 0 and board.painted == board.total)
  local tile_events, level_events, expected_score = 0, 0, Board.POINTS.level
  for id = 0, board.total - 1 do
    local painted_tile = board.tiles[id]
    check("combined completion paints each tile", painted_tile.done)
    expected_score = expected_score + Board.POINTS.tile + (Board.POINTS[painted_tile.kind] or 0)
  end
  for _, event in ipairs(bonus_events) do
    if event[1] == "tile" then tile_events = tile_events + 1 end
    if event[1] == "level" then level_events = level_events + 1 end
  end
  check("combined completion awards each tile once", tile_events == board.total and board.score == expected_score)
  check("combined completion fires one final level event",
    level_events == 1 and bonus_events[#bonus_events][1] == "level")

  local effects = Effects.new()
  effects:flame_burst(100, 100, 80, 0.5)
  check("shift emits rising flame particles",
    #effects.particles > 0 and effects.particles[1].vy < 0 and effects.particles[1].gravity < 0)

  -- Painting completes tiles, awards points, and tweens the tile upward.
  local events = {}
  board = new_board(events)
  board:update(0.6)
  check("start tile painted", board.tiles[0].done)
  check("tile points", board.score >= Board.POINTS.tile)
  check("tile event fired", events[1] and events[1][1] == "tile")
  for _ = 1, 20 do board:update(0.05) end
  check("tile lift settles at 1", math.abs(board.tiles[0].lift - 1) < 1e-6)

  -- Movement is free (walls do not block) and stays on the board.
  board:steer(1, 1)
  for _ = 1, 20 do board:update(0.05) end
  check("player moves freely", board.player.x > 2 and board.player.y > 2)
  board:steer(-1, -1)
  for _ = 1, 200 do board:update(0.05) end
  check("player clamped to board", board.player.x == 1 and board.player.y == 1)

  -- Tiles linked through the maze paint faster than unlinked neighbors.
  board = new_board({})
  local _, linked_id = next(board.cells[0].links)
  local unlinked_id
  for _, name in ipairs({"up", "down", "left", "right"}) do
    local id = ({right = 1, down = 8})[name]
    if id and not board.cells[0].links[name] then unlinked_id = id end
  end
  if unlinked_id then
    board:paint_at(1, 1, 1.5, 0.1, 0)
    check("path tiles paint faster", board.tiles[linked_id].paint > board.tiles[unlinked_id].paint)
  end

  -- A bigger brush paints neighbors; the farthest tile hides the cheese that wakes the mouse.
  events = {}
  board = new_board(events, {0.5, 3.5})
  board:shift()
  board:paint_at(3, 3, board:radius(), 2)
  check("big brush paints many tiles", board.painted > 9)
  local cheese
  for _, tile in pairs(board.tiles) do if tile.kind == "cheese" then cheese = tile end end
  check("a cheese exists", cheese ~= nil)
  board:paint_at(cheese.column, cheese.row, 0.5, 1)
  local woke
  for _, body in ipairs(board.wanderers) do if body.kind == "mouse" then woke = true end end
  check("cheese activates the mouse", woke)
  for _ = 1, 100 do board:update(0.05) end
  check("mouse wanders along links", board.wanderers[1].cell ~= cheese.id or board.wanderers[1].moving)

  -- Books and snakes score when uncovered; finishing every tile completes the level.
  events = {}
  board = new_board(events)
  local kinds = {}
  for _, tile in pairs(board.tiles) do kinds[tile.kind] = true end
  check("books and snakes are hidden", kinds.book and kinds.snake)
  for row = 1, 6 do
    for column = 1, 8 do board:paint_at(column, row, 0.5, 1) end
  end
  local seen = {}
  for _, event in ipairs(events) do seen[event[1]] = true end
  check("book revealed", seen.book)
  check("snake revealed", seen.snake)
  check("level completes", board.complete and seen.level)
  check("snakes slither once found", #board.wanderers >= 2)

  -- Tutorial exit prepares the queue; completion consumes existing boards.
  local game = setmetatable({
    config = {brush_radii = Board.DEFAULT_RADII}, seed = 42, level_number = 0,
    tutorial = true, stack = {}, time = 0, hint_time = 9,
    audio = {update = function() end}, tweens = Tween.new(), effects = Effects.new(),
    update_layout = function() end, input_vector = function() return 0, 0 end,
    on_event = function(self, name)
      if name == "level" then self.complete_timer = 1.2 end
    end,
  }, Game)
  game:next_level()
  game:update(1)
  game:shift_up()
  check("tutorial does not paint or shift", game.board.painted == 0 and game.board.radius_index == 1)
  game:keypressed("return")
  check("tutorial exit stacks ten levels", not game.tutorial and #game.stack == 10)
  local first = game.board
  game:start_game()
  check("tutorial exit is idempotent", game.board == first and #game.stack == 10)
  for _ = 1, 12 do
    local current, upcoming = game.board, game.stack[2]
    check("queued boards are unpainted", upcoming.painted == 0 and upcoming.radius_index == 1)
    check("queued seeds follow progression", upcoming.level.seed == game.seed + (game.level_number + 1) * 7919)
    for id = 0, current.total - 1 do
      if not current.tiles[id].done then current:finish_tile(current.tiles[id]) end
    end
    local score, x = current.score, current.player.x
    current:steer(1, 0)
    game.paused = true
    game:update(2)
    check("pause freezes the pop", game.board == current and game.complete_timer == 1.2)
    game.paused = false
    game:update(0.2)
    check("completed painter freezes during flip", current.player.x == x)
    game:update(1.1)
    check("pop activates the preloaded board", game.board == upcoming)
    check("pop preserves score and resets brush", game.board.score == score and game.board.radius_index == 1)
    check("pop replenishes stack", #game.stack == 10 and game.stack[1] == game.board)
    check("pop clears completion and pointer input", game.complete_timer == nil and game.pointer == nil)
  end
  local old_board, number, score = game.board, game.level_number, game.board.score
  game:new_maze()
  check("new maze rebuilds queue at same level", game.board ~= old_board and game.level_number == number
    and #game.stack == 10 and game.board.score == score)

  if love and love.graphics then
    local source = assert(love.filesystem.read("Shaders/flame.fs.glsl"))
    check("flame shader compiles", love.graphics.newShader(source) ~= nil)
    local scene = Game.new()
    scene:draw()
    scene:start_game()
    scene:draw()
    for id = 0, scene.board.total - 1 do scene.board:finish_tile(scene.board.tiles[id]) end
    scene:update(0.6)
    scene:draw()
    scene:update(0.7)
    scene:draw()
    check("rendered transition keeps ten boards", #scene.stack == 10 and scene.level_number == 2)
  end

  local subject = {value = 0}
  local tweens = Tween.new()
  tweens:to(subject, "value", 10, 1, "linear")
  tweens:update(0.5)
  check("tween midpoint", math.abs(subject.value - 5) < 1e-9)
  tweens:update(1)
  check("tween ends exactly", subject.value == 10 and #tweens.active == 0)
end

local ok, err = pcall(run)
print(ok and "All tests passed" or err)
if love and love.event then
  love.event.quit(ok and 0 or 1)
else
  os.exit(ok and 0 or 1)
end
