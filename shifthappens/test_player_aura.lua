return function(suite, game)
  local Effects = require("effects")
  local effects = Effects.new(game.particle_images)
  local aura = effects.aura
  suite:assert_true(aura ~= nil, "Green sheet creates a player aura particle system")
  local quads = aura:getQuads()
  suite:assert_equal(#quads, 30, "Aura animates all thirty sheet frames")
  for index, quad in ipairs(quads) do
    local x, y, width, height = quad:getViewport()
    suite:assert_true(x == (index - 1) % 5 * 192 and y == math.floor((index - 1) / 5) * 192
        and width == 192 and height == 192,
      "Aura frame " .. index .. " uses horizontal row order")
  end
  local base_rate = aura:getEmissionRate()
  local base_color = aura:getColors()
  suite:assert_true(base_rate > 0 and base_color[4] > 0 and aura:getCount() > 0,
    "Zero books provides a faint aura immediately")
  effects:set_aura_books(5)
  local middle_rate = aura:getEmissionRate()
  local middle_color = aura:getColors()
  effects:set_aura_books(10)
  local cap_rate = aura:getEmissionRate()
  local cap_color = aura:getColors()
  suite:assert_true(base_rate < middle_rate and middle_rate < cap_rate,
    "Aura particle density increases with books")
  suite:assert_true(base_color[4] < middle_color[4] and middle_color[4] < cap_color[4],
    "Aura brightness increases with books")
  effects:set_aura_books(1000)
  local over_cap_color = aura:getColors()
  suite:assert_true(aura:getEmissionRate() == cap_rate and over_cap_color[4] == cap_color[4],
    "Aura visuals stop increasing after ten books")

  local canvas = love.graphics.newCanvas(96, 96)
  local function render()
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    love.graphics.setBlendMode("alpha")
    effects:draw_aura(48, 48, 32)
    suite:assert_equal(love.graphics.getBlendMode(), "alpha", "Aura restores the caller's blend mode")
    love.graphics.pop()
    return canvas:newImageData()
  end
  aura:setSpeed(0)
  aura:setEmissionArea("uniform", 0, 0)
  aura:reset()
  aura:emit(1)
  effects:update(0.1, 0)
  local faint_pixels = render()
  effects:set_aura_books(10)
  effects:update(0.001, 10)
  local bright_pixels = render()
  local faint_green, bright_green = 0, 0
  for y = 0, 95 do
    for x = 0, 95 do
      local _, faint = faint_pixels:getPixel(x, y)
      local _, bright = bright_pixels:getPixel(x, y)
      faint_green, bright_green = faint_green + faint, bright_green + bright
    end
  end
  suite:assert_true(faint_green > 0 and bright_green > faint_green,
    "Actual aura pixels are visible at zero books and brighter at ten")
  effects:update(0.2, 10)
  suite:assert_true(render():getString() ~= bright_pixels:getString(),
    "Aura animation changes actual rendered pixels")
  effects:burst(0, 0, {1, 1, 1})
  suite:assert_equal(#effects.systems[1].system:getQuads(), 30,
    "Existing bursts use sheet frames rather than the entire atlas")

  game:start_level(3)
  game.jump_elapsed = 0.25
  local body = game.physics.bodies.player
  body.column, body.row = body.column + 0.2, body.row + 0.1
  game:update_camera()
  local layout = game:get_layout()
  local player = game.cells[game.player_cell]
  local offset_x, offset_y = game.physics:offset("player", layout.tile_width, layout.tile_height)
  local original_draw = love.graphics.draw
  local aura_draw, player_draw
  love.graphics.draw = function(drawable, ...)
    if drawable == game.effects.aura then
      aura_draw = {...}
      suite:assert_equal(player_draw, nil, "Aura draws behind the player sprite")
    elseif drawable == game.player_image then
      player_draw = {...}
    end
    return original_draw(drawable, ...)
  end
  game:draw()
  love.graphics.draw = original_draw
  suite:assert_true(aura_draw[1] == layout.x + (player.column - 0.5) * layout.tile_width + offset_x
      and aura_draw[2] == layout.y + (player.row - 0.5) * layout.tile_height + offset_y
        - game:jump_height(layout.tile_height),
    "Aura follows the player's camera-relative physics and jump position")
  local persistent_aura = game.effects.aura
  effects = game.effects
  local before_pause_pixels = render():getString()
  local before_pause = persistent_aura:getCount()
  game:open_menu()
  game:update(5)
  suite:assert_equal(persistent_aura:getCount(), before_pause, "Pause freezes aura particles")
  suite:assert_equal(render():getString(), before_pause_pixels, "Pause freezes actual aura animation pixels")
  game:resume_game()
  game:start_level(4)
  suite:assert_true(game.effects.aura == persistent_aura, "Level changes preserve the cached aura system")
  game:recover_from_loss()
  suite:assert_true(game.effects.aura == persistent_aura, "Loss recovery preserves the cached aura system")
end
