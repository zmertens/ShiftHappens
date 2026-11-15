local json = require("json")
local Grader = require("grader")
local Scoring = require("scoring")
local Level = require("level")
local Entities = require("entities")
local Effects = require("effects")
local Shaders = require("shaders")
local Physics = require("physics")
local Background = require("background")
local World = require("world")
local maze = require("maze")
local Run = require("run")
local Guide = require("guide")
local UI = require("game_ui")

local Game = {}
Game.__index = Game
-- Score history storage; nil uses love.filesystem. Tests inject an in-memory table.
Game.scores_filesystem = nil

local DIRECTIONS = {
  up = {row = -1, column = 0},
  down = {row = 1, column = 0},
  left = {row = 0, column = -1},
  right = {row = 0, column = 1},
}

-- Player sprite sheets are 3 columns x 4 rows; each row faces one direction.
local FACING_ROWS = {down = 0, left = 1, right = 2, up = 3}

local SCORE_EVENT_POINTS = {
  book_collected = 50,
  cheese_collected = 25,
  mouse_found = 10,
  snake_bite = -10,
  snake_constricts = -25,
  win = 500,
}

local HAZARD_EVENTS = {snake_bite = true, snake_constricts = true}
local JUMP_DURATION = 0.35
local ROTATION_SPEED = 8
local ABILITY_COOLDOWN = 60
local POWER_DURATION = 15
local COMBO_WINDOW = 3
local ABILITY_NAMES = {shield = "Shield", speed = "Speed", surge = "Surge (2x points)"}
local BOOK_SIZE = 16
local BOOST_MULTIPLIER = 1.5
local LEVEL_TRANSITION_DURATION = 1.2

-- Map init.json atlas indices (row-major, 0-based) to abilities, sorted for stable picks.
local function load_book_abilities(config, image)
  local columns = math.floor(image:getWidth() / BOOK_SIZE)
  local rows = math.floor(image:getHeight() / BOOK_SIZE)
  local books = {}
  for key, ability in pairs(config.book_abilities or {}) do
    local index = tonumber(key)
    assert(index and index >= 0 and index < columns * rows and index == math.floor(index),
      "book_abilities has an invalid atlas index: " .. tostring(key))
    assert(ABILITY_NAMES[ability], "book_abilities has an unknown ability: " .. tostring(ability))
    books[#books + 1] = {index = index, ability = ability,
      quad = love.graphics.newQuad((index % columns) * BOOK_SIZE, math.floor(index / columns) * BOOK_SIZE,
        BOOK_SIZE, BOOK_SIZE, image:getDimensions())}
  end
  table.sort(books, function(a, b) return a.index < b.index end)
  if #books == 0 then
    books[1] = {index = 0, ability = "shield", quad = love.graphics.newQuad(0, 0, BOOK_SIZE, BOOK_SIZE, image:getDimensions())}
  end
  return books
end

local function read_config()
  local contents, err = love.filesystem.read("init.json")
  assert(contents, "Unable to read init.json: " .. tostring(err))
  local config = json.decode(contents)
  assert(config.show_tile_walls == nil or type(config.show_tile_walls) == "boolean",
    "show_tile_walls must be a boolean")
  assert(config.platform_movement == nil or type(config.platform_movement) == "boolean",
    "platform_movement must be a boolean")
  assert(config.auto_run == nil or type(config.auto_run) == "boolean",
    "auto_run must be a boolean")
  return config
end

local function load_image(path)
  local image = love.graphics.newImage(path)
  image:setFilter("nearest", "nearest")
  return image
end

