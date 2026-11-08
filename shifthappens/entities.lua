-- Entity management: spawning, per-tick movement, colored path trails, and
-- player collision events. Each entity type keeps a distinct hue so its path
-- stays recognizable on the board (see README "Game Logic and Scoring").
local Entities = {}
Entities.__index = Entities

local DEFS = {
  cheese = {
    mobile = false, trail = false, mark = "C",
    color = {1.0, 0.85, 0.25},
    enter_event = "cheese_collected", consumed_on_enter = true,
  },
  mouse = {
    mobile = true, trail = false, mark = "M",
    color = {0.85, 0.85, 0.9},
    enter_event = "mouse_found", consumed_on_enter = true,
  },
  fire = {
    mobile = true, trail = true, mark = "F",
    color = {1.0, 0.4, 0.1},
    enter_event = "fire", trail_event = "fire", consumed_on_enter = false,
  },
  snake = {
    mobile = true, trail = false, mark = "S",
    color = {0.25, 0.9, 0.35},
    enter_event = "snake_constricts", consumed_on_enter = false,
  },
}

Entities.DEFS = DEFS

local SPRITE_DEFS = {
  fire = {width = 512, height = 512, tile_size = 512 / 3, frames = 9, rows = {1}, columns = 3},
  snake = {width = 320, height = 160, tile_size = 32, frames = 10, rows = {1}},
  mouse = {width = 96, height = 128, tile_size = 32, frames = 3, rows = {1, 2, 3, 4}},
  cheese = {width = 128, height = 128, tile_size = 16, frames = 1, rows = {7}, column = 2},
}
local FACING_ROWS = {down = 1, left = 2, right = 3, up = 4}
local FRAME_INTERVAL = 0.125

function Entities.load_sprites(config)
  local sprites = {}
  for entity_type, def in pairs(SPRITE_DEFS) do
    local path = config[entity_type .. "_spritesheet"]
    if path then
      local image = love.graphics.newImage(path)
      local width, height = image:getDimensions()
      assert(width == def.width and height == def.height,
        ("Invalid %s spritesheet dimensions: expected %dx%d, got %dx%d")
          :format(entity_type, def.width, def.height, width, height))
      image:setFilter("nearest", "nearest")
      local sprite = {image = image, tile_size = def.tile_size, frames = def.frames, quads = {}}
      for index, row in ipairs(def.rows) do
        sprite.quads[index] = {}
        for frame = 1, def.frames do
          local column = def.columns and (frame - 1) % def.columns or (def.column or 1) + frame - 2
          local frame_row = def.columns and math.floor((frame - 1) / def.columns) or row - 1
          sprite.quads[index][frame] = love.graphics.newQuad(
            column * def.tile_size, frame_row * def.tile_size,
            def.tile_size, def.tile_size, width, height)
        end
      end
      sprites[entity_type] = sprite
    end
  end
  return sprites
end

function Entities.new(cells, rows, columns, sprites)
  local self = setmetatable({}, Entities)
  self.cells = cells
  self.rows = rows
  self.columns = columns
  self.list = {}
  self.move_timer = 0
  self.move_interval = 1.0
  self.sprites = sprites or {}
  self.animation_elapsed = 0
  local fire = self.sprites.fire
  if fire then
    local system = love.graphics.newParticleSystem(fire.image, 2)
    system:setQuads(unpack(fire.quads[1]))
    system:setOffset(fire.tile_size / 2, fire.tile_size / 2)
    system:setParticleLifetime(9 / 12)
    system:setEmissionRate(12 / 9)
    system:setSizes(1)
    system:setColors(1, 1, 1, 1)
    system:emit(1)
    self.fire_system = system
  end
  return self
end

