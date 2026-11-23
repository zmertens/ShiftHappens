-- Run with LÖVE (`love shifthappens --test`) or plain Lua (`lua test_game.lua`
-- from this directory). Exits 0 on success and 1 on failure.
local Board = require("board")
local Level = require("level")
local Tween = require("tween")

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

  local function new_board(events)
    return Board.new({rows = 6, columns = 8, seed = 42,
      on_event = function(name, tile) events[#events + 1] = {name, tile} end})
  end

  -- Shift changes the brush radius within bounds.
  local board = new_board({})
  check("starts at radius level 2", board:radius() == Board.RADII[2])
  check("shift up", board:shift(1) and board:radius() == Board.RADII[3])
  board:shift(10)
  check("clamped at max", board.radius_index == #Board.RADII and not board:shift(1))
  board:shift(-10)
  check("clamped at min", board.radius_index == 1 and not board:shift(-1))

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
  board = new_board(events)
  board:shift(2)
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
  board:shift(2)
  for row = 1, 6 do
    for column = 1, 8 do board:paint_at(column, row, 0.5, 1) end
  end
  local seen = {}
  for _, event in ipairs(events) do seen[event[1]] = true end
  check("book revealed", seen.book)
  check("snake revealed", seen.snake)
  check("level completes", board.complete and seen.level)
  check("snakes slither once found", #board.wanderers >= 2)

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