function Game.new(config_override)
  local self = setmetatable({}, Game)
  self.config = config_override or read_config()
  local seed = self.config.seed
  assert(seed == nil or (type(seed) == "number" and seed % 1 == 0
    and seed >= 1 and seed <= 2147483647), "seed must be an integer from 1 to 2147483647")
  self.seed = seed or love.math.random(1, 2147483647)
  self.maze_configs = self.config.maze_file and Level.load_configs(self.config.maze_file) or nil
  self.generation = 0
  self.game_number = 0
  self.session_totals = {games_won = 0, levels_played = 0}
  self.score = 0
  self.score_events = {}
  self.scoreboard = Scoring.Scoreboard.new()
  self:load_score_history()
  self.books_collected = 0
  self.book_inventory = {}
  self.active_powers = {}
  self.ability_cooldown = 0
  self.combo, self.combo_timer = 0, 0
  self.shift_index = 1
  self.phase = "playing"
  self.movement_path = nil
  self.menu_selection = 1
  self.about_open = false
  -- Transition effects intensity and shading
  self.transition_elapsed = 0
  self.transition_interval = 3
  self.gradients = {
    {near = {0.06, 0.04, 0.02}, far = {1, 0.48, 0.12}},
    {near = {0.02, 0.05, 0.12}, far = {0.12, 0.8, 1}},
  }
  self.font = love.graphics.newFont(self.config.fonts[1], 15)
  love.graphics.setFont(self.font)

  self.player_image = load_image(self.config.players[1])
  self.book_image = load_image(self.config.books)
  self.entity_sprites = Entities.load_sprites(self.config)

  local player_width, player_height = self.player_image:getDimensions()
  local frame_width = player_width / 3
  local frame_height = player_height / 4

  self.player_quad = love.graphics.newQuad(0, 0, frame_width, frame_height, player_width, player_height)
  self.book_quad = love.graphics.newQuad(0, 0, BOOK_SIZE, BOOK_SIZE, self.book_image:getDimensions())
  self.book_defs = load_book_abilities(self.config, self.book_image)
  local tile_pixel = love.image.newImageData(1, 1)
  tile_pixel:setPixel(0, 0, 1, 1, 1, 1)
  self.tile_image = love.graphics.newImage(tile_pixel)
  self.tile_image:setFilter("nearest", "nearest")
  self.tile_batch = love.graphics.newSpriteBatch(self.tile_image, 1024, "stream")
  self.book_batch = love.graphics.newSpriteBatch(self.book_image, 16, "stream")
  self.particle_images = {}
  for _, path in ipairs(self.config.particle_textures) do
    self.particle_images[#self.particle_images + 1] = load_image(path)
  end
  self.effects = Effects.new(self.particle_images, self.entity_sprites.fire)

  self.sounds = {}
  for _, path in ipairs(self.config.soundfx) do
    self.sounds[#self.sounds + 1] = love.audio.newSource(path, "static")
  end

  self.sounds[1]:setVolume(self.config.audio_volume / 100)
  self.music = love.audio.newSource(self.config.music[1], "stream")
  self.music:setLooping(true)
  self.music:setVolume(self.config.audio_volume / 100)
  self.music:play()

  self.grader = Grader.new("classic")

  self.shaders = Shaders.new()
  self.active_shader = "wave"
  self.shaders:set_active(self.active_shader)
  self.background = Background.new()
  
  self.physics = Physics.new()

  self.touches = {}
  self.mouse_drag = nil
  self.last_tap_time = nil

  self:start_game()
  self:open_menu()
  return self
end

function Game:start_game()
  self.previous_target = self.run and self.run.target
  self.game_number = self.game_number + 1
  self:start_level(math.min(#Level.SHIFTS, self.game_number))
end

-- Only a new game rebuilds the world; checkpoint teleports retain it.
function Game:start_level(shift_index)
  self.shift_index = Level.clamp_shift(shift_index)
  self.book_inventory, self.active_powers = {}, {}
  self.books_collected, self.ability_cooldown = 0, 0
  self.score_events, self.combo, self.combo_timer = {}, 0, 0
  self.run_finished, self.last_run, self.last_run_is_best = false, nil, false
  self.jump_elapsed = nil
  self.last_tap_time = nil
  self.level_transition = nil
  self.resume_phase = nil
  self.touches = {}
  self.mouse_drag = nil
  self.generation = self.generation + 1
  self.level_seed = (self.seed + self.generation - 2) % 2147483647 + 1
  local level, err
  if self.maze_configs then
    level = World.generate(self.maze_configs, self.shift_index, self.generation)
  else
    level, err = Level.generate(self.shift_index, self.level_seed)
    if level then
      level.boards = {level}
      level.id, level.id_offset, level.column_offset = 1, 0, 0
      level.start_cell, level.goal_cell = 0, level.rows * level.columns - 1
      for _, cell in pairs(level.cells) do
        cell.board_id, cell.local_id, cell.local_column = 1, cell.id, cell.column
      end
    end
  end
  assert(level, err or "maze generation failed")
  -- Maze calls may reseed/consume the shared RNG; gameplay starts afterwards.
  maze.seed(self.level_seed)
  local low, high = Run.target_bounds(self.game_number, self.previous_target)
  self.run = Run.new(maze.get_int(low, high))
  self.score, self.scoreboard = self.run.points, self.run.scoreboard
  self.level = level
  self.rows = level.rows
  self.columns = level.columns
  self.cells = level.cells
  self.distances = level.distances
  self.lines = level.lines
  self.boards = level.boards
  self.guide = Guide.new(self.boards, self.cells, self.config.auto_run, self.config.platform_movement)

  self.player_cell = 0
  self.goal_cell = self.boards[1].goal_cell
  self.facing = "down"
  self.frame = 0
  self:update_player_quad()
  self.colors = self:compute_colors(0)
  self.target_colors = self:compute_colors(1)
  self.color_transition = 0
  self.phase = "playing"
  self.movement_path = nil

  -- Initialize physics for player.
  self.physics = Physics.new()
  local player_cell = self.cells[self.player_cell]
  local player_body = self.physics:spawn("player", player_cell.row, player_cell.column, 32)
  if self.config.auto_run then
    self.auto_route_index, self.auto_route_fraction = 1, 0
    local start = self.cells[self.guide.route[1]]
    player_body.row, player_body.column = start.row, start.column
    self.platform_board = nil
  elseif self.config.platform_movement then
    self.physics:enable_platformer("player", self.guide.platforms)
    self.physics:place_on_platform("player", player_cell)
    self.platform_board = self.boards[1].id
  else
    self.platform_board = nil
  end

  self.entities = Entities.new(self.cells, self.rows, self.columns, self.entity_sprites)
  self.entities.move_interval = self.maze_configs and (1.8 - self.shift_index * 0.2) or 1
  for _, board in ipairs(self.boards) do
    board.book_def = self.book_defs[maze.get_int(1, #self.book_defs)]
    local reserved = {}
    for _, id in ipairs(board.cheese_cells) do reserved[id - board.id_offset] = true end
    if board.book_cell then reserved[board.book_cell - board.id_offset] = true end
    for index, id in ipairs(board.scoring_path) do
      if index <= Guide.LEAD + 1 then reserved[id - board.id_offset] = true end
    end
    for _, spawn in ipairs(Entities.spawn_plan(board.rows, board.columns, reserved,
        self.maze_configs and self.shift_index / 3 or 1)) do
      spawn.cell = spawn.cell + board.id_offset
      self.entities:spawn(spawn.type, spawn.cell)
    end
  end
  self.guide:populate(self.entities)
  self:select_board(1)
  self.camera = {x=0, y=0}
  -- View rotation (radians), animated toward quarter turns.
  self.rotation_turns, self.rotation_angle = 0, 0
  self:update_camera()
  self:position_fire(true)
end

function Game:select_board(index)
  local board = self.boards[index]
  self.active_board = index
  self.goal_cell, self.book_collected = board.goal_cell, board.book_collected
  self.scoring_path, self.path_step_by_cell = board.scoring_path, board.path_step_by_cell
  self.visited_path_cells = board.visited_path_cells
  self.path_score, self.path_score_total = board.path_score, board.path_score_total
end

function Game:cell_at(row, column)
  return World.cell_at(self.level, row, column)
end

function Game:compute_colors(transition)
  local colors = {}
  local maxima = {}
  for _, cell in pairs(self.cells) do
    maxima[cell.board_id] = math.max(maxima[cell.board_id] or 0, cell.distance)
  end
  for id, distance in ipairs(self.distances) do
    local max_distance = maxima[self.cells[id - 1].board_id]
    local position = max_distance > 0 and distance / max_distance or 0
    colors[id] = {}
    for channel = 1, 3 do
      local first = self.gradients[1].near[channel]
        + (self.gradients[1].far[channel] - self.gradients[1].near[channel]) * position
      local second = self.gradients[2].near[channel]
        + (self.gradients[2].far[channel] - self.gradients[2].near[channel]) * position
      colors[id][channel] = first + (second - first) * transition
    end
  end
  return colors
end

function Game:position_fire(reset)
  local body = self.physics.bodies.player
  local direction = DIRECTIONS[self.facing]
  local hop = self:jump_height(32)
  local x = (body.column - 1 - direction.column * 0.85) * 32 - math.sin(self.rotation_angle) * hop
  local y = (body.row - 1 - direction.row * 0.85) * 32 - math.cos(self.rotation_angle) * hop
  self.effects:position_fire(x, y, reset)
end

function Game:update_effects(dt)
  self:position_fire()
  self.effects:update(dt, self.books_collected, self.score, self.run.target)
end

function Game:update(dt)
  if self.phase == "paused" or self.phase == "loss" then return end
  self.transition_elapsed = (self.transition_elapsed + dt) % (8 * self.transition_interval)
  local progress = self.transition_elapsed / (8 * self.transition_interval)
  local transition = progress <= 1 and progress or 2 - progress
  self.color_transition = transition

  -- Update shaders with transition phase and dt.
  self.shaders:update_uniforms(dt, transition)

  if self.phase == "transitioning" then
    self:update_level_transition(dt)
    self:update_effects(dt)
    return
  end

  if self.phase == "playing" then
    self.run:visit_board(self.active_board)
    self.ability_cooldown = math.max(0, self.ability_cooldown - dt)
    for name, remaining in pairs(self.active_powers) do
      if remaining - dt <= 0 then
        self.active_powers[name] = nil
        self:announce_text(ABILITY_NAMES[name] .. " faded")
      else
        self.active_powers[name] = remaining - dt
      end
    end
    self.combo_timer = math.max(0, self.combo_timer - dt)
    if self.combo_timer == 0 then self.combo = 0 end
    if self.jump_elapsed then
      self.jump_elapsed = self.jump_elapsed + dt
      if self.jump_elapsed >= JUMP_DURATION then self.jump_elapsed = nil end
    end
    self:update_rotation(dt)
    self:update_player_physics(dt)
    if self.phase ~= "playing" then
      self:update_effects(dt)
      return
    end
    self:update_camera()
    local body = self.physics.bodies.player
    self.background:update(dt,
      (body.column - 1) / math.max(1, self.columns - 1) * 2 - 1,
      (body.row - 1) / math.max(1, self.rows - 1) * 2 - 1)

    local contacts = self.guide:update(dt, self.physics:speed_limit("player"), self.score,
      self.player_cell, self.entities)
    for _, id in ipairs(contacts) do self:handle_contact_event("mouse_found", id) end
    local events = self.phase == "playing" and self.entities:update(dt, self.player_cell) or {}
    for _, event in ipairs(events) do
      self:handle_contact_event(event, self.player_cell)
    end
    self:check_outcome()
  end

  self:update_effects(dt)
end

function Game:adjacent_cell(cell_id, direction)
  local cell = self.cells[cell_id]
  local delta = DIRECTIONS[direction]
  local row, column = cell.row + delta.row, cell.column + delta.column
  return self:cell_at(row, column)
end

local function snap_zero(v) return math.abs(v) < 1e-9 and 0 or v end

-- Convert a screen-space vector into grid space for the given view angle.
local function screen_to_grid(x, y, angle)
  local c, s = math.cos(angle), math.sin(angle)
  return snap_zero(x * c + y * s), snap_zero(-x * s + y * c)
end

local function direction_name(x, y)
  if math.abs(x) > math.abs(y) then return x < 0 and "left" or "right" end
  return y < 0 and "up" or "down"
end

function Game:rotation_target()
  return self.rotation_turns * math.pi / 2
end

-- Screen-relative cardinal direction -> grid direction name for the current view.
function Game:screen_direction(direction)
  local d = DIRECTIONS[direction]
  local x, y = screen_to_grid(d.column, d.row, self.rotation_angle)
  return direction_name(x, y)
end

-- Rotate the view a quarter turn (1 = clockwise).
function Game:rotate_level(turns)
  if self.phase ~= "playing" then return false end
  self.rotation_turns = self.rotation_turns + turns
  if self.config.platform_movement and not self.config.auto_run then
    self.physics:set_platform_rotation("player", self.rotation_turns)
  end
  self.movement_path = nil
  return true
end

function Game:update_rotation(dt)
  local target = self:rotation_target()
  local blend = 1 - math.exp(-ROTATION_SPEED * dt)
  self.rotation_angle = self.rotation_angle + (target - self.rotation_angle) * blend
  if math.abs(target - self.rotation_angle) < 1e-4 then self.rotation_angle = target end
end

-- Map a screen point to the unrotated layout space used for cell lookup.
function Game:unrotate_point(x, y)
  local layout = self:get_layout()
  local cx, cy = love.graphics.getWidth() / 2, layout.status_y / 2
  local gx, gy = screen_to_grid(x - cx, y - cy, self.rotation_angle)
  return gx + cx, gy + cy
end

function Game:move(direction)
  if self.phase ~= "playing" then
    return
  end
  assert(DIRECTIONS[direction], "Unknown movement direction: " .. tostring(direction))
  direction = self:screen_direction(direction)
  self.facing = direction
  self:update_player_quad()
  local destination = self:adjacent_cell(self.player_cell, direction)
  if destination ~= nil then
    self.movement_path = {destination}
  end
end

function Game:move_toward_cell(column, row)
  if column < 1 or column > self.columns or row < 1 or row > self.rows then
    return
  end
  if self.phase ~= "playing" then return end
  local id = self:cell_at(row, column)
  if id ~= nil then self.movement_path = {id} end
end

function Game:movement_input(screen_space)
  local x, y = 0, 0
  if love.keyboard.isDown("left", "a") then x = x - 1 end
  if love.keyboard.isDown("right", "d") then x = x + 1 end
  if love.keyboard.isDown("up", "w") then y = y - 1 end
  if love.keyboard.isDown("down", "s") then y = y + 1 end
  local function finish(ix, iy)
    if screen_space then return ix, iy end
    return screen_to_grid(ix, iy, self.rotation_angle)
  end
  for _, joystick in ipairs(love.joystick.getJoysticks()) do
    if joystick:isGamepad() then
      if joystick:isGamepadDown("dpleft") then x = x - 1 end
      if joystick:isGamepadDown("dpright") then x = x + 1 end
      if joystick:isGamepadDown("dpup") then y = y - 1 end
      if joystick:isGamepadDown("dpdown") then y = y + 1 end
      local axis_x, axis_y = joystick:getGamepadAxis("leftx"), joystick:getGamepadAxis("lefty")
      if math.abs(axis_x) >= 0.7 then x = x + (axis_x < 0 and -1 or 1) end
      if math.abs(axis_y) >= 0.7 then y = y + (axis_y < 0 and -1 or 1) end
    end
  end
  return finish(x, y)
end

function Game:steer_player(x, y)
  if x ~= 0 then
    self.physics:steer("player", x < 0 and "left" or "right", math.abs(x))
  end
  if y ~= 0 then
    self.physics:steer("player", y < 0 and "up" or "down", math.abs(y))
  end
  if x ~= 0 or y ~= 0 then
    self.facing = direction_name(x, y)
    self:update_player_quad()
  end
end

function Game:resolve_player_axis(axis, velocity)
  local body = self.physics.bodies.player
  local current = self.cells[self.player_cell]
  local coordinate = math.floor(body[axis] + 0.5)
  if coordinate == current[axis] then return end
  local direction
  if axis == "column" then
    direction = coordinate < current.column and "left" or "right"
  else
    direction = coordinate < current.row and "up" or "down"
  end
  local neighbor = self:adjacent_cell(self.player_cell, direction)
  if neighbor ~= nil then
    self:enter_cell(neighbor)
  else
    local sign = coordinate < current[axis] and -1 or 1
    body[axis] = current[axis] + sign * 0.499999
    body[velocity] = 0
  end
end

function Game:update_player_physics(dt)
  if self.config.auto_run then
    local body = self.physics.bodies.player
    local speed = self.physics:speed_limit("player")
      * self.run:speed_multiplier() * (self.active_powers.speed and BOOST_MULTIPLIER or 1)
    local remaining = dt * speed
    while remaining > 0 and self.phase == "playing" do
      local distance = math.min(remaining, 1 - self.auto_route_fraction)
      self.auto_route_fraction = self.auto_route_fraction + distance
      remaining = remaining - distance
      if self.auto_route_fraction >= 1 then
        self.auto_route_index = self.auto_route_index % #self.guide.route + 1
        self.auto_route_fraction = 0
        local id = self.guide.route[self.auto_route_index]
        if id ~= self.player_cell then self:enter_cell(id) end
      end
    end
    local cell = self.cells[self.guide.route[self.auto_route_index]]
    local next_cell = self.cells[self.guide.route[self.auto_route_index % #self.guide.route + 1]]
    body.row = cell.row + (next_cell.row - cell.row) * self.auto_route_fraction
    body.column = cell.column + (next_cell.column - cell.column) * self.auto_route_fraction
    body.vx, body.vy = (next_cell.column - cell.column) * speed, (next_cell.row - cell.row) * speed
    if body.vx ~= 0 or body.vy ~= 0 then
      self.facing = direction_name(body.vx, body.vy)
      self:update_player_quad()
    end
    return
  end
  if self.config.platform_movement then
    local input_x = self:movement_input(true)
    local body = self.physics.bodies.player
    body.speed_multiplier = self.run:speed_multiplier() * (self.active_powers.speed and BOOST_MULTIPLIER or 1)
    self.physics:drive("player", input_x)
    self.physics:update(dt)
    local support_cell = self.physics:platform_cell("player")
    if support_cell ~= nil and support_cell ~= self.player_cell then
      self:enter_cell(support_cell)
    end
    if body.row > self.rows + 3 or body.row < -3
        or body.column < -3 or body.column > self.columns + 3 then
      self:respawn_platform_player()
    end
    return
  end
  local input_x, input_y = self:movement_input()
  if input_x ~= 0 or input_y ~= 0 then self.movement_path = nil end
  -- Small steps cannot skip scoring cells, collision events, or board boundaries.
  local remaining = dt
  while remaining > 0 and self.phase == "playing" do
    local step = math.min(remaining, 1 / 120)
    local x, y = input_x, input_y
    local body = self.physics.bodies.player
    body.speed_multiplier = self.run:speed_multiplier() * (self.active_powers.speed and BOOST_MULTIPLIER or 1)
    if self.movement_path then
      local waypoint = self.cells[self.movement_path[1]]
      local dx, dy = waypoint.column - body.column, waypoint.row - body.row
      if math.abs(dx) <= 0.03 and math.abs(dy) <= 0.03 then
        body.column, body.row = waypoint.column, waypoint.row
        body.vx, body.vy = 0, 0
        table.remove(self.movement_path, 1)
        if #self.movement_path == 0 then self.movement_path = nil end
      else
        local distance = math.sqrt(dx * dx + dy * dy)
        local travel = math.max(distance, self.physics:speed_limit("player") * step)
        x, y = dx / travel, dy / travel
      end
    end
    self:steer_player(x, y)
    self.physics:update(step)
    self:resolve_player_axis("column", "vx")
    if self.phase == "playing" then self:resolve_player_axis("row", "vy") end
    remaining = remaining - step
  end
end

function Game:award_points(event, amount)
  assert(type(amount) == "number", "Point amount must be a number")
  local adjusted = self.grader:apply_ruleset(event, amount)
  if adjusted > 0 and self.active_powers.surge then adjusted = adjusted * 2 end
  adjusted = self.run:add(event, adjusted)
  self.score = self.run.points
  self.score_events[#self.score_events + 1] = {event = event, points = adjusted, raw_points = amount}
  self:juice(adjusted, self.player_cell)
end

function Game:apply_score_event(event)
  local amount = SCORE_EVENT_POINTS[event]
  assert(amount ~= nil, "Unknown score event: " .. tostring(event))
  if HAZARD_EVENTS[event] and self.active_powers.shield then return false end
  self:award_points(event, amount)
  return true
end

function Game:handle_contact_event(event, cell_id)
  if self.phase ~= "playing" then return end
  if not self:apply_score_event(event) then return end
  if event == "cheese_collected" then self.run:save_checkpoint(cell_id) end
  self:announce(event, cell_id)
  self:trigger_effect(HAZARD_EVENTS[event] and "hazard" or "collect", cell_id)
  self:check_outcome()
end

function Game:shift_up()
  if self.phase ~= "playing" then return false end
  self:begin_transition("checkpoint", "Returning to cheese")
  return true
end

function Game:shift_down()
  return self:shift_up()
end

function Game:jump()
  if self.phase ~= "playing" then return false end
  if self.config.auto_run then
    if self.jump_elapsed then return false end
    self.jump_elapsed = 0
    return true
  end
  if self.config.platform_movement then
    return self.physics:jump("player")
  end
  if self.jump_elapsed then return false end
  self.jump_elapsed = 0
  return true
end

function Game:jump_height(tile_height)
  if self.config.platform_movement and not self.config.auto_run then return 0 end
  if not self.jump_elapsed then return 0 end
  return math.sin(math.pi * self.jump_elapsed / JUMP_DURATION) * tile_height * 0.4
end

-- Activating a power draws one collected book at random and grants its ability.
function Game:activate_ability()
  if self.phase ~= "playing" then return false end
  if #self.book_inventory == 0 then
    self:announce_text("Collect a book to unlock a special ability")
    return false
  end
  if self.ability_cooldown > 0 then
    self:announce_text(("Ability ready in %ds"):format(math.ceil(self.ability_cooldown)))
    return false
  end
  local ability = self.book_inventory[maze.get_int(1, #self.book_inventory)]
  self.active_powers[ability] = POWER_DURATION
  self.ability_cooldown = ABILITY_COOLDOWN
  self:announce_text(ABILITY_NAMES[ability] .. " activated")
  self:celebrate(1.0, 0.8, {0.5, 0.9, 1})
  local x, y = self:cell_center(self.player_cell)
  self.effects:burst(x, y, {0.5, 0.9, 1})
  self:play_sound(1.6)
  return true
end

function Game:check_loss()
  if self.phase == "playing" and self.score <= 0 then
    self.phase = "loss"
    self.level_transition = nil
    self.resume_phase = nil
    self.loss_message = "Out of points"
    self:finish_run("loss")
    return true
  end
  return false
end

function Game:check_outcome()
  if self.phase ~= "playing" or self:check_loss() then return end
  if self.run.progress >= self.run.target then
    self:apply_score_event("win")
    self:finish_run("win")
    self:begin_transition("new_game", "Game won! Starting a new game")
  end
end

function Game:recover_from_loss()
  if self.phase ~= "loss" then return false end
  self:begin_transition("recover", "Returning to saved cheese")
  return true
end

function Game:begin_transition(action, message)
  assert(action == "checkpoint" or action == "recover" or action == "new_game", "Unknown transition action")
  local x, y = self:cell_center(self.player_cell)
  local layout = self:get_layout()
  self.level_transition = {
    elapsed = 0,
    action = action,
    direction = action == "new_game" and 1 or -1,
    origin = {x / love.graphics.getWidth(), y / layout.status_y},
    message = message,
    switched = false,
  }
  self.phase = "transitioning"
  self.movement_path = nil
  self.mouse_drag = nil
  self.touches = {}
  local body = self.physics.bodies.player
  body.input_x, body.input_y, body.vx, body.vy = 0, 0, 0, 0
end

function Game:update_level_transition(dt)
  local transition = self.level_transition
  transition.elapsed = math.min(LEVEL_TRANSITION_DURATION, transition.elapsed + dt)
  if not transition.switched and transition.elapsed >= LEVEL_TRANSITION_DURATION / 2 then
    if transition.action == "new_game" then self:start_game()
    else self:teleport_to_checkpoint(transition.action == "recover") end
    transition.switched = true
    self.level_transition = transition
    self.phase = "transitioning"
  end
  if transition.elapsed >= LEVEL_TRANSITION_DURATION then
    self.level_transition = nil
    self.phase = "playing"
  end
end

function Game:teleport_to_checkpoint(restore_points)
  local id = restore_points and self.run:restore() or (self.run.checkpoint and self.run.checkpoint.cell or 0)
  self.score = self.run.points
  self.player_cell = id
  local cell = self.cells[id]
  self:select_board(cell.board_id)
  if self.config.auto_run then
    self:set_auto_route_cell(id)
  elseif self.config.platform_movement then
    self.physics:place_on_platform("player", cell)
  else
    self.physics:spawn("player", cell.row, cell.column, 32)
  end
  self.guide:spawn_mouse(self.boards[cell.board_id], self.entities, id)
  self.jump_elapsed, self.last_tap_time = nil, nil
  self.mouse_drag, self.movement_path, self.touches = nil, nil, {}
  if restore_points then self.run_finished = false end
  self:update_camera()
  self:position_fire(true)
end

function Game:set_auto_route_cell(cell_id)
  self.auto_route_index = self.guide:nearest_route_index(cell_id)
  self.auto_route_fraction = 0
  local id = self.guide.route[self.auto_route_index]
  local cell = self.cells[id]
  self.player_cell = id
  self:select_board(cell.board_id)
  local body = self.physics.bodies.player
  body.row, body.column, body.vx, body.vy = cell.row, cell.column, 0, 0
end

function Game:respawn_platform_player()
  local id = self.run.checkpoint and self.run.checkpoint.cell or self.boards[1].start_cell
  local cell = self.cells[id]
  self.player_cell = id
  self:select_board(cell.board_id)
  self.physics:place_on_platform("player", cell)
  self.movement_path = nil
  self:update_camera()
  self:position_fire(true)
end

-- A corrupt or unreadable history disables saving so it is never overwritten.
function Game:load_score_history()
  self.score_history, self.score_history_error = nil, nil
  if not self.config.scores then return end
  local history, err = Scoring.load(self.config.scores, Game.scores_filesystem)
  if history then
    self.score_history = history
  else
    self.score_history_error = err
    print("Score history disabled: " .. tostring(err))
  end
end

-- Close the current run once, record it, and persist the history.
function Game:finish_run(outcome)
  if self.run_finished then return self.last_run end
  self.run_finished = true
  self.last_run = self.run:summary(outcome, self.seed)
  self.session_totals.games_won = self.session_totals.games_won + (outcome == "win" and 1 or 0)
  self.session_totals.levels_played = self.session_totals.levels_played + self.last_run.levels_played_delta
  self.run.reported_levels = self.run.levels_played
  if self.score_history then
    self.last_run_is_best = Scoring.record_run(self.score_history, self.last_run)
    local ok, err = Scoring.save(self.score_history, self.config.scores, Game.scores_filesystem)
    if not ok then
      self.score_history_error = err
      print("Score history not saved: " .. tostring(err))
    end
  end
  return self.last_run
end

-- Save an unfinished run when the window closes, if it scored anything.
function Game:quit()
  if not self.run_finished and self.run.levels_played > 0 then
    self:finish_run("quit")
  end
end

function Game:enter_cell(cell_id)
  if self.phase ~= "playing" then return end
  if not self.cells[cell_id] then return end
  self:select_board(self.cells[cell_id].board_id)
  self.player_cell = cell_id
  self.run:visit_board(self.active_board)
  self.frame = (self.frame + 1) % 3
  self:update_player_quad()

  local path_step = self.guide:visit(cell_id)
  self:select_board(self.active_board)
  if path_step > 0 then
    self:award_points("path_step", path_step)
    self:announce("path_step", cell_id)
    self:trigger_effect("path_step", cell_id)
  end

  for _, event in ipairs(self.entities:player_entered(cell_id)) do
    self:handle_contact_event(event, cell_id)
  end

  if self.phase ~= "playing" then return end
  local board = self.boards[self.active_board]
  if cell_id == board.book_cell and not board.book_collected then
    board.book_collected = true
    self.books_collected = self.books_collected + 1
    local def = self.boards[self.active_board].book_def or self.book_defs[1]
    self.book_inventory[#self.book_inventory + 1] = def.ability
    self:apply_score_event("book_collected")
    self:celebrate(0.6, 0.5, {1, 0.9, 0.4})
    self:announce("book_collected", cell_id)
    self:trigger_effect("collect", cell_id)
  end

  if self.guide:catch(cell_id, self.entities) then self:handle_contact_event("mouse_found", cell_id) end
  self:check_outcome()
end

function Game:open_menu()
  if self.phase ~= "playing" and self.phase ~= "transitioning" and self.phase ~= "loss" then return end
  self.resume_phase = self.phase
  self.movement_path = nil
  local body = self.physics.bodies.player
  body.input_x, body.input_y, body.vx, body.vy = 0, 0, 0, 0
  self.phase = "paused"
  self.about_open = false
  self.menu_selection = 1
end

function Game:resume_game()
  if self.phase ~= "paused" then return end
  self.phase = self.resume_phase or "playing"
  self.resume_phase = nil
  self.about_open = false
  if self.phase == "loss" then self:recover_from_loss() end
end

function Game:set_grader(grader_key)
  self.grader = Grader.new(grader_key)
  if self.mask_corrections then
    self.predicted_score = self.grader:predict_score(self.mask_corrections)
  end
end

function Game:update_player_quad()
  local width, height = self.player_image:getDimensions()
  local frame_width, frame_height = width / 3, height / 4
  self.player_quad:setViewport(
    self.frame * frame_width, FACING_ROWS[self.facing] * frame_height,
    frame_width, frame_height)
end

function Game:cell_center(cell_id)
  local layout = self:get_layout()
  local cell = self.cells[cell_id]
  return layout.x + (cell.column - 0.5) * layout.tile_width,
    layout.y + (cell.row - 0.5) * layout.tile_height
end

function Game:announce(event, cell_id)
  local x, y
  if cell_id and self.cells[cell_id] then
    x, y = self:cell_center(cell_id)
  else
    x, y = love.graphics.getWidth() / 2, love.graphics.getHeight() * 0.1
  end
  self.effects:comment(event, x, y)
end

function Game:announce_text(text)
  self.effects.texts[#self.effects.texts + 1] = {
    text = text,
    x = love.graphics.getWidth() / 2 - 60,
    y = love.graphics.getHeight() * 0.1,
    ttl = 1.6,
    duration = 1.6,
  }
end

function Game:play_sound(pitch)
  local sound = self.sounds[1]
  if sound then
    sound:stop()
    sound:setPitch(pitch or 1)
    sound:play()
  end
end

-- Floating score numbers, combo pitch, and shake scaled with the size of the gain.
function Game:juice(points, cell_id)
  if points == 0 or not self.cells[cell_id] then return end
  local x, y = self:cell_center(cell_id)
  local magnitude = math.abs(points)
  local scale = math.min(2.5, 1 + math.log(magnitude + 1, 10) * 0.6)
  if points > 0 then
    self.combo = self.combo + 1
    self.combo_timer = COMBO_WINDOW
    local color = magnitude >= 100 and {1, 0.85, 0.2} or {0.5, 1, 0.5}
    local text = "+" .. magnitude .. (self.combo > 2 and (" x" .. self.combo) or "")
    self.effects:number(text, x, y - 8, color, scale)
    if magnitude >= 25 then self.effects:shake(math.min(8, magnitude / 12)) end
    self:play_sound(1 + math.min(self.combo, 12) * 0.06)
  else
    self.combo = 0
    self.effects:number("-" .. magnitude, x, y - 8, {1, 0.35, 0.3}, scale)
    self.effects:shake(math.min(10, 3 + magnitude / 4))
  end
end

function Game:celebrate(shake, flash, color)
  self.effects:shake(shake * 10)
  self.effects:flash(flash, color)
end

function Game:trigger_effect(effect_type, cell_id)
  local x, y = self:cell_center(cell_id)
  if effect_type == "path_step" then
    self:play_sound(1.0)
  elseif effect_type == "hazard" then
    self.effects:burst(x, y, {1, 0.3, 0.15})
    self:play_sound(0.6)
  elseif effect_type == "collect" then
    self.effects:burst(x, y, {1, 0.9, 0.3})
    self:play_sound(1.4)
  end
end

function Game:keypressed(key)
  if self.phase == "loss" then
    if key == "escape" then self:open_menu() else self:recover_from_loss() end
    return
  end
  if key == "escape" or key == "lctrl" or key == "rctrl" then
    if self.phase == "playing" or self.phase == "transitioning" then
      self:open_menu()
    elseif self.phase == "paused" then
      self:resume_game()
    end
    return
  end
  if self.phase == "playing" then
    local directions = {
      up = "up", w = "up", down = "down", s = "down",
      left = "left", a = "left", right = "right", d = "right",
    }
    if directions[key] then
      self.movement_path = nil
    elseif key == "rshift" then
      self:shift_up()
    elseif key == "lshift" then
      self:shift_down()
    elseif key == "b" then
      self:activate_ability()
    elseif key == "q" then
      self:rotate_level(-1)
    elseif key == "e" then
      self:rotate_level(1)
    elseif key == "space" then
      self:jump()
    end
    return
  end
  UI.keypressed(self, key)
end

function Game:gamepadpressed(button)
  if self.phase == "loss" then self:recover_from_loss(); return end
  if button == "start" then
    if self.phase == "paused" then self:resume_game()
    else self:open_menu() end
  elseif button == "dpleft" then self:keypressed("left")
  elseif button == "dpright" then self:keypressed("right")
  elseif button == "dpup" then self:keypressed("up")
  elseif button == "dpdown" then self:keypressed("down")
  elseif button == "y" then self:shift_up()
  elseif button == "x" then self:shift_down()
  elseif button == "b" then self:activate_ability()
  elseif button == "leftshoulder" then self:rotate_level(-1)
  elseif button == "rightshoulder" then self:rotate_level(1)
  elseif button == "a" then
    if self.phase == "playing" then self:jump()
    else self:keypressed("return") end
  end
end

function Game:gamepadaxis(axis, value)
  if self.phase == "loss" and math.abs(value) >= 0.7 then self:recover_from_loss(); return end
  if self.phase ~= "playing" or math.abs(value) < 0.7 then
    return
  end
  if axis == "leftx" or axis == "lefty" then self.movement_path = nil end
end

function Game:wheelmoved(dx, dy)
  if self.phase == "loss" and (dx ~= 0 or dy ~= 0) then self:recover_from_loss(); return end
  if dy > 0 then
    self:shift_up()
  elseif dy < 0 then
    self:shift_down()
  end
end

function Game:mousepressed(x, y, button)
  if self.phase == "loss" then self:recover_from_loss(); return end
  if self.phase == "paused" and button == 1 then UI.mousepressed(self, x, y); return end
  if self.phase ~= "playing" then
    return
  end
  if button == 2 then
    self:jump()
    return
  end
  if button == 3 then
    self:activate_ability()
    return
  end
  if button ~= 1 then
    return
  end
  self.mouse_drag = {x = x, y = y}
  local layout = self:get_layout()
  if x < 0 or x >= love.graphics.getWidth() or y < 0 or y >= layout.status_y then
    self.mouse_drag = nil
    return
  end
  local gx, gy = self:unrotate_point(x, y)
  local column = math.floor((gx - layout.x) / layout.tile_width) + 1
  local row = math.floor((gy - layout.y) / layout.tile_height) + 1
  if column >= 1 and column <= self.columns and row >= 1 and row <= self.rows then
    self:move_toward_cell(column, row)
  end
end

function Game:mousemoved(x, y)
  if self.phase == "loss" then self:recover_from_loss(); return end
  if not self.mouse_drag or self.phase ~= "playing" or not love.mouse.isDown(1) then
    return
  end
  local layout = self:get_layout()
  if x < 0 or x >= love.graphics.getWidth() or y < 0 or y >= layout.status_y then return end
  local dx, dy = x - self.mouse_drag.x, y - self.mouse_drag.y
  if math.max(math.abs(dx), math.abs(dy)) < layout.tile_width * 0.4 then
    return
  end
  local gx, gy = self:unrotate_point(x, y)
  local column = math.floor((gx - layout.x) / layout.tile_width) + 1
  local row = math.floor((gy - layout.y) / layout.tile_height) + 1
  if column >= 1 and column <= self.columns and row >= 1 and row <= self.rows then
    self:move_toward_cell(column, row)
  end
  self.mouse_drag.x, self.mouse_drag.y = x, y
end

function Game:mousereleased(button)
  if button == 1 then
    self.mouse_drag = nil
  end
end

function Game:touchpressed(id, x, y)
  if self.phase == "loss" then self:recover_from_loss(); return end
  for _, touch in pairs(self.touches) do touch.multitouch = true end
  self.touches[id] = {
    start_x = x, start_y = y, x = x, y = y,
    start_time = love.timer.getTime(),
    multitouch = next(self.touches) ~= nil,
  }
end

function Game:touchmoved(id, x, y)
  local touch = self.touches[id]
  if not touch then return end
  touch.x, touch.y = x, y
  local count, upward_from_bottom = 0, 0
  local horizontal_sum = 0
  for _, active in pairs(self.touches) do
    count = count + 1
    horizontal_sum = horizontal_sum + (active.x - active.start_x)
    if active.start_y >= love.graphics.getHeight() * 0.7
        and active.start_y - active.y >= 48 then
      upward_from_bottom = upward_from_bottom + 1
    end
  end
  -- 3-finger swipe upward from the bottom pauses and opens the menu.
  if count >= 3 and upward_from_bottom >= 3 then
    self:open_menu()
    self.touches = {}
    return
  end
  -- Either horizontal direction returns to the last cheese.
  if count >= 3 then
    local average = horizontal_sum / count
    if average >= 48 then
      self:shift_up()
      self.touches = {}
      return
    elseif average <= -48 then
      self:shift_down()
      self.touches = {}
      return
    end
  end
  if count == 1 and (math.abs(x - touch.start_x) >= 32 or math.abs(y - touch.start_y) >= 32) then
    local dx, dy = x - touch.start_x, y - touch.start_y
    if math.abs(dx) > math.abs(dy) then
      self:move(dx < 0 and "left" or "right")
    else
      self:move(dy < 0 and "up" or "down")
    end
    touch.start_x, touch.start_y = x, y
    touch.moved = true
  end
end

function Game:touchreleased(id)
  local touch = self.touches[id]
  self.touches[id] = nil
  if not touch or touch.moved or touch.multitouch then
    return
  end
  local now = love.timer.getTime()
  local duration = now - (touch.start_time or now)
  -- Long press activates powers; double-tap jumps; short press selects in menus.
  if duration >= 3 then
    if self.phase == "playing" then
      self:activate_ability()
    end
    self.last_tap_time = nil
    return
  end
  if duration <= 1 then
    if self.phase ~= "playing" then
      if self.phase == "paused" then UI.mousepressed(self, touch.x, touch.y) end
      return
    end
    if self.last_tap_time and now - self.last_tap_time <= 0.5 then
      self.last_tap_time = nil
      self:jump()
    else
      self.last_tap_time = now
    end
  end
end

function Game:get_layout()
  local width, height = love.graphics.getDimensions()
  local status_height = math.max(height * 0.12, self.font:getHeight() + 58)
  local area_height = height - status_height
  local padding = self.config.platform_movement and 2 or 0
  local tile_size = self.maze_configs and 32
    or math.min(width / (self.columns + padding), area_height / (self.rows + padding))
  local grid_width, grid_height = tile_size * self.columns, tile_size * self.rows
  return {
    x = self.maze_configs and (math.max(self.config.platform_movement and tile_size or 0,
        (width - grid_width) / 2) - self.camera.x)
      or (width - grid_width) / 2,
    y = self.maze_configs and ((self.config.platform_movement and tile_size
        or math.max(0, (area_height - grid_height) / 2)) - self.camera.y)
      or (area_height - grid_height) / 2,
    tile_width = tile_size,
    tile_height = tile_size,
    tile_gap = self.config.show_tile_walls and 1 or 0,
    status_y = area_height,
    status_height = status_height,
  }
end

function Game:update_camera()
  if not self.maze_configs then return end
  local width, height = love.graphics.getDimensions()
  local area = height - math.max(height * 0.12, self.font:getHeight() + 58)
  local body = self.physics.bodies.player
  self.camera.x = math.max(0, math.min(self.columns * 32 - width, (body.column - 0.5) * 32 - width / 2))
  self.camera.y = math.max(0, math.min(self.rows * 32 - area, (body.row - 0.5) * 32 - area / 2))
end

function Game:visible_cells(layout)
  local visible = {}
  -- A rotated view can reveal corners outside the axis-aligned viewport.
  local width, height = love.graphics.getWidth(), layout.status_y
  local pad_x, pad_y = 0, 0
  if self.rotation_angle ~= 0 then
    local radius = math.sqrt(width * width + height * height) / 2
    pad_x, pad_y = radius - width / 2, radius - height / 2
  end
  local first_row = math.max(1, math.floor((-pad_y - layout.y) / layout.tile_height) + 1)
  local last_row = math.min(self.rows, math.ceil((height + pad_y - layout.y) / layout.tile_height))
  local first_column = math.max(1, math.floor((-pad_x - layout.x) / layout.tile_width) + 1)
  local last_column = math.min(self.columns, math.ceil((width + pad_x - layout.x) / layout.tile_width))
  for row = first_row, last_row do
    for column = first_column, last_column do
      local id = self:cell_at(row, column)
      if id ~= nil then visible[id] = self.cells[id] end
    end
  end
  return visible
end

function Game:draw_tiles(layout)
  local batch = self.tile_batch
  batch:clear()
  local gap = layout.tile_gap
  for id, cell in pairs(layout.visible_cells) do
    local x = layout.x + (cell.column - 1) * layout.tile_width
    local y = layout.y + (cell.row - 1) * layout.tile_height
    local color = self.colors[id + 1]
    local target = self.target_colors[id + 1]
    local t = self.color_transition
    batch:setColor(color[1] + (target[1] - color[1]) * t,
      color[2] + (target[2] - color[2]) * t, color[3] + (target[3] - color[3]) * t, 0.92)
    batch:add(x, y, 0, layout.tile_width - gap, layout.tile_height - gap)

    local board = self.boards[cell.board_id]
    local yellow_path = self.guide and self.guide.platform_cells or board.path_step_by_cell
    if yellow_path[id] ~= nil or (self.guide.route_cells and self.guide.route_cells[id]) then
      batch:setColor(1, 1, 0, board.visited_path_cells[id] and 0.5 or 0.12)
      batch:add(x, y, 0, layout.tile_width - gap, layout.tile_height - gap)
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(batch)
end

function Game:draw_books(layout)
  local batch = self.book_batch
  batch:clear()
  local time = love.timer.getTime()
  for _, board in ipairs(self.boards) do
    if not board.book_collected and board.book_cell and layout.visible_cells[board.book_cell] then
      local goal = self.cells[board.book_cell]
      local goal_x = layout.x + (goal.column - 1) * layout.tile_width
      local goal_y = layout.y + (goal.row - 1) * layout.tile_height
      local bob = math.sin(time * 3 + board.id) * layout.tile_height * 0.05
      batch:add((board.book_def or self.book_defs[1]).quad, goal_x, goal_y + bob,
        0, layout.tile_width / BOOK_SIZE, layout.tile_height / BOOK_SIZE)
    end
  end
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(batch)
end

function Game:draw()
  self:update_camera()
  local layout = self:get_layout()
  layout.visible_cells = self:visible_cells(layout)
  self.background:draw(self.shaders.programs.background, love.graphics.getWidth(), layout.status_y)
  local render_fn = function()
    love.graphics.push()
    love.graphics.translate(self.effects:shake_offset())
    local view_x, view_y = love.graphics.getWidth() / 2, layout.status_y / 2
    love.graphics.translate(view_x, view_y)
    love.graphics.rotate(self.rotation_angle)
    love.graphics.translate(-view_x, -view_y)
    self:draw_tiles(layout)
    self:draw_books(layout)

    -- Draw entities.
    self.entities:draw(layout)

    -- Draw player with physics-based visual offset.
    local player = self.cells[self.player_cell]
    local player_x = layout.x + (player.column - 1) * layout.tile_width
    local player_y = layout.y + (player.row - 1) * layout.tile_height
    local offset_x, offset_y
    if self.config.platform_movement then
      local body = self.physics.bodies.player
      offset_x = (body.column - player.column) * layout.tile_width
      offset_y = (body.row - player.row) * layout.tile_height
    else
      offset_x, offset_y = self.physics:offset("player", layout.tile_width, layout.tile_height)
    end
    
    local player_size = layout.tile_width * 0.65
    local _, _, frame_width, frame_height = self.player_quad:getViewport()
    local jump_x, jump_y = screen_to_grid(0, -self:jump_height(layout.tile_height), self.rotation_angle)
    self.effects:draw_aura(
      player_x + offset_x + layout.tile_width / 2 + jump_x,
      player_y + offset_y + layout.tile_height / 2 + jump_y,
      math.min(layout.tile_width, layout.tile_height))
    self.effects:draw_fire_swarm(
      layout.x + layout.tile_width / 2,
      layout.y + layout.tile_height / 2,
      math.min(layout.tile_width, layout.tile_height))
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.player_image, self.player_quad,
      player_x + offset_x + (layout.tile_width - player_size) / 2 + jump_x,
      player_y + offset_y + (layout.tile_height - player_size) / 2 + jump_y,
      0, player_size / frame_width, player_size / frame_height)
    -- Draw effects (particles and floating text).
    self.effects:draw()
    love.graphics.pop()
    self.effects:draw_flash(love.graphics.getWidth(), layout.status_y)
  end

  -- Composite the game scene with shader effects during transitions.
  if self.level_transition then
    self.shaders:composite_with_effect(love.graphics.getWidth(), layout.status_y, render_fn, {
      progress = self.level_transition.elapsed / LEVEL_TRANSITION_DURATION,
      origin = self.level_transition.origin,
      direction = self.level_transition.direction,
    })
  elseif self.phase == "playing" and self.transition_elapsed < self.transition_interval then
    self.shaders:composite_with_effect(love.graphics.getWidth(), layout.status_y, render_fn)
  else
    render_fn()
  end

  UI.draw(self, layout, ABILITY_NAMES)
end

return Game
