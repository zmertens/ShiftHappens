local Level = require("level")

local Background = {}
Background.__index = Background

local TEXTURE_SIZE = 512

function Background.new(seed)
  local level, err = Level.generate(#Level.SHIFTS, seed)
  assert(level, err or "Background maze generation failed")
  local self = setmetatable({
    seed = level.seed,
    texture = love.graphics.newCanvas(TEXTURE_SIZE, TEXTURE_SIZE),
    camera = {0, 0},
  }, Background)
  self.texture:setFilter("linear", "linear")
  local tile = TEXTURE_SIZE / level.columns
  local max_distance = 1
  for _, distance in ipairs(level.distances) do
    max_distance = math.max(max_distance, distance)
  end

  love.graphics.push("all")
  love.graphics.setCanvas(self.texture)
  love.graphics.setShader()
  love.graphics.origin()
  love.graphics.clear(0.015, 0.025, 0.055, 1)
  love.graphics.setBlendMode("alpha")
  love.graphics.setLineStyle("smooth")
  for _, cell in pairs(level.cells) do
    local x, y = (cell.column - 0.5) * tile, (cell.row - 0.5) * tile
    local depth = cell.distance / max_distance
    love.graphics.setColor(0.025 + depth * 0.025, 0.04 + depth * 0.025, 0.085 + depth * 0.03, 1)
    love.graphics.rectangle("fill", x - tile * 0.45, y - tile * 0.45, tile * 0.9, tile * 0.9)
    for _, direction in ipairs({"right", "down"}) do
      local neighbor = cell.links[direction]
      if neighbor ~= nil then
        local target = level.cells[neighbor]
        local end_x, end_y = (target.column - 0.5) * tile, (target.row - 0.5) * tile
        love.graphics.setLineWidth(6)
        love.graphics.setColor(0.05, 0.3, 0.4, 0.25)
        love.graphics.line(x, y, end_x, end_y)
        love.graphics.setLineWidth(1.5)
        love.graphics.setColor(0.15 + depth * 0.35, 0.4 + depth * 0.15, 0.65 - depth * 0.3, 0.65)
        love.graphics.line(x, y, end_x, end_y)
      end
    end
    love.graphics.setColor(0.3 + depth * 0.3, 0.6, 0.75 - depth * 0.3, 0.7)
    love.graphics.circle("fill", x, y, 1.5)
  end
  love.graphics.pop()
  return self
end

function Background:update(dt, x, y)
  local blend = 1 - math.exp(-dt * 3)
  self.camera[1] = self.camera[1] + (x - self.camera[1]) * blend
  self.camera[2] = self.camera[2] + (y - self.camera[2]) * blend
end

function Background:draw(shader, width, height)
  love.graphics.push("all")
  love.graphics.setShader(shader)
  shader:send("camera_offset", self.camera)
  shader:send("aspect_ratio", width / height)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(self.texture, 0, 0, 0, width / TEXTURE_SIZE, height / TEXTURE_SIZE)
  love.graphics.pop()
end

return Background
