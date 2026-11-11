-- Physics for entity movement: inertia-based motion with acceleration,
-- damping, and directional control. Entities float in "space" but can be
-- steered via cardinal keys. Snakes hunt by steering toward the player.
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

-- Entity physics parameters: tune for "floating" feel.
local ACCEL = 12
local MAX_SPEED = 3.0
local DAMPING = 0.88

-- Hops: a thrust impulse followed by light drag so gravity shapes the arc.
local HOP_DURATION = 1.5
local HOP_DAMPING = 0.995
local HOP_MAX_SPEED = 6.0

function Physics.new()
  local self = setmetatable({}, Physics)
  self.bodies = {}
  -- Gravity in cells/s^2 along grid axes (x = columns, y = rows).
  self.gravity_x, self.gravity_y = 0, 0
  return self
end

-- Spawn a physics body at a cell center with zero velocity.
function Physics:spawn(entity_id, row, column, grid_scale)
  local body = {
    id = entity_id,
    row = row, column = column,
    vx = 0, vy = 0,
    ax = 0, ay = 0,
    speed_multiplier = 1,
    grid_scale = grid_scale or 32,
    hop_time = 0,
  }
  self.bodies[entity_id] = body
  return body
end

-- Apply directional steering (accumulates into acceleration).
function Physics:steer(entity_id, direction)
  local body = self.bodies[entity_id]
  if not body then return end
  local d = DIRECTIONS[direction]
  if d then
    body.ax = body.ax + d.x * ACCEL * body.speed_multiplier
    body.ay = body.ay + d.y * ACCEL * body.speed_multiplier
  end
end

function Physics:set_gravity(gx, gy)
  self.gravity_x, self.gravity_y = gx, gy
end

-- Launch a body with a thrust impulse (cells/s); it stays light-dragged for a while.
function Physics:hop(entity_id, ix, iy)
  local body = self.bodies[entity_id]
  if not body or body.hop_time > 0 then return false end
  body.vx, body.vy = body.vx + ix, body.vy + iy
  body.hop_time = HOP_DURATION
  return true
end

function Physics:is_airborne(entity_id)
  local body = self.bodies[entity_id]
  return body ~= nil and body.hop_time > 0
end

-- Clamp velocity to max speed.
local function clamp_velocity(vx, vy, max_speed)
  local speed = math.sqrt(vx * vx + vy * vy)
  if speed > max_speed then
    local scale = max_speed / speed
    vx, vy = vx * scale, vy * scale
  end
  return vx, vy
end

-- Integrate physics over a time step.
function Physics:update(dt)
  for _, body in pairs(self.bodies) do
    -- Apply acceleration to velocity.
    body.vx = body.vx + (body.ax + self.gravity_x) * dt
    body.vy = body.vy + (body.ay + self.gravity_y) * dt

    local airborne = body.hop_time > 0
    body.hop_time = math.max(0, body.hop_time - dt)

    -- Clamp to max speed.
    local max_speed = airborne and HOP_MAX_SPEED or MAX_SPEED
    body.vx, body.vy = clamp_velocity(body.vx, body.vy, max_speed * body.speed_multiplier)

    -- Preserve the 60 Hz damping rate regardless of the time step.
    local damping = (airborne and HOP_DAMPING or DAMPING) ^ (dt * 60)
    body.vx = body.vx * damping
    body.vy = body.vy * damping
    
    -- Stop if very slow.
    if self.gravity_x == 0 and math.abs(body.vx) < 0.01 then body.vx = 0 end
    if self.gravity_y == 0 and math.abs(body.vy) < 0.01 then body.vy = 0 end
    
    -- Positions and velocities are in cells, not pixels.
    local delta_row = body.vy * dt
    local delta_col = body.vx * dt
    body.row = body.row + delta_row
    body.column = body.column + delta_col
    
    -- Reset acceleration each frame (impulse-like).
    body.ax = 0
    body.ay = 0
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
