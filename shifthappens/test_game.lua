-- Run with LÖVE (`love shifthappens --test`) or plain Lua (`lua test_game.lua`
-- from this directory). Exits 0 on success and 1 on failure.
local Board = require("board")
local Effects = require("effects")
local Level = require("level")
local Tween = require("tween")
local Game = require("game")
local MazeStates = require("maze_states")

local function check(label, condition)
  if not condition then error("FAILED: " .. label, 0) end
end

local function run()
  check("MazeStates wrapper has a usable API",
    type(MazeStates.available) == "function" and type(MazeStates.new) == "function")
  if love then
    local states = MazeStates.new()
    check("native MazeStates wrapper loads", states ~= nil)
    if states then
      local entry = states:put_maze(
        "--rows=3 --columns=3 --algo=dfs -s 42 -d -o PNG --base64",
        100, { MazeStates.ACTION.FADE_IN })
      check("native MazeStates stores a PNG level",
        entry ~= nil and entry.b64:sub(1, 8) == "iVBORw0K")
      if entry then
        local png = love.data.decode("data", "base64", entry.b64)
        local image_data = love.image.newImageData(png)
        check("MazeStates base64 decodes directly as PNG",
          image_data:getWidth() > 0 and image_data:getHeight() > 0)
        check("MazeStates hierarchy is renderable",
          states:walk(MazeStates.PRE_ORDER)[1] ~= nil)
      end
      states:free()
    end
  end

  -- Mazes are perfect: connected, and every cell links back to its neighbors.
  local level = Level.generate(6, 8, 42)
  local repeated = Level.generate(6, 8, 42)
  check("gameplay maze uses Lua generator", level.backend == "lua")
  local links, reached = 0, 0
  for id = 0, 47 do
    local cell = level.cells[id]
    check("cell has a distance", cell.distance ~= nil)
    check("same seed preserves cell distance", repeated.cells[id].distance == cell.distance)
    reached = reached + 1
    for name, other in pairs(cell.links) do
      links = links + 1
      check("links are symmetric",
        level.cells[other].links[({ up = "down", down = "up", left = "right", right = "left" })[name]] == id)
      check("same seed preserves maze links", repeated.cells[id].links[name] == other)
    end
  end
  check("every cell reachable", reached == 48)
  check("spanning tree edge count", links / 2 == 47)

  local function new_board(events, radii)
    return Board.new({
      rows = 6,
      columns = 8,
      seed = 42,
      brush_radii = radii,
      on_event = function(name, tile) events[#events + 1] = { name, tile } end
    })
  end

  -- Shift walks configured radii and contributes guaranteed completion progress.
  local shift_events = {}
  local board = new_board(shift_events, { 0.75, 1.5, 2.5, 3.5 })
  check("starts at first configured radius", board:radius() == 0.75)
  check("cannot shift without a gathered book", not board:shift())
  for index = 1, 3 do
    board.shift_books[index] = { tile_id = index, book = index }
  end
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

  local stack_board = new_board({})
  for _, tile in pairs(stack_board.tiles) do tile.kind, tile.book = "plain", nil end
  stack_board.tiles[0].kind, stack_board.tiles[0].book = "book", 11
  stack_board.tiles[1].kind, stack_board.tiles[1].book = "book", 22
  stack_board:finish_tile(stack_board.tiles[0])
  stack_board:finish_tile(stack_board.tiles[1])
  check("gathered books stack as shifts", stack_board:shift_count() == 2)
  local shifted, consumed = stack_board:shift()
  check("shift pops the last gathered book",
    shifted and consumed.book == 22 and stack_board:shift_count() == 1)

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

  -- Hidden special tiles and randomized collision bumpers preserve the 2D grid.
  board = new_board({})
  local special_kinds = {}
  local collision_tile
  for _, tile in pairs(board.tiles) do
    special_kinds[tile.kind] = true
    if tile.collision and not collision_tile then collision_tile = tile end
  end
  check("special kind palette is available", special_kinds.book and special_kinds.snake
    and special_kinds.cheese)
  check("mouse has a point value", Board.POINTS.mouse > 0)
  if collision_tile then
    board.player.x = collision_tile.column + 0.2
    board.player.y = collision_tile.row
    board.player.vx = -1
    board.player.vy = 0
    board:resolve_player_collisions()
    check("collision bumper rebounds with restitution", board.player.vx > 0
      and (board.player.bounces or 0) > 0)
  end

  -- Movement is free (walls do not block) and stays on the board.
  board:steer(1, 1)
  for _ = 1, 20 do board:update(0.05) end
  check("player moves freely", board.player.x > 2 and board.player.y > 2)
  board:steer(-1, -1)
  for _ = 1, 200 do board:update(0.05) end
  check("player clamped to board", board.player.x == 1 and board.player.y == 1)

  -- Fixed-step force movement preserves inertia and produces the same result
  -- regardless of how render frames divide the elapsed time.
  local coarse, fine = new_board({}), new_board({})
  coarse:steer(1, 0)
  fine:steer(1, 0)
  coarse:update(0.5)
  for _ = 1, 60 do fine:update(1 / 120) end
  check("fixed-step movement is frame-rate independent",
    math.abs(coarse.player.x - fine.player.x) < 1e-9
    and math.abs(coarse.player.vx - fine.player.vx) < 1e-9)
  coarse:steer(0, 0)
  local moving_velocity = coarse.player.vx
  coarse:update(1 / 120)
  check("force steering preserves momentum",
    coarse.player.vx > 0 and coarse.player.vx < moving_velocity)
  check("speed ratio remains normalized",
    coarse.player.speed_ratio >= 0 and coarse.player.speed_ratio <= 1)

  local painting_board = new_board({})
  for _, tile in pairs(painting_board.tiles) do tile.collision = false end
  painting_board:steer(1, 0)
  painting_board:update(0.8)
  check("movement paints newly crossed tiles", painting_board.painted > 1)

  local combo_board = new_board({})
  combo_board:finish_tile(combo_board.tiles[0])
  combo_board:finish_tile(combo_board.tiles[1])
  check("rapid tiles increase score multiplier", combo_board.combo_multiplier > 1)
  combo_board:update(4, false)
  check("score multiplier decays to baseline", combo_board.combo_multiplier == 1)

  -- Tiles linked through the maze paint faster than unlinked neighbors.
  board = new_board({})
  local _, linked_id = next(board.cells[0].links)
  local unlinked_id
  for _, name in ipairs({ "up", "down", "left", "right" }) do
    local id = ({ right = 1, down = 8 })[name]
    if id and not board.cells[0].links[name] then unlinked_id = id end
  end
  if unlinked_id then
    board:paint_at(1, 1, 1.5, 0.1, 0)
    check("path tiles paint faster", board.tiles[linked_id].paint > board.tiles[unlinked_id].paint)
  end

  -- A bigger brush paints neighbors; the farthest tile hides the cheese that wakes the mouse.
  events = {}
  board = new_board(events, { 0.5, 3.5 })
  board.shift_books[1] = { tile_id = -1, book = 0 }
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
    check("cover shader compiles",
      love.graphics.newShader(assert(love.filesystem.read("Shaders/cover.fs.glsl"))) ~= nil)
    local diorama_source = assert(love.filesystem.read("Shaders/diorama.fs.glsl"))
    check("diorama shader compiles", love.graphics.newShader(diorama_source) ~= nil)
    local game = Game.new()
    check("tutorial starts active", game.tutorial_active)
    check("tutorial publisher icon loads",
      game.publisher_icon:getWidth() > 0 and game.publisher_icon:getHeight() > 0)
    game:draw()
    game.tutorial_time = 29.9
    game:update(0.2)
    check("tutorial loops after 30 seconds", game.tutorial_time < 1)
    local tutorial_x = game.board.player.x
    game:update(1)
    check("tutorial waits without moving player", game.board.player.x == tutorial_x)
    game:keypressed("space")
    check("any key dismisses tutorial", not game.tutorial_active and not game.paused)
    game:update(1 / 60)
    game:draw()
    check("PNG state quilt renders without the legacy tile scene",
      #game.quilt_states == 9 and game.cover_image ~= nil)
    check("one board spans the complete quilt",
      game.board.columns == game.quilt_cell_columns * 3
      and game.board.rows == game.quilt_cell_rows * 3)
    local items = game:collect_items()
    check("quilt can collect board entities",
      #items >= 1)
    local first_board = game.board
    for _, tile in pairs(first_board.tiles) do tile.collision = false end
    first_board.player.x = game.quilt_cell_columns - 0.1
    first_board:steer(1, 0)
    first_board:update(0.5)
    check("player crosses quilt image boundaries continuously",
      game.board == first_board and first_board.player.x > game.quilt_cell_columns)
    first_board.player.x = game.quilt_cell_columns * 2
    game:update_camera(0, true)
    check("camera follows across the continuous quilt", game.camera_x > 0)
    local initial_zoom = game.zoom
    game:wheelmoved(0, 1)
    check("wheel up zooms in by a grid-aware step",
      game.zoom > initial_zoom and game.layout.tile > 0)
    for _ = 1, 20 do game:wheelmoved(0, -1) end
    check("wheel zoom stays within its lower bound", game.zoom >= 0.7)
    local book
    for _, tile in pairs(game.board.tiles) do
      if tile.kind == "book" then
        book = tile
        break
      end
    end
    book.done, book.reveal = true, 1
    game:draw()
    local row, column = book.row, book.column
    local r = game.cover_data:getPixel(column - 1, row - 1)
    check("cover mask cuts out painted tiles", r == 1)
    book.reveal = 0.5
    first_board.tweens:to(book, "reveal", 1, 1, "linear")
    game:update(0.5)
    check("continuous-world objects keep updating", book.reveal > 0.5)

    local old_level = game.level_number
    local old_quilt = game.quilt_states[1].b64
    for index = 1, #game.board.radii - 1 do
      game.board.shift_books[#game.board.shift_books + 1] = { tile_id = -index, book = index }
    end
    while not game.board.complete do game:shift_up() end
    check("max flame schedules quilt regeneration", game.complete_timer ~= nil)
    game.complete_timer = 0
    game:update(1 / 60)
    check("max flame recreates the whole quilt",
      game.level_number == old_level + 1 and game.quilt_states[1].b64 ~= old_quilt)
    check("completed quilt remains beneath the new quilt",
      #game.completed_quilts == 1
      and game.completed_quilts[1].level_number == old_level
      and #game.completed_quilts[1].states == 9
      and game.completed_quilts[1].states[1].b64 == old_quilt)
    check("new quilt drops onto the completed stack",
      game.stack_drop > 0 and game.pending_completed_quilt == nil)
    check("quilt transition replenishes the diorama stack", #game.stack == 10)
    game:draw()

    for level = 2, 8 do
      game.pending_completed_quilt = {
        level_number = level,
        states = game.quilt_states,
      }
      game:commit_completed_quilt()
    end
    check("completed quilt history stays bounded",
      #game.completed_quilts == 6 and game.completed_quilts[1].level_number == 3)

    local flip_level = game.level_number
    for id = 0, game.board.total - 1 do
      if not game.board.tiles[id].done then game.board:finish_tile(game.board.tiles[id]) end
    end
    game:update(0.6)
    game:draw()
    game:update(0.7)
    game:draw()
    check("rendered transition keeps ten boards",
      #game.stack == 10 and game.level_number == flip_level + 1)
  end

  local subject = { value = 0 }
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