-- Decide what to spawn and where, scaled by cell count: bigger shifted-up
-- boards host more hazards. Returns {{type = ..., cell = ...}, ...}.
function Entities.spawn_plan(rows, columns, reserved, difficulty)
  reserved = reserved or {}
  local cell_count = rows * columns
  local counts = {
    cheese = 1,
    mouse = 1,
    fire = math.max(1, math.floor(cell_count / 40 * (difficulty or 1))),
    snake = math.max(1, math.floor(cell_count / 50 * (difficulty or 1))),
  }

  local occupied = {}
  local plan = {}
  for entity_type, count in pairs(counts) do
    for _ = 1, count do
      for _ = 1, 64 do
        local cell = math.random(0, cell_count - 1)
        if not reserved[cell] and not occupied[cell] then
          occupied[cell] = true
          plan[#plan + 1] = {type = entity_type, cell = cell}
          break
        end
      end
    end
  end
  return plan
end

function Entities:spawn(entity_type, cell_id)
  local def = assert(DEFS[entity_type], "Unknown entity type: " .. tostring(entity_type))
  assert(self.cells[cell_id], "Cannot place an entity outside the maze")
  local entity = {
    type = entity_type,
    def = def,
    cell = cell_id,
    facing = "down",
    board_id = self.cells[cell_id].board_id,
    trail = def.trail and {[cell_id] = true} or nil,
    trail_consumed = def.trail and {} or nil,
  }
  self.list[#self.list + 1] = entity
  return entity
end

function Entities:find(entity_type)
  for _, entity in ipairs(self.list) do
    if entity.type == entity_type then
      return entity
    end
  end
  return nil
end

function Entities:remove(entity)
  for index, candidate in ipairs(self.list) do
    if candidate == entity then
      table.remove(self.list, index)
      return
    end
  end
end

local function manhattan(cells, a, b)
  local cell_a, cell_b = cells[a], cells[b]
  return math.abs(cell_a.row - cell_b.row) + math.abs(cell_a.column - cell_b.column)
end

local function pick_next_cell(self, entity, player_cell)
  local current = self.cells[entity.cell]
  local neighbors = {}
  for _, link in pairs(current.links) do
    neighbors[#neighbors + 1] = link
  end
  if #neighbors == 0 then
    return nil
  end

  -- Snakes hunt: bias moves toward the player so keeping distance matters.
  if entity.type == "snake" and player_cell and math.random() < 0.6 then
    local best, best_distance = nil, math.huge
    for _, neighbor in ipairs(neighbors) do
      local distance = manhattan(self.cells, neighbor, player_cell)
      if distance < best_distance then
        best, best_distance = neighbor, distance
      end
    end
    return best
  end
  return neighbors[math.random(#neighbors)]
end

-- Advance mobile entities once per interval. Returns events caused by an
-- entity moving onto the player's cell (e.g. a snake constricting).
function Entities:update(dt, player_cell)
  local events = {}
  self.animation_elapsed = self.animation_elapsed + dt
  if self.fire_system then self.fire_system:update(dt) end
  self.move_timer = self.move_timer + dt
  if self.move_timer < self.move_interval then
    return events
  end
  self.move_timer = self.move_timer - self.move_interval

  for _, entity in ipairs(self.list) do
    if entity.def.mobile then
      local next_cell = pick_next_cell(self, entity, player_cell)
      if next_cell then
        local current, next_position = self.cells[entity.cell], self.cells[next_cell]
        if next_position.row ~= current.row then
          entity.facing = next_position.row > current.row and "down" or "up"
        else
          entity.facing = next_position.column > current.column and "right" or "left"
        end
        entity.cell = next_cell
        if entity.trail then
          entity.trail[next_cell] = true
        end
        if next_cell == player_cell then
          events[#events + 1] = entity.def.enter_event
        end
      end
    end
  end
  return events
end

-- Collect events for the player stepping into a cell: direct contact first,
-- then any uncrossed fire trails.
function Entities:player_entered(cell_id)
  local events = {}
  local consumed = {}
  for _, entity in ipairs(self.list) do
    if entity.cell == cell_id then
      events[#events + 1] = entity.def.enter_event
      if entity.def.consumed_on_enter then
        consumed[#consumed + 1] = entity
      end
    elseif entity.trail and entity.trail[cell_id] and not entity.trail_consumed[cell_id] then
      entity.trail_consumed[cell_id] = true
      events[#events + 1] = entity.def.trail_event
    end
  end
  for _, entity in ipairs(consumed) do
    self:remove(entity)
  end
  return events
end

function Entities:draw(layout)
  -- Trails underneath, each tinted with its owner's hue.
  for _, entity in ipairs(self.list) do
    if entity.trail then
      local color = entity.def.color
      love.graphics.setColor(color[1], color[2], color[3], 0.25)
      for cell_id in pairs(layout.visible_cells or entity.trail) do
        local cell = self.cells[cell_id]
        if entity.trail[cell_id] and cell and cell_id ~= entity.cell then
          love.graphics.rectangle("fill",
            layout.x + (cell.column - 1) * layout.tile_width,
            layout.y + (cell.row - 1) * layout.tile_height,
            layout.tile_width - (layout.tile_gap or 0), layout.tile_height - (layout.tile_gap or 0))
          if entity.type == "fire" and self.fire_system then
            self:draw_fire(layout,
              layout.x + (cell.column - 0.5) * layout.tile_width,
              layout.y + (cell.row - 0.5) * layout.tile_height, true)
            love.graphics.setColor(color[1], color[2], color[3], 0.25)
          end
        end
      end
    end
  end

  for _, entity in ipairs(self.list) do
    local cell = self.cells[entity.cell]
    if cell and (not layout.visible_cells or layout.visible_cells[entity.cell]) then
      local color = entity.def.color
      local x = layout.x + (cell.column - 0.5) * layout.tile_width
      local y = layout.y + (cell.row - 0.5) * layout.tile_height
      local sprite = self.sprites[entity.type]
      if entity.type == "fire" and self.fire_system then
        self:draw_fire(layout, x, y, false)
      elseif sprite then
        local row = entity.type == "mouse" and FACING_ROWS[entity.facing] or 1
        local frame = math.floor(self.animation_elapsed / FRAME_INTERVAL) % sprite.frames + 1
        local scale = math.min(layout.tile_width, layout.tile_height) / sprite.tile_size
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(sprite.image, sprite.quads[row][frame], x, y, 0,
          scale, scale, sprite.tile_size / 2, sprite.tile_size / 2)
      else
        local radius = math.min(layout.tile_width, layout.tile_height) * 0.28
        love.graphics.setColor(color[1], color[2], color[3], 1)
        love.graphics.circle("fill", x, y, radius)
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.circle("line", x, y, radius)
        love.graphics.print(entity.def.mark, x - 4, y - 8)
      end
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
end

function Entities:draw_fire(layout, x, y, trail)
  local scale = math.min(layout.tile_width, layout.tile_height) / self.sprites.fire.tile_size
  if trail then scale = scale * 0.55 end
  love.graphics.setColor(1, 1, 1, trail and 0.45 or 1)
  love.graphics.draw(self.fire_system, x, y, 0, scale, scale)
end

return Entities
