-- Board: the pure game model. A maze of tiles starts covered; the painter walks
-- the maze paths and paints nearby tiles. Fully painted tiles reveal what was
-- hiding underneath (books, snakes, or a cheese that wakes a wandering mouse).
local Level = require("level")
local Tween = require("tween")

local Board = {}
Board.__index = Board

-- Brush radius in tiles for each shift level. Larger brushes cover more ground
-- but paint the outer tiles more slowly.
Board.RADII = {0.5, 1.5, 2.5, 3.5}
Board.POINTS = {tile = 10, book = 50, snake = 25, cheese = 100, level = 200}
Board.BOOK_COUNT = 56

local PAINT_RATE = 2.2
local STEP_DURATION = 0.13
local COMBO_WINDOW = 2
local STEPS = {up = {-1, 0}, down = {1, 0}, left = {0, -1}, right = {0, 1}}
local WANDER_SPEED = {mouse = 2.6, snake = 1.1}

function Board.new(opts)
  local level = Level.generate(opts.rows, opts.columns, opts.seed)
  local self = setmetatable({
    level = level,
    rows = level.rows,
    columns = level.columns,
    cells = level.cells,
    total = level.rows * level.columns,
    painted = 0,
    score = opts.score or 0,
    radius_index = opts.radius_index or 2,
    on_event = opts.on_event or function() end,
    tweens = Tween.new(),
    rng = Level.rng(opts.seed + 99),
    wanderers = {},
    tiles = {},
    combo = 0,
    combo_timer = 0,
    complete = false,
    player = {cell = 0, x = 1, y = 1, facing = "down", moving = false, t = 0},
  }, Board)

  local content = Level.rng(opts.seed + 7)
  local farthest = 0
  for id = 0, self.total - 1 do
    local cell = self.cells[id]
    self.tiles[id] = {id = id, row = cell.row, column = cell.column, distance = cell.distance,
      paint = 0, done = false, kind = "plain", lift = 0, shine = 1, reveal = 0}
    if cell.distance > self.cells[farthest].distance then farthest = id end
  end
  for id = 1, self.total - 1 do
    local roll = content:next()
    local tile = self.tiles[id]
    if roll < 0.10 then
      tile.kind, tile.book = "book", content:random(0, Board.BOOK_COUNT - 1)
    elseif roll < 0.16 then
      tile.kind = "snake"
    end
  end
  self.tiles[farthest].kind = "cheese"
  self.tiles[farthest].book = nil
  self.max_distance = math.max(1, self.cells[farthest].distance)
  return self
end

function Board:radius()
  return Board.RADII[self.radius_index]
end

