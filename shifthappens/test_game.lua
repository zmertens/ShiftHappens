-- Run with LÖVE (`love shifthappens --test`) or plain Lua (`lua test_game.lua`
-- from this directory). Exits 0 on success and 1 on failure.
local Board = require("board")
local Effects = require("effects")
local Level = require("level")
local Tween = require("tween")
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
        100, {MazeStates.ACTION.FADE_IN})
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
  local shift_seen = {}
  for _, event in ipairs(shift_events) do shift_seen[event[1]] = true end
  check("shift completion uses level event", shift_seen.level)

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

  if love and love.graphics then
    local source = assert(love.filesystem.read("Shaders/flame.fs.glsl"))
    check("flame shader compiles", love.graphics.newShader(source) ~= nil)
    local Game = require("game")
    local game = Game.new()
    game:update(1 / 60)
    game:draw()
    check("PNG state quilt renders without the legacy tile scene",
      #game.quilt_states == 9 and game.lantern_lights ~= nil)
    check("progress bar is outside the board",
      select(2, game:progress_bar_bounds()) > game.layout.oy + game.layout.tile_y * game.board.rows)
    local items = game:collect_items()
    check("quilt can collect board entities",
      #items >= 1)
    local first_board = game.board
    first_board.player.x, first_board.input_x = first_board.columns, 1
    check("player crosses into adjacent sub-level", game:move_between_sublevels()
      and game.current_sublevel == 2 and game.board ~= first_board)
    game.board.player.x, game.board.input_x = 1, -1
    check("returning preserves sub-level state", game:move_between_sublevels()
      and game.current_sublevel == 1 and game.board == first_board)
    local book
    for _, tile in pairs(game.board.tiles) do
      if tile.kind == "book" then book = tile break end
    end
    book.done, book.reveal = true, 1
    check("discovered books add lantern light", #game:collect_lantern_lights() == 2)
    first_board.player.x, first_board.input_x = first_board.columns, 1
    check("player can leave a lit object behind", game:move_between_sublevels())
    game:draw()
    check("inactive sub-level lights remain active", #game.lantern_lights == 2)
    book.reveal = 0.5
    first_board.tweens:to(book, "reveal", 1, 1, "linear")
    game:update(0.5)
    check("inactive sub-level objects keep updating", book.reveal > 0.5)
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
