local Game = require("game")
local game

function love.load(args)
  if args[1] == "--test" then
    require("test_game")
    return
  end
  game = Game.new()
end

function love.update(dt) game:update(dt) end

function love.draw() game:draw() end

function love.keypressed(key) game:keypressed(key) end

function love.gamepadpressed(_, button) game:gamepadpressed(button) end

function love.wheelmoved(dx, dy) game:wheelmoved(dx, dy) end

function love.mousepressed(x, y, button, istouch) game:mousepressed(x, y, button, istouch) end

function love.mousemoved(x, y, dx, dy, istouch) game:mousemoved(x, y, dx, dy, istouch) end

function love.mousereleased(_, _, button, istouch) game:mousereleased(button, istouch) end

function love.touchpressed(id, x, y) game:touchpressed(id, x, y) end

function love.touchmoved(id, x, y) game:touchmoved(id, x, y) end

function love.touchreleased(id) game:touchreleased(id) end

function love.resize()
  if game then game:update_layout() end
end
