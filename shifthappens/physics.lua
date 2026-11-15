-- Arcade movement in grid space, with normalized input and no passive drift.
local Physics = {}
Physics.__index = Physics

-- Rounding helper for converting float positions to grid cells.
local function round(x)
  return math.floor(x + 0.5)
end

local DIRECTIONS = {
  up = {x = 0, y = -1},
  down = {x = 0, y = 1},
  left = {x = -1, y = 0},
  right = {x = 1, y = 0},
}

local MAX_SPEED = 3.0
local UPDATE_STEP_BUDGET = 1 / 60
local PLATFORM_STEP_BUDGET = 1 / 120
local PLATFORM_GRAVITY = 20
local PLATFORM_MAX_FALL_SPEED = 12
local PLATFORM_MOVE_SPEED = 5
local PLATFORM_GROUND_ACCELERATION = 32
local PLATFORM_AIR_ACCELERATION = 14
local PLATFORM_FRICTION = 24
local PLATFORM_JUMP_SPEED = 7.5

local function approach(value, target, amount)
  if value < target then return math.min(target, value + amount) end
  return math.max(target, value - amount)
end

local function overlaps(body, tile)
  return body.column + body.half_width > tile.column - 0.5
    and body.column - body.half_width < tile.column + 0.5
    and body.row + body.half_height > tile.row - 0.5
    and body.row - body.half_height < tile.row + 0.5
end

local function platform_axes(body)
  local turn = body.gravity_turns % 4
  if turn == 1 then return 0, -1, 1, 0 end
  if turn == 2 then return -1, 0, 0, -1 end
  if turn == 3 then return 0, 1, -1, 0 end
  return 1, 0, 0, 1
end

function Physics.new()
  local self = setmetatable({}, Physics)
  self.bodies = {}
  return self
end

-- Spawn a physics body at a cell center with zero velocity.
function Physics:spawn(entity_id, row, column, grid_scale)
  local body = {
    id = entity_id,
    row = row, column = column,
    vx = 0, vy = 0,
    input_x = 0, input_y = 0,
    speed_multiplier = 1,
    grid_scale = grid_scale or 32,
    mode = "arcade",
  }
  self.bodies[entity_id] = body
  return body
end

function Physics:enable_platformer(entity_id, cells)
  local body = assert(self.bodies[entity_id], "Unknown physics body: " .. tostring(entity_id))
  body.mode = "platform"
  body.half_width, body.half_height = 0.28, 0.38
  body.platforms = {}
  for _, cell in ipairs(cells) do
    body.platforms[#body.platforms + 1] = {
      id = cell.id,
      row = cell.row,
      column = cell.column,
    }
  end
  body.move_axis = 0
  body.gravity_turns = 0
  body.grounded = false
  body.support_cell = nil
  return body
end

function Physics:set_platform_rotation(entity_id, turns)
  local body = assert(self.bodies[entity_id], "Unknown physics body: " .. tostring(entity_id))
  assert(body.mode == "platform", "Body is not using platform physics")
  body.gravity_turns = turns % 4
  body.grounded = false
  body.support_cell = nil
end

function Physics:place_on_platform(entity_id, cell)
  local body = assert(self.bodies[entity_id], "Unknown physics body: " .. tostring(entity_id))
  assert(body.mode == "platform", "Body is not using platform physics")
  local _, _, gravity_x, gravity_y = platform_axes(body)
  body.column = cell.column - gravity_x * (0.5 + body.half_width)
  body.row = cell.row - gravity_y * (0.5 + body.half_height)
  body.vx, body.vy = 0, 0
  body.move_axis = 0
  body.grounded = true
  body.support_cell = cell.id
end

function Physics:drive(entity_id, axis)
  local body = self.bodies[entity_id]
  if not body or body.mode ~= "platform" then return end
  body.move_axis = math.max(-1, math.min(1, axis or 0))
end

function Physics:jump(entity_id)
  local body = self.bodies[entity_id]
  if not body or body.mode ~= "platform" or not body.grounded then return false end
  local _, _, gravity_x, gravity_y = platform_axes(body)
  body.vx = body.vx - gravity_x * PLATFORM_JUMP_SPEED
  body.vy = body.vy - gravity_y * PLATFORM_JUMP_SPEED
  body.grounded = false
  body.support_cell = nil
  return true
end

function Physics:platform_cell(entity_id)
  local body = self.bodies[entity_id]
  return body and body.support_cell or nil
end

function Physics:steer(entity_id, direction, strength)
  local body = self.bodies[entity_id]
  if not body then return end
  local d = DIRECTIONS[direction]
  if d then
    body.input_x = body.input_x + d.x * (strength or 1)
    body.input_y = body.input_y + d.y * (strength or 1)
  end
