-- Lightweight feedback: confetti-style sparkles, floating text, screen shake and flash.
local Effects = {}
Effects.__index = Effects

local MAX_PARTICLES = 400

function Effects.new()
  return setmetatable({
    particles = {},
    texts = {},
    shake_amount = 0,
    flash_alpha = 0,
    flash_color = { 1, 1, 1 }
  }, Effects)
end

function Effects:burst(x, y, color, count, speed)
  for _ = 1, count do
    if #self.particles >= MAX_PARTICLES then return end
    local angle, velocity = math.random() * math.pi * 2, (0.4 + math.random() * 0.6) * (speed or 90)
    self.particles[#self.particles + 1] = {
      x = x,
      y = y,
      vx = math.cos(angle) * velocity,
      vy = math.sin(angle) * velocity - 30,
      life = 0.6 + math.random() * 0.5,
      age = 0,
      size = 2 + math.random() * 3,
      color = color,
    }
  end
end

function Effects:flame_burst(x, y, width, intensity)
  local count = 12 + math.floor(18 * intensity)
  for _ = 1, count do
    if #self.particles >= MAX_PARTICLES then return end
    local heat = math.random()
    self.particles[#self.particles + 1] = {
      x = x - math.random() * width,
      y = y + math.random() * 8,
      vx = (math.random() * 2 - 1) * 24,
      vy = -(55 + math.random() * 95),
      gravity = -18,
      life = 0.35 + math.random() * 0.55,
      age = 0,
      size = 2 + math.random() * 4,
      color = { 1, 0.2 + heat * 0.65, 0.04 },
    }
  end
end

function Effects:text(text, x, y, color)
  self.texts[#self.texts + 1] = { text = text, x = x, y = y, age = 0, life = 1.3, color = color or { 1, 1, 1 } }
end

function Effects:shake(amount)
  self.shake_amount = math.max(self.shake_amount, amount)
end

function Effects:flash(alpha, color)
  self.flash_alpha = math.max(self.flash_alpha, alpha)
  self.flash_color = color or { 1, 1, 1 }
end

function Effects:shake_offset()
  if self.shake_amount < 0.1 then return 0, 0 end
  return (math.random() * 2 - 1) * self.shake_amount, (math.random() * 2 - 1) * self.shake_amount
end

function Effects:update(dt)
  self.shake_amount = self.shake_amount * math.max(0, 1 - 10 * dt)
  self.flash_alpha = math.max(0, self.flash_alpha - 2 * dt)
  for index = #self.particles, 1, -1 do
    local p = self.particles[index]
    p.age = p.age + dt
    p.vy = p.vy + (p.gravity or 160) * dt
    p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
    if p.age >= p.life then table.remove(self.particles, index) end
  end
  for index = #self.texts, 1, -1 do
    local entry = self.texts[index]
    entry.age = entry.age + dt
    entry.y = entry.y - 26 * dt
    if entry.age >= entry.life then table.remove(self.texts, index) end
  end
end

function Effects:draw()
  for _, p in ipairs(self.particles) do
    local alpha = 1 - p.age / p.life
    love.graphics.setColor(p.color[1], p.color[2], p.color[3], alpha)
    love.graphics.circle("fill", p.x, p.y, p.size * (0.4 + 0.6 * alpha))
  end
  for _, entry in ipairs(self.texts) do
    local alpha = math.min(1, (entry.life - entry.age) * 2)
    -- Pops in slightly larger, then settles.
    local scale = 1 + 0.5 * math.max(0, 1 - entry.age / 0.2)
    love.graphics.setColor(0.25, 0.15, 0.2, alpha * 0.6)
    love.graphics.print(entry.text, entry.x + 1, entry.y + 1, 0, scale, scale)
    love.graphics.setColor(entry.color[1], entry.color[2], entry.color[3], alpha)
    love.graphics.print(entry.text, entry.x, entry.y, 0, scale, scale)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

function Effects:draw_flash(width, height)
  if self.flash_alpha <= 0.01 then return end
  love.graphics.setColor(self.flash_color[1], self.flash_color[2], self.flash_color[3], self.flash_alpha * 0.5)
  love.graphics.rectangle("fill", 0, 0, width, height)
  love.graphics.setColor(1, 1, 1, 1)
end

return Effects
