-- Shader management: load GLSL programs, manage uniforms, and apply
-- composited effects during transitions.
local Shaders = {}
Shaders.__index = Shaders

function Shaders.load(path)
  local ok, shader = pcall(function()
    local source, err = love.filesystem.read(path)
    assert(source, "Unable to read shader " .. path .. ": " .. tostring(err))
    return love.graphics.newShader(source)
  end)
  if ok and shader then
    return shader
  end
  local err = "Unable to compile shader " .. path .. ": " .. tostring(shader)
  print(err)
  return nil, err
end

function Shaders.new()
  local self = setmetatable({}, Shaders)
  self.programs = {}
  
  -- Load available shaders with fallback on load errors.
  self.programs.blur = Shaders.load("Shaders/blur.fs.glsl")
  local wave, wave_error = Shaders.load("Shaders/wave.fs.glsl")
  self.programs.wave = assert(wave, wave_error)
  local shift, shift_error = Shaders.load("Shaders/shift.fs.glsl")
  self.programs.shift = assert(shift, shift_error)
  self.programs.pixelate = Shaders.load("Shaders/pixelate.fs.glsl")
  local background, background_error = Shaders.load("Shaders/background.fs.glsl")
  self.programs.background = assert(background, background_error)
  
  -- Current active shader and uniforms.
  self.active = nil
  self.uniforms = {}
  return self
end

function Shaders:set_active(name)
  if self.programs[name] then
    self.active = name
    return true
  end
  return false
end

function Shaders:update_uniforms(dt, transition)
  if not self.active or not self.programs[self.active] then
    return
  end
  local shader = self.programs[self.active]
  
  -- Keep track of phase for wave/parallax effects.
  self.uniforms.phase = (self.uniforms.phase or 0) + dt * 2.5
  self.uniforms.intensity = transition or 0.5
  
  -- Set uniform values on the shader.
  if shader:hasUniform("phase") then
    shader:send("phase", self.uniforms.phase)
  end
  if shader:hasUniform("intensity") then
    shader:send("intensity", self.uniforms.intensity)
  end
end

-- Render the game scene to a canvas, then apply the active shader effect
-- and draw the result to the screen.
function Shaders:composite_with_effect(width, height, render_fn, transition)
  local shader = transition and self.programs.shift or self.programs[self.active]
  if not shader then
    -- No effect: just render normally.
    render_fn()
    return
  end
  
  width, height = math.ceil(width), math.ceil(height)
  if not self.canvas or self.canvas:getWidth() ~= width or self.canvas:getHeight() ~= height then
    self.canvas = love.graphics.newCanvas(width, height)
  end
  local canvas = self.canvas
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  love.graphics.clear(0, 0, 0, 0)
  love.graphics.setShader()
  render_fn()
  love.graphics.pop()
  love.graphics.push("all")
  -- Draw the canvas with the shader applied.
  love.graphics.setShader(shader)
  if transition then
    shader:send("transition_progress", transition.progress)
    shader:send("origin", transition.origin)
    shader:send("shift_direction", transition.direction)
    shader:send("aspect_ratio", width / height)
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  love.graphics.draw(canvas, 0, 0)
  love.graphics.pop()
end

return Shaders