end

function Physics:speed_limit(entity_id)
  local body = assert(self.bodies[entity_id], "Unknown physics body: " .. tostring(entity_id))
  local speed = body.mode == "platform" and PLATFORM_MOVE_SPEED or MAX_SPEED
  return speed * body.speed_multiplier
end

local function update_arcade(self, body, dt)
  local length = math.max(1, math.sqrt(body.input_x ^ 2 + body.input_y ^ 2))
  local speed = self:speed_limit(body.id)
  body.vx, body.vy = body.input_x / length * speed, body.input_y / length * speed
  body.input_x, body.input_y = 0, 0
  while dt > 0 do
    local step = math.min(dt, UPDATE_STEP_BUDGET)
    dt = dt - step
    body.row = body.row + body.vy * step
    body.column = body.column + body.vx * step
  end
end

local function resolve_axis(body, axis, velocity, gravity_axis)
  local coordinate = axis == "column" and "column" or "row"
  local half_extent = axis == "column" and body.half_width or body.half_height
  for _, tile in ipairs(body.platforms) do
    if overlaps(body, tile) then
      if velocity > 0 then
        body[coordinate] = math.min(body[coordinate], tile[coordinate] - 0.5 - half_extent)
      elseif velocity < 0 then
        body[coordinate] = math.max(body[coordinate], tile[coordinate] + 0.5 + half_extent)
      end
      if gravity_axis and velocity * gravity_axis > 0 then
        body.grounded = true
        body.support_cell = tile.id
      end
      if axis == "column" then body.vx = 0 else body.vy = 0 end
    end
  end
end

local function update_platform(self, body, dt)
  local tangent_x, tangent_y, gravity_x, gravity_y = platform_axes(body)
  local tangent_speed = body.vx * tangent_x + body.vy * tangent_y
  local gravity_speed = body.vx * gravity_x + body.vy * gravity_y
  local speed = self:speed_limit(body.id)
  if body.move_axis ~= 0 then
    local acceleration = body.grounded and PLATFORM_GROUND_ACCELERATION or PLATFORM_AIR_ACCELERATION
    tangent_speed = approach(tangent_speed, body.move_axis * speed, acceleration * dt)
  elseif body.grounded then
    tangent_speed = approach(tangent_speed, 0, PLATFORM_FRICTION * dt)
  end
  gravity_speed = math.min(PLATFORM_MAX_FALL_SPEED, gravity_speed + PLATFORM_GRAVITY * dt)
  body.vx = tangent_x * tangent_speed + gravity_x * gravity_speed
  body.vy = tangent_y * tangent_speed + gravity_y * gravity_speed
  body.grounded = false
  body.support_cell = nil

  while dt > 0 do
    local step = math.min(dt, PLATFORM_STEP_BUDGET)
    dt = dt - step
    if tangent_x ~= 0 then
      body.column = body.column + body.vx * step
      resolve_axis(body, "column", body.vx, nil)
    else
      body.row = body.row + body.vy * step
      resolve_axis(body, "row", body.vy, nil)
    end
    if gravity_x ~= 0 then
      body.column = body.column + body.vx * step
      resolve_axis(body, "column", body.vx, gravity_x)
    else
      body.row = body.row + body.vy * step
      resolve_axis(body, "row", body.vy, gravity_y)
    end
  end
  body.move_axis = 0
end

function Physics:update(dt)
  for _, body in pairs(self.bodies) do
    if body.mode == "platform" then
      update_platform(self, body, dt)
    else
      update_arcade(self, body, dt)
    end
  end
end

-- Snap a body to the nearest grid cell (for when it crosses a threshold).
function Physics:snap_to_grid(entity_id)
  local body = self.bodies[entity_id]
  if not body then return nil end
  local row = round(body.row)
  local col = round(body.column)
  body.row, body.column = row, col
  return row, col
end

-- Get the current grid cell (as integers).
function Physics:cell(entity_id)
  local body = self.bodies[entity_id]
  if not body then return nil end
  return round(body.row), round(body.column)
end

-- Get the visual offset (subpixel position within the current cell).
function Physics:offset(entity_id, tile_width, tile_height)
  local body = self.bodies[entity_id]
  if not body then return 0, 0 end
  local cell_row = round(body.row)
  local cell_col = round(body.column)
  local offset_row = (body.row - cell_row) * (tile_height or body.grid_scale)
  local offset_col = (body.column - cell_col) * (tile_width or body.grid_scale)
  return offset_col, offset_row
end

-- Remove a body.
function Physics:remove(entity_id)
  self.bodies[entity_id] = nil
end

return Physics