-- Positive grows the brush, negative shrinks it. Returns true when it changed.
function Board:shift(delta)
  local index = math.max(1, math.min(#Board.RADII, self.radius_index + delta))
  if index == self.radius_index then return false end
  self.radius_index = index
  return true
end

function Board:cycle_radius()
  self.radius_index = self.radius_index % #Board.RADII + 1
end

function Board:move(direction)
  local player = self.player
  local step = STEPS[direction]
  if not step then return false end
  player.facing = direction
  local target = self.cells[player.cell].links[direction]
  if player.moving or not target then return false end
  player.moving, player.t, player.target = true, 0, target
  player.from_x, player.from_y = player.x, player.y
  return true
end

-- Picks the maze direction that best closes in on a grid position.
function Board:direction_toward(column, row)
  local player = self.player
  local dx, dy = column - player.x, row - player.y
  local horizontal = dx > 0 and "right" or "left"
  local vertical = dy > 0 and "down" or "up"
  local order = math.abs(dx) >= math.abs(dy) and {horizontal, vertical} or {vertical, horizontal}
  local links = self.cells[player.cell].links
  for _, name in ipairs(order) do
    if links[name] and (name == horizontal and math.abs(dx) or math.abs(dy)) > 0.3 then return name end
  end
end

function Board:paint_at(x, y, radius, amount)
  for row = math.max(1, math.floor(y - radius)), math.min(self.rows, math.ceil(y + radius)) do
    for column = math.max(1, math.floor(x - radius)), math.min(self.columns, math.ceil(x + radius)) do
      local tile = self.tiles[(row - 1) * self.columns + column - 1]
      local distance = math.sqrt((column - x) ^ 2 + (row - y) ^ 2)
      if not tile.done and distance <= radius then
        tile.paint = tile.paint + amount * (1 - 0.55 * distance / (radius + 0.5))
        if tile.paint >= 1 then self:finish_tile(tile) end
      end
    end
  end
end

function Board:award(points)
  self.score = self.score + points
end

function Board:finish_tile(tile)
  tile.paint, tile.done = 1, true
  tile.lift, tile.shine = 0, 0
  self.tweens:to(tile, "lift", 1, 0.6, "outBack")
  self.tweens:to(tile, "shine", 1, 0.9, "linear")
  self.painted = self.painted + 1
  self.combo = self.combo_timer > 0 and self.combo + 1 or 1
  self.combo_timer = COMBO_WINDOW
  self:award(Board.POINTS.tile)
  self.on_event("tile", tile, self.combo)

  if tile.kind ~= "plain" then
    self.tweens:to(tile, "reveal", 1, 0.5, "outBack", 0.15)
    self:award(Board.POINTS[tile.kind])
    if tile.kind == "snake" then
      self:spawn_wanderer("snake", tile.id)
    elseif tile.kind == "cheese" then
      self:spawn_wanderer("mouse", tile.id)
    end
    self.on_event(tile.kind, tile)
  end

  if self.painted == self.total and not self.complete then
    self.complete = true
    self:award(Board.POINTS.level)
    self.on_event("level", tile)
  end
end

function Board:spawn_wanderer(kind, cell_id)
  local cell = self.cells[cell_id]
  self.wanderers[#self.wanderers + 1] = {
    kind = kind, cell = cell_id, x = cell.column, y = cell.row, facing = "down",
    wait = 0.2, t = 0, moving = false, speed = WANDER_SPEED[kind],
  }
end

local function advance(rng, cells, body, dt)
  if not body.moving then
    body.wait = body.wait - dt
    if body.wait > 0 then return end
    local options = {}
    for name, id in pairs(cells[body.cell].links) do
      if id ~= body.previous then options[#options + 1] = {name, id} end
    end
    if #options == 0 then options[1] = {next(cells[body.cell].links)} end
    table.sort(options, function(a, b) return a[2] < b[2] end)
    local pick = options[rng:random(1, #options)]
    body.facing, body.target, body.moving, body.t = pick[1], pick[2], true, 0
    body.from_x, body.from_y = body.x, body.y
  end
  body.t = math.min(1, body.t + dt * body.speed)
  local target = cells[body.target]
  body.x = body.from_x + (target.column - body.from_x) * body.t
  body.y = body.from_y + (target.row - body.from_y) * body.t
  if body.t >= 1 then
    body.previous, body.cell, body.moving = body.cell, body.target, false
    body.wait = 0.15 + rng:next() * 0.9
  end
end

function Board:update(dt)
  self.tweens:update(dt)
  self.combo_timer = math.max(0, self.combo_timer - dt)

  local player = self.player
  if player.moving then
    player.t = math.min(1, player.t + dt / STEP_DURATION)
    local target = self.cells[player.target]
    player.x = player.from_x + (target.column - player.from_x) * player.t
    player.y = player.from_y + (target.row - player.from_y) * player.t
    if player.t >= 1 then player.cell, player.moving = player.target, false end
  end
  self:paint_at(player.x, player.y, self:radius(), dt * PAINT_RATE)

  for _, body in ipairs(self.wanderers) do
    advance(self.rng, self.cells, body, dt)
    -- The mouse is a helper: it paints the tiles it scurries across.
    if body.kind == "mouse" then
      self:paint_at(body.x, body.y, Board.RADII[1], dt * PAINT_RATE * 0.7)
    end
  end
end

return Board
