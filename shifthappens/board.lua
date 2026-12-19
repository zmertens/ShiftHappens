-- Board: the pure game model. A maze of tiles starts covered; the painter walks
-- the maze paths and paints nearby tiles. Fully painted tiles reveal what was
-- hiding underneath (books, snakes, or a cheese that wakes a wandering mouse).
local Level = require("level")
local Tween = require("tween")

local Board = {}
Board.__index = Board

Board.DEFAULT_RADII = { 0.5, 1.5, 2.5, 3.5 }
Board.POINTS = { tile = 10, book = 50, mouse = 75, snake = 25, cheese = 100, level = 200 }
Board.BOOK_COUNT = 56
Board.SPECIAL_KINDS = { "cheese", "mouse", "snake", "book" }

local PAINT_RATE = 7.2
local FIXED_DELTA = 1 / 120
local PLAYER_THRUST = 18
local PLAYER_MAX_SPEED = 6.4
local LINEAR_DRAG = 2.35
local RIGHTWARD_FORCE = 0.42
local PATH_BONUS, OFF_PATH = 1.5, 0.7
local COMBO_WINDOW = 2
local COMBO_DECAY = 0.75
local MAX_MULTIPLIER = 5
local STEPS = { up = { -1, 0 }, down = { 1, 0 }, left = { 0, -1 }, right = { 0, 1 } }
local WANDER_SPEED = { mouse = 2.6, snake = 1.1 }
local RESTITUTION = 0.72
local COLLISION_RADIUS = 0.34
local COLLISION_CHANCE = 0.075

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
    combo_multiplier = 1,
    accumulator = 0,
    complete = false,
    books_found = 0,
    goal_books = 0,
    shift_books = {},
    input_x = 0,
    input_y = 0,
    player = { cell = 0, x = 1, y = 1, vx = 0, vy = 0, facing = "down", moving = false },
  }, Board)

  local content = Level.rng(opts.seed + 7)
  local farthest = 0
  for id = 0, self.total - 1 do
    local cell = self.cells[id]
    local collision = content:next() < COLLISION_CHANCE
    self.tiles[id] = {
      id = id,
      row = cell.row,
      column = cell.column,
      distance = cell.distance,
      paint = 0,
      done = false,
      kind = "plain",
      lift = 0,
      shine = 1,
      reveal = 0,
      collision = id ~= 0 and collision
    }
    if cell.distance > self.cells[farthest].distance then farthest = id end
  end
  -- Special tiles are hidden in the grid and randomly hold one of the four
  -- collectible kinds. The farthest tile is guaranteed to contain cheese.
  for id = 1, self.total - 1 do
    local roll = content:next()
    local tile = self.tiles[id]
    if roll < 0.12 then
      tile.kind = Board.SPECIAL_KINDS[content:random(1, #Board.SPECIAL_KINDS)]
      if tile.kind == "book" then tile.book = content:random(0, Board.BOOK_COUNT - 1) end
    end
  end
  self.tiles[farthest].kind = "cheese"
  self.tiles[farthest].book = nil
  local present = {}
  for _, tile in pairs(self.tiles) do present[tile.kind] = true end
  for _, kind in ipairs({ "book", "mouse", "snake" }) do
    if not present[kind] then
      local candidates = {}
      for id = 1, self.total - 1 do
        if id ~= farthest and self.tiles[id].kind == "plain" then
          candidates[#candidates + 1] = self.tiles[id]
        end
      end
      if #candidates > 0 then
        local tile = candidates[content:random(1, #candidates)]
        tile.kind = kind
        if kind == "book" then tile.book = content:random(0, Board.BOOK_COUNT - 1) end
      end
    end
  end
  self.max_distance = math.max(1, self.cells[farthest].distance)
  for _, tile in pairs(self.tiles) do
    if tile.kind == "book" then self.goal_books = self.goal_books + 1 end
  end
  self.goal_column = self.tiles[farthest].column
  self.goal_row = self.tiles[farthest].row
  return self
end

function Board:radius()
  return self.radii[self.radius_index]
end

function Board:progress()
  return math.min(1, self.painted / self.total + self.completion_bonus)
end

function Board:shift_count()
  return #self.shift_books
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
  if self.complete or #self.shift_books == 0 then return false end
  local book = table.remove(self.shift_books)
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
  return true, book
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

function Board:award(points, multiply)
  local awarded = multiply and math.floor(points * self.combo_multiplier + 0.5) or points
  self.score = self.score + awarded
  return awarded
end

function Board:finish_tile(tile)
  tile.paint, tile.done = 1, true
  if tile.kind == "plain" then
    tile.collision = false
  end
  tile.lift, tile.shine = 0, 0
  self.tweens:to(tile, "lift", 1, 0.6, "outBack")
  self.tweens:to(tile, "shine", 1, 0.9, "linear")
  self.painted = self.painted + 1
  self.combo = self.combo_timer > 0 and self.combo + 1 or 1
  self.combo_multiplier = self.combo_timer > 0
      and math.min(MAX_MULTIPLIER, self.combo_multiplier + 0.18)
      or 1
  self.combo_timer = COMBO_WINDOW
  local tile_points = self:award(Board.POINTS.tile, true)
  self.on_event("tile", tile, self.combo, tile_points)

  if tile.kind ~= "plain" then
    self.tweens:to(tile, "reveal", 1, 0.5, "outBack", 0.15)
    local special_points = self:award(Board.POINTS[tile.kind], true)
    if tile.kind == "book" then
      self.books_found = self.books_found + 1
      self.shift_books[#self.shift_books + 1] = { tile_id = tile.id, book = tile.book }
    end
    if tile.kind == "mouse" then
      self:spawn_wanderer("mouse", tile.id)
    elseif tile.kind == "snake" then
      self:spawn_wanderer("snake", tile.id)
    elseif tile.kind == "cheese" then
      self:spawn_wanderer("mouse", tile.id)
    end
    self.on_event(tile.kind, tile, self.combo, special_points)
  end

  if self.painted == self.total then self:finish_level(tile) end
end

function Board:spawn_wanderer(kind, cell_id)
  local cell = self.cells[cell_id]
  self.wanderers[#self.wanderers + 1] = {
    kind = kind,
    cell = cell_id,
    x = cell.column,
    y = cell.row,
    facing = "down",
    wait = 0.2,
    t = 0,
    moving = false,
    speed = WANDER_SPEED[kind],
  }
end

function Board:resolve_player_collisions()
  local player = self.player
  for _, tile in pairs(self.tiles) do
    if tile.collision and not tile.done then
      local dx, dy = player.x - tile.column, player.y - tile.row
      local distance = math.sqrt(dx * dx + dy * dy)
      local minimum = COLLISION_RADIUS + 0.28
      if distance > 0 and distance < minimum then
        local nx, ny = dx / distance, dy / distance
        player.x = tile.column + nx * minimum
        player.y = tile.row + ny * minimum
        local normal_speed = player.vx * nx + player.vy * ny
        if normal_speed < 0 then
          player.vx = player.vx - (1 + RESTITUTION) * normal_speed * nx
          player.vy = player.vy - (1 + RESTITUTION) * normal_speed * ny
          player.vx = player.vx + nx * 0.15
          player.vy = player.vy + ny * 0.15
          player.bounces = (player.bounces or 0) + 1
          self.on_event("collision", tile)
          self:paint_at(tile.column, tile.row, COLLISION_RADIUS, 0.35)
        end
        player.x = math.max(1, math.min(self.columns, player.x))
        player.y = math.max(1, math.min(self.rows, player.y))
      end
    end
  end
end

local function advance(rng, cells, body, dt)
  if not body.moving then
    body.wait = body.wait - dt
    if body.wait > 0 then return end
    local options = {}
    for name, id in pairs(cells[body.cell].links) do
      if id ~= body.previous then options[#options + 1] = { name, id } end
    end
    if #options == 0 then options[1] = { next(cells[body.cell].links) } end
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

function Board:step(dt, update_player)
  self.tweens:update(dt)
  self.combo_timer = math.max(0, self.combo_timer - dt)
  if self.combo_timer <= 0 then
    self.combo_multiplier = math.max(1, self.combo_multiplier - COMBO_DECAY * dt)
  end

  if update_player then
    local player = self.player
    player.vx = player.vx + (self.input_x * PLAYER_THRUST + RIGHTWARD_FORCE) * dt
    player.vy = player.vy + self.input_y * PLAYER_THRUST * dt
    local damping = math.exp(-LINEAR_DRAG * dt)
    player.vx, player.vy = player.vx * damping, player.vy * damping
    local speed = math.sqrt(player.vx * player.vx + player.vy * player.vy)
    if speed > PLAYER_MAX_SPEED then
      player.vx = player.vx / speed * PLAYER_MAX_SPEED
      player.vy = player.vy / speed * PLAYER_MAX_SPEED
      speed = PLAYER_MAX_SPEED
    end
    player.x = math.max(1, math.min(self.columns, player.x + player.vx * dt))
    player.y = math.max(1, math.min(self.rows, player.y + player.vy * dt))
    self:resolve_player_collisions()
    player.speed = speed
    player.speed_ratio = speed / PLAYER_MAX_SPEED
    player.moving = speed > 0.28
    if player.moving then
      if math.abs(player.vx) > math.abs(player.vy) then
        player.facing = player.vx > 0 and "right" or "left"
      else
        player.facing = player.vy > 0 and "down" or "up"
      end
    end
    player.cell = (math.floor(player.y + 0.5) - 1) * self.columns + math.floor(player.x + 0.5) - 1
    self:paint_at(player.x, player.y, self:radius(), dt * PAINT_RATE, player.cell)
  end

  for _, body in ipairs(self.wanderers) do
    advance(self.rng, self.cells, body, dt)
    -- The mouse is a helper: it paints the tiles it scurries across.
    if update_player and body.kind == "mouse" then
      self:paint_at(body.x, body.y, self.radii[1], dt * PAINT_RATE * 0.7)
    end
  end
end

function Board:update(dt, update_player)
  update_player = update_player ~= false
  self.accumulator = self.accumulator + dt
  while self.accumulator + 1e-12 >= FIXED_DELTA do
    self:step(FIXED_DELTA, update_player)
    self.accumulator = math.max(0, self.accumulator - FIXED_DELTA)
  end
end

return Board
