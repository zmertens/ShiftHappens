local Game = require("game")
local game

function love.load(args)
  if args[1] == "--test" then
    require("test_game")
    return
  end
  game = Game.new()
end

function love.update(dt)
  if game then game:update(dt) end
end

function love.draw()
  if game then game:draw() end
end

function love.keypressed(key)
  if game then game:keypressed(key) end
end

function love.gamepadpressed(_, button)
  if game then game:gamepadpressed(button) end
end

function love.wheelmoved(dx, dy)
  if game then game:wheelmoved(dx, dy) end
end

function love.mousepressed(x, y, button, istouch)
  if game then game:mousepressed(x, y, button, istouch) end
end

function love.mousemoved(x, y, dx, dy, istouch)
  if game then game:mousemoved(x, y, dx, dy, istouch) end
end

function love.mousereleased(_, _, button, istouch)
  if game then game:mousereleased(button, istouch) end
end

function love.touchpressed(id, x, y)
  if game then game:touchpressed(id, x, y) end
end

function love.touchmoved(id, x, y)
  if game then game:touchmoved(id, x, y) end
end

function love.touchreleased(id)
  if game then game:touchreleased(id) end
end

function love.resize()
  if game then game:update_layout() end
end
