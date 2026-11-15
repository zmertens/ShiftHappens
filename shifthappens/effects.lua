-- Visual/text feedback: particle bursts for collect/hazard events and
-- floating commentary lines (sourced from init.json) tied to game events.
local Effects = {}
Effects.__index = Effects
local AURA_FRAME_SIZE = 192
local AURA_LIFETIME = 30 / 24
local AURA_BOOK_CAP = 10
local FIRE_BASE_RATE = 2
local FIRE_MAX_RATE = 28

local EVENT_COMMENTS = {
  snake_bite = {"that's a nope rope,", "snaek!"},
  snake_constricts = {"snaek!", "that's a nope rope,"},
  book_collected = {"found a good book"},
  cheese_collected = {"nice, cheese"},
  mouse_found = {"give a mouse a cookie..."},
  shift_up = {"shift happens"},
  shift_down = {"shift happens"},
  path_step = {"keep going!"},
}

function Effects.new(particle_images, fire_sprite)
  local self = setmetatable({}, Effects)
  self.images = particle_images or {}
  self.systems = {}
  self.texts = {}
  self.shake_amount = 0
  self.flash_alpha, self.flash_color = 0, {1, 1, 1}
  self.image_quads = {}
  for _, image in ipairs(self.images) do
    local width, height = image:getDimensions()
    if width == 960 and height == 1152 then
      local quads = {}
      for row = 0, 5 do
        for column = 0, 4 do
          quads[#quads + 1] = love.graphics.newQuad(
            column * AURA_FRAME_SIZE, row * AURA_FRAME_SIZE,
            AURA_FRAME_SIZE, AURA_FRAME_SIZE, width, height)
        end
      end
      self.image_quads[image] = quads
      if not self.aura then
        local aura = love.graphics.newParticleSystem(image, 32)
        aura:setQuads(unpack(quads))
        aura:setOffset(AURA_FRAME_SIZE / 2, AURA_FRAME_SIZE / 2)
        aura:setParticleLifetime(AURA_LIFETIME)
        aura:setEmissionArea("uniform", 2, 2)
        aura:setSpeed(1, 3)
        aura:setSpread(math.pi * 2)
        aura:setSizes(0.22, 0.28)
        self.aura = aura
        self:set_aura_books(0)
        aura:emit(1)
      end
    end
  end
  if fire_sprite then
    local fire = love.graphics.newParticleSystem(fire_sprite.image, 64)
    fire:setQuads(unpack(fire_sprite.quads[1]))
    fire:setOffset(fire_sprite.tile_size / 2, fire_sprite.tile_size / 2)
    fire:setParticleLifetime(0.35, 0.9)
    fire:setEmissionArea("uniform", 3, 3)
    fire:setDirection(-math.pi / 2)
    fire:setSpread(math.pi * 2)
    fire:setSpeed(4, 12)
    fire:setLinearDamping(1, 3)
    fire:setSizes(0.12, 0.2, 0.05)
    self.fire_swarm = fire
    self:set_fire_points(0, 1)
  end
  return self
end

function Effects:set_aura_books(books)
  if not self.aura then return end
  local intensity = math.min(AURA_BOOK_CAP, math.max(0, books)) / AURA_BOOK_CAP
  self.aura:setEmissionRate(0.8 + 3.2 * intensity)
  local alpha = 0.12 + 0.43 * intensity
  self.aura:setColors(1, 1, 1, alpha, 1, 1, 1, alpha, 1, 1, 1, 0)
end

function Effects:set_fire_points(points, target)
  if not self.fire_swarm then return end
  local intensity = math.min(1, math.max(0, points or 0) / math.max(1, target or 1))
  self.fire_swarm:setEmissionRate(FIRE_BASE_RATE + (FIRE_MAX_RATE - FIRE_BASE_RATE) * intensity)
  local alpha = 0.25 + 0.75 * intensity
  self.fire_swarm:setColors(1, 1, 1, alpha, 1, 0.8, 0.35, alpha, 1, 0.2, 0.05, 0)
end

function Effects:position_fire(x, y, reset)
  if not self.fire_swarm then return end
  if reset then
    self.fire_swarm:reset()
    self.fire_swarm:setPosition(x, y)
    self.fire_swarm:emit(1)
  else
    self.fire_swarm:moveTo(x, y)
  end
end

