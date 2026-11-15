return function(suite, game)
  local Effects = require("effects")
  local effects = Effects.new(game.particle_images, game.entity_sprites.fire)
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

  local fire = effects.fire_swarm
  suite:assert_true(fire ~= nil, "Fire atlas creates a player fire swarm")
  suite:assert_equal(#fire:getQuads(), 9, "Fire swarm animates all nine atlas frames")
  effects:set_fire_points(0, 100)
  local faint_fire_rate = fire:getEmissionRate()
  local faint_fire_color = fire:getColors()
  effects:set_fire_points(50, 100)
  local middle_fire_rate = fire:getEmissionRate()
  local middle_fire_color = fire:getColors()
  effects:set_fire_points(100, 100)
  local max_fire_rate = fire:getEmissionRate()
  local max_fire_color = fire:getColors()
  suite:assert_true(faint_fire_rate < middle_fire_rate and middle_fire_rate < max_fire_rate,
    "Fire swarm density increases with current points")
  suite:assert_true(faint_fire_color[4] < middle_fire_color[4] and middle_fire_color[4] < max_fire_color[4],
    "Fire swarm brightness increases with current points")
  effects:set_fire_points(1000, 100)
  local capped_fire_color = fire:getColors()
  suite:assert_true(fire:getEmissionRate() == max_fire_rate and capped_fire_color[4] == max_fire_color[4],
    "Fire swarm intensity caps at the current run target")

  local fire_canvas = love.graphics.newCanvas(192, 96)
  local function render_fire()
    love.graphics.push("all")
    love.graphics.setCanvas(fire_canvas)
    love.graphics.clear(0, 0, 0, 0)
    effects:draw_fire_swarm(0, 0, 32)
    love.graphics.pop()
    return fire_canvas:newImageData()
  end
  fire:setSpeed(0)
  fire:setEmissionArea("uniform", 0, 0)
  effects:position_fire(32, 48, true)
  local old_fire = render_fire():getString()
  effects:position_fire(128, 48)
  suite:assert_equal(render_fire():getString(), old_fire,
    "Moving the fire emitter leaves existing particles in world space")
  effects:position_fire(128, 48, true)
  local reset_fire = render_fire():getString()
  suite:assert_true(reset_fire ~= old_fire and fire:getCount() == 1,
    "Resetting the trail removes old particles and emits at the new position")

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
  local aura_draw, player_draw, fire_draw
  love.graphics.draw = function(drawable, ...)
    if drawable == game.effects.aura then
      aura_draw = {...}
      suite:assert_equal(player_draw, nil, "Aura draws behind the player sprite")
    elseif drawable == game.player_image then
      player_draw = {...}
    elseif drawable == game.effects.fire_swarm then
      fire_draw = {...}
      suite:assert_equal(player_draw, nil, "Fire trail draws behind the player sprite")
    end
    return original_draw(drawable, ...)
  end
  game:draw()
  love.graphics.draw = original_draw
  suite:assert_true(aura_draw[1] == layout.x + (player.column - 0.5) * layout.tile_width + offset_x
      and aura_draw[2] == layout.y + (player.row - 0.5) * layout.tile_height + offset_y
        - game:jump_height(layout.tile_height),
    "Aura follows the player's camera-relative physics and jump position")
  suite:assert_true(fire_draw[1] == layout.x + layout.tile_width / 2
      and fire_draw[2] == layout.y + layout.tile_height / 2,
    "Fire trail is drawn in camera-relative world coordinates")
  for direction, delta in pairs({up = {0, -1}, down = {0, 1}, left = {-1, 0}, right = {1, 0}}) do
    game.facing = direction
    game:position_fire()
    local x, y = game.effects.fire_swarm:getPosition()
    suite:assert_true(math.abs(x - (body.column - 1 - delta[1] * 0.85) * 32) < 0.001
        and math.abs(y - ((body.row - 1 - delta[2] * 0.85) * 32 - game:jump_height(32))) < 0.001,
      "Fire emits behind the player facing " .. direction .. " while jumping")
  end
  for _, angle in ipairs({math.pi / 4, math.pi / 2}) do
    game.rotation_angle = angle
    game:position_fire()
    local fire_x, fire_y = game.effects.fire_swarm:getPosition()
    local direction = ({up = {0, -1}, down = {0, 1}, left = {-1, 0}, right = {1, 0}})[game.facing]
    suite:assert_true(math.abs(fire_x - ((body.column - 1 - direction[1] * 0.85) * 32
          - math.sin(angle) * game:jump_height(32))) < 0.001
        and math.abs(fire_y - ((body.row - 1 - direction[2] * 0.85) * 32
          - math.cos(angle) * game:jump_height(32))) < 0.001,
      "Fire emission follows the screen-up hop as the view rotates")
    local screen_dx, screen_dy
    love.graphics.draw = function(drawable, ...)
      if drawable == game.effects.aura then
        local x, y = ...
        local base_x, base_y = love.graphics.transformPoint(
          layout.x + (player.column - 0.5) * layout.tile_width + offset_x,
          layout.y + (player.row - 0.5) * layout.tile_height + offset_y)
        local hop_x, hop_y = love.graphics.transformPoint(x, y)
        screen_dx, screen_dy = hop_x - base_x, hop_y - base_y
      end
      return original_draw(drawable, ...)
    end
    game:draw()
    love.graphics.draw = original_draw
    suite:assert_true(math.abs(screen_dx) < 0.001
        and math.abs(screen_dy + game:jump_height(layout.tile_height)) < 0.001,
      "The visual hop stays screen-up while the view rotates")
  end
  game.rotation_angle = 0
  local persistent_aura = game.effects.aura
  local persistent_fire = game.effects.fire_swarm
  effects = game.effects
  local before_pause_pixels = render():getString()
  local before_pause = persistent_aura:getCount()
  local fire_before_pause = persistent_fire:getCount()
  game:open_menu()
  game:update(5)
  suite:assert_equal(persistent_aura:getCount(), before_pause, "Pause freezes aura particles")
  suite:assert_equal(persistent_fire:getCount(), fire_before_pause, "Pause freezes fire swarm particles")
  suite:assert_equal(render():getString(), before_pause_pixels, "Pause freezes actual aura animation pixels")
  game:resume_game()
  game:start_level(4)
  suite:assert_true(game.effects.aura == persistent_aura, "Level changes preserve the cached aura system")
  suite:assert_true(game.effects.fire_swarm == persistent_fire, "Level changes preserve the fire swarm")
  suite:assert_equal(persistent_fire:getCount(), 1, "Level changes clear the old fire trail")
  persistent_fire:emit(10)
  game:teleport_to_checkpoint(false)
  suite:assert_equal(persistent_fire:getCount(), 1, "Checkpoint teleports clear the old fire trail")
  game:award_points("snake_constricts", -game.score)
  game:check_outcome()
  game:recover_from_loss()
  game:update(1.2)
  suite:assert_true(game.effects.aura == persistent_aura, "Loss recovery preserves the cached aura system")
  suite:assert_true(game.effects.fire_swarm == persistent_fire, "Loss recovery preserves the fire swarm")
end
