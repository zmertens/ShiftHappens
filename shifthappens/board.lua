-- Board: the pure game model. A maze of tiles starts covered; the painter walks
-- the maze paths and paints nearby tiles. Fully painted tiles reveal what was
-- hiding underneath (books, snakes, or a cheese that wakes a wandering mouse).
local Level = require("level")
local Tween = require("tween")

local Board = {}
Board.__index = Board

Board.DEFAULT_RADII = {0.5, 1.5, 2.5, 3.5}
Board.POINTS = {tile = 10, book = 50, snake = 25, cheese = 100, level = 200}
Board.BOOK_COUNT = 56

local PAINT_RATE = 2.2
local PLAYER_SPEED = 4.2
local ACCELERATION = 14
local PATH_BONUS, OFF_PATH = 1.5, 0.7
local COMBO_WINDOW = 2
local STEPS = {up = {-1, 0}, down = {1, 0}, left = {0, -1}, right = {0, 1}}
local WANDER_SPEED = {mouse = 2.6, snake = 1.1}

function Board.new(opts)
  local radii = opts.brush_radii or Board.DEFAULT_RADII
  assert(type(radii) == "table" and #radii > 0, "brush_radii must contain at least one radius")
  for index, radius in ipairs(radii) do
    assert(type(radius) == "number" and radius > 0,
      ("brush_radii[%d] must be a positive number"):format(index))
  end
  local level = Level.generate(opts.rows, opts.columns, opts.seed)
  local self = setmetatable({
    level = level,
    rows = level.rows,
    columns = level.columns,
    cells = level.cells,
    total = level.rows * level.columns,
    painted = 0,
    score = opts.score or 0,
    radii = radii,
    radius_index = 1,
    completion_bonus = 0,
    on_event = opts.on_event or function() end,
    tweens = Tween.new(),
    rng = Level.rng(opts.seed + 99),
    wanderers = {},
    tiles = {},
    combo = 0,
    combo_timer = 0,
    complete = false,
    input_x = 0, input_y = 0,
    player = {cell = 0, x = 1, y = 1, vx = 0, vy = 0, facing = "down", moving = false},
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
  return self.radii[self.radius_index]
end

function Board:progress()
  return math.min(1, self.painted / self.total + self.completion_bonus)
end

function Board:finish_level(tile)
  if self.complete then return end
  self.complete = true
  self:award(Board.POINTS.level)
  self.on_event("level", tile)
end

function Board:paint_shift_tiles(target_progress)
  local candidates = {}
  local radius = self:radius()
  for _, tile in pairs(self.tiles) do
    local distance = math.sqrt((tile.column - self.player.x) ^ 2 + (tile.row - self.player.y) ^ 2)
    if not tile.done and distance > radius then candidates[#candidates + 1] = tile end
  end
  for index = #candidates, 2, -1 do
    local pick = self.rng:random(1, index)
    candidates[index], candidates[pick] = candidates[pick], candidates[index]
  end

  local needed = math.max(0, math.ceil(target_progress * self.total - self.painted - 1e-9))
  for index = 1, math.min(needed, #candidates) do
    self:finish_tile(candidates[index])
  end
end

function Board:shift()
  if self.complete then return false end
  local shift_steps = math.max(1, #self.radii - 1)
  local target_progress = math.min(1, self:progress() + 1 / shift_steps)
  self.radius_index = math.min(#self.radii, self.radius_index + 1)
  self.completion_bonus = 0
  self:paint_shift_tiles(target_progress)
  self.completion_bonus = math.max(0, target_progress - self.painted / self.total)
  if target_progress >= 1 then
    self.completion_bonus = 0
    for id = 0, self.total - 1 do
      if not self.tiles[id].done then self:finish_tile(self.tiles[id]) end
    end
  end
  return true
end

-- Free movement: `dx, dy` is the desired direction (each -1..1). The painter
-- glides anywhere on the board; maze links only affect how fast tiles paint.
function Board:steer(dx, dy)
  local length = math.sqrt(dx * dx + dy * dy)
  if length > 1 then dx, dy = dx / length, dy / length end
  self.input_x, self.input_y = dx, dy
end

function Board:linked(a, b)
  if a == b then return true end
  for _, id in pairs(self.cells[a].links) do
    if id == b then return true end
  end
  return false
end

function Board:paint_at(x, y, radius, amount, from_cell)
  for row = math.max(1, math.floor(y - radius)), math.min(self.rows, math.ceil(y + radius)) do
    for column = math.max(1, math.floor(x - radius)), math.min(self.columns, math.ceil(x + radius)) do
      local tile = self.tiles[(row - 1) * self.columns + column - 1]
      local distance = math.sqrt((column - x) ^ 2 + (row - y) ^ 2)
      if not tile.done and distance <= radius then
        local rate = from_cell and (self:linked(from_cell, tile.id) and PATH_BONUS or OFF_PATH) or 1
        tile.paint = tile.paint + amount * rate * (1 - 0.55 * distance / (radius + 0.5))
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

  if self:progress() >= 1 then
    self.completion_bonus = 0
    for id = 0, self.total - 1 do
      if not self.tiles[id].done then self:finish_tile(self.tiles[id]) end
    end
    self:finish_level(tile)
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
  local blend = 1 - math.exp(-ACCELERATION * dt)
  player.vx = player.vx + (self.input_x * PLAYER_SPEED - player.vx) * blend
  player.vy = player.vy + (self.input_y * PLAYER_SPEED - player.vy) * blend
  player.x = math.max(1, math.min(self.columns, player.x + player.vx * dt))
  player.y = math.max(1, math.min(self.rows, player.y + player.vy * dt))
  player.moving = math.abs(player.vx) + math.abs(player.vy) > 0.4
  if player.moving then
    if math.abs(player.vx) > math.abs(player.vy) then player.facing = player.vx > 0 and "right" or "left"
    else player.facing = player.vy > 0 and "down" or "up" end
  end
  player.cell = (math.floor(player.y + 0.5) - 1) * self.columns + math.floor(player.x + 0.5) - 1
  self:paint_at(player.x, player.y, self:radius(), dt * PAINT_RATE, player.cell)

  for _, body in ipairs(self.wanderers) do
    advance(self.rng, self.cells, body, dt)
    -- The mouse is a helper: it paints the tiles it scurries across.
    if body.kind == "mouse" then
      self:paint_at(body.x, body.y, self.radii[1], dt * PAINT_RATE * 0.7)
    end
  end
end

return Board