function Effects:burst(x, y, color)
  if #self.images == 0 then
    return
  end
  local image = self.images[math.random(#self.images)]
  local system = love.graphics.newParticleSystem(image, 24)
  local quads = self.image_quads[image]
  if quads then
    system:setQuads(unpack(quads))
    system:setOffset(AURA_FRAME_SIZE / 2, AURA_FRAME_SIZE / 2)
  end
  system:setParticleLifetime(0.3, 0.8)
  system:setSpeed(40, 140)
  system:setSpread(math.pi * 2)
  local scale = quads and 32 / AURA_FRAME_SIZE or 1
  system:setSizes(0.35 * scale, 0.05 * scale)
  system:setColors(color[1], color[2], color[3], 1, color[1], color[2], color[3], 0)
  system:emit(24)
  self.systems[#self.systems + 1] = {system = system, x = x, y = y, ttl = 1.0}
end

function Effects:comment(event, x, y)
  local lines = EVENT_COMMENTS[event]
  if not lines then
    return
  end
  -- Path steps are frequent; only comment on them occasionally.
  if event == "path_step" and math.random() > 0.08 then
    return
  end
  self.texts[#self.texts + 1] = {
    text = lines[math.random(#lines)],
    x = x,
    y = y,
    ttl = 1.6,
    duration = 1.6,
  }
end

-- Floating score number that pops in larger, then settles and fades.
function Effects:number(text, x, y, color, scale)
  self.texts[#self.texts + 1] = {
    text = text, x = x, y = y, ttl = 1.1, duration = 1.1,
    color = color, scale = scale or 1, pop = true,
  }
end

function Effects:shake(amount)
  self.shake_amount = math.max(self.shake_amount, amount)
end

function Effects:flash(alpha, color)
  self.flash_alpha = math.max(self.flash_alpha, alpha)
  self.flash_color = color or {1, 1, 1}
end

function Effects:shake_offset()
  if self.shake_amount < 0.1 then return 0, 0 end
  return (math.random() * 2 - 1) * self.shake_amount, (math.random() * 2 - 1) * self.shake_amount
end

function Effects:draw_flash(width, height)
  if self.flash_alpha <= 0.01 then return end
  love.graphics.push("all")
  love.graphics.setColor(self.flash_color[1], self.flash_color[2], self.flash_color[3], self.flash_alpha * 0.5)
  love.graphics.rectangle("fill", 0, 0, width, height)
  love.graphics.pop()
end

function Effects:update(dt, books, points, target)
  self.shake_amount = self.shake_amount * math.max(0, 1 - 10 * dt)
  self.flash_alpha = math.max(0, self.flash_alpha - 2.5 * dt)
  if self.aura then
    self:set_aura_books(books or 0)
    self.aura:update(dt)
  end
  if self.fire_swarm then
    self:set_fire_points(points, target)
    self.fire_swarm:update(dt)
  end
  for index = #self.systems, 1, -1 do
    local entry = self.systems[index]
    entry.system:update(dt)
    entry.ttl = entry.ttl - dt
    if entry.ttl <= 0 then
      table.remove(self.systems, index)
    end
  end
  for index = #self.texts, 1, -1 do
    local entry = self.texts[index]
    entry.ttl = entry.ttl - dt
    entry.y = entry.y - 24 * dt
    if entry.ttl <= 0 then
      table.remove(self.texts, index)
    end
  end
end

function Effects:draw_aura(x, y, tile_size)
  if not self.aura then return end
  love.graphics.push("all")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("add", "alphamultiply")
  local scale = tile_size / 32
  love.graphics.draw(self.aura, x, y, 0, scale, scale)
  love.graphics.pop()
end

function Effects:draw_fire_swarm(x, y, tile_size)
  if not self.fire_swarm then return end
  love.graphics.push("all")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("add", "alphamultiply")
  local scale = tile_size / 32
  love.graphics.draw(self.fire_swarm, x, y, 0, scale, scale)
  love.graphics.pop()
end

function Effects:draw()
  for _, entry in ipairs(self.systems) do
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(entry.system, entry.x, entry.y)
  end
  for _, entry in ipairs(self.texts) do
    local alpha = math.min(1, entry.ttl / entry.duration * 2)
    local scale = entry.scale or 1
    if entry.pop then
      local age = entry.duration - entry.ttl
      scale = scale * (1 + 0.6 * math.max(0, 1 - age / 0.15))
    end
    local color = entry.color or {1, 1, 1}
    love.graphics.setColor(0, 0, 0, alpha * 0.7)
    love.graphics.print(entry.text, entry.x + 1, entry.y + 1, 0, scale, scale)
    love.graphics.setColor(color[1], color[2], color[3], alpha)
    love.graphics.print(entry.text, entry.x, entry.y, 0, scale, scale)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

return Effects
