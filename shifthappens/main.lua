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
  game:update(dt)
end

function love.draw()
  game:draw()
end

function love.keypressed(key)
  game:keypressed(key)
end

function love.gamepadpressed(_, button)
  game:gamepadpressed(button)
end

function love.gamepadaxis(_, axis, value)
  game:gamepadaxis(axis, value)
end

function love.mousepressed(x, y, button)
  game:mousepressed(x, y, button)
end

function love.mousemoved(x, y)
  game:mousemoved(x, y)
end

function love.mousereleased(_, _, button)
  game:mousereleased(button)
end

function love.wheelmoved(dx, dy)
  game:wheelmoved(dx, dy)
end

function love.touchpressed(id, x, y)
  game:touchpressed(id, x, y)
end

function love.touchmoved(id, x, y)
  game:touchmoved(id, x, y)
end

function love.touchreleased(id)
  game:touchreleased(id)
end

function love.quit()
  if game then game:quit() end
end

function love.resize()
  if game then
    love.graphics.setFont(game.font)
    game:update_camera()
  end
end
