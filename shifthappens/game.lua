--[[
Game orchestrates the playable LÖVE scene. It owns the current Board, translates
keyboard/gamepad/pointer input into movement and Shift progression, advances
audio/animation/effect state, and renders the board, characters, HUD, and shader.

Main lifecycle:
  love.load -> Game.new -> read_config/load assets -> next_level -> one quilt-sized Board
                                               -> update_layout
  love.update -> Game:update -> input_vector -> Board:steer -> Board:update
                            -> Tween/Effects/Audio:update
  love.draw -> Game:draw -> draw_scene -> draw_bridges/draw_tile/collect_items
                         -> draw_hud -> shader/fade/pause overlays
  love.resize -> update_layout

Board and quilt events:
  Board on_event callback -> Game:on_event -> Audio/Effects/Tween
  Board level event -> complete_timer/card flip -> Game:update -> next_level

Input flow:
  key/gamepad/pinch -> shift_up -> Board:shift
  mouse wheel -> bounded grid zoom
  key/gamepad pause -> toggle_pause
  mouse/touch -> pointer -> input_vector -> Board:steer
  paused R key -> new_maze -> next_level
]]

local json = require("json")
local Board = require("board")
local Effects = require("effects")
local Audio = require("audio")
local Tween = require("tween")
local MazeStates = require("maze_states")

local Game = {}
Game.__index = Game

local COMMENTS = {
  book = "found a good book",
  snake = "snaek!",
  cheese = "nice, cheese",
  mouse = "give a mouse a cookie...",
  collision = "pinball!",
}
local COMPLETE_DELAY = 1.2
local STACK_SIZE = 10
local BOOK_SIZE = 16
local QUILT_GRID = 3
local MAX_COMPLETED_SHEETS = 6
local FACING_ROWS = { down = 0, left = 1, right = 2, up = 3 }
local PAPER = { 0.93, 0.89, 0.82 }
local MIN_ZOOM, MAX_ZOOM, ZOOM_STEP = 0.7, 2, 0.15
local TUTORIAL_DURATION, BOOK_TUTORIAL_AT, SHIFT_TUTORIAL_AT = 30, 15, 20

local function read_config()
  local contents, err = love.filesystem.read("init.json")
  assert(contents, "Unable to read init.json: " .. tostring(err))
  return json.decode(contents)
end

local function load_image(path)
  local image = love.graphics.newImage(path)
  image:setFilter("nearest", "nearest")
  return image
end

local function hsv(h, s, v)
  local i = math.floor(h * 6)
  local f = h * 6 - i
  local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
  local r, g, b = ({ v, q, p, p, t, v })[i % 6 + 1], ({ t, v, v, q, p, p })[i % 6 + 1],
      ({ p, p, t, v, v, q })[i % 6 + 1]
  return { r, g, b }
end

local function mix(a, b, amount)
  return { a[1] + (b[1] - a[1]) * amount, a[2] + (b[2] - a[2]) * amount, a[3] + (b[3] - a[3]) * amount }
end

local function rounded(x, y, w, h, radius)
  love.graphics.rectangle("fill", x, y, w, h, radius, radius)
end

local function grid(sheet_image, width, height, columns, rows)
  local quads = {}
  for row = 0, rows - 1 do
    quads[row] = {}
    for column = 0, columns - 1 do
      quads[row][column] = love.graphics.newQuad(column * width, row * height, width, height,
        sheet_image:getDimensions())
    end
  end
  return quads
end

function Game.new(config_override)
  local self = setmetatable({}, Game)
  self.config = config_override or read_config()
  self.seed = self.config.seed or love.math.random(1, 1000000)
  self.level_number, self.score = 0, 0
  self.tutorial, self.stack = true, {}
  self.maze_states = MazeStates.new()
  if self.maze_states then
    local saved = love.filesystem.read("maze_states.json")
    if saved then self.maze_states:from_json(saved) end
  end
  self.state_images = {}
  self.quilt_states = {}
  self.completed_quilts = {}
  self.pending_completed_quilt = nil
  self.stack_drop, self.stack_settle = 0, 0
  self.current_maze_state = nil
  self.camera_x, self.camera_y = 0, 0
  self.zoom = 1
  self.shader_actions = self.config.shader_actions or { 1, 2, 3 }
  self.time, self.fade, self.pulse, self.pulse_origin = 0, 0, 1, { 0.5, 0.5 }
  self.paused, self.hint_time = false, 9
  self.tutorial_active, self.tutorial_time = true, 0
  self.pointer, self.touches = nil, {}
  self.player_trail, self.trail_timer = {}, 0
  self.tweens, self.effects = Tween.new(), Effects.new()

  self.font = love.graphics.newFont(self.config.fonts[1], 16)
  self.big_font = love.graphics.newFont(self.config.fonts[1], 30)
  love.graphics.setFont(self.font)

  self.player_image = load_image(self.config.player)
  local pw, ph = self.player_image:getDimensions()
  self.player_frame = { w = pw / 3, h = ph / 4 }
  self.player_quads = grid(self.player_image, pw / 3, ph / 4, 3, 4)
  self.mouse_image = load_image(self.config.mouse_spritesheet)
  self.mouse_quads = grid(self.mouse_image, 32, 32, 3, 4)
  self.snake_image = load_image(self.config.snake_spritesheet)
  self.snake_quads = grid(self.snake_image, 32, 32, 10, 1)
  self.book_image = load_image(self.config.books)
  self.book_quads = grid(self.book_image, BOOK_SIZE, BOOK_SIZE,
    self.book_image:getWidth() / BOOK_SIZE, self.book_image:getHeight() / BOOK_SIZE)
  self.cheese_image = load_image(self.config.cheese_spritesheet)
  self.cheese_quad = love.graphics.newQuad(16, 96, 16, 16, self.cheese_image:getDimensions())
  self.publisher_icon = load_image(self.config.publisher_icon)

  local ok, shader = pcall(function()
    return love.graphics.newShader(assert(love.filesystem.read(self.config.shader)))
  end)
  self.shader = ok and shader or nil
  local cover_source, cover_error =
      love.filesystem.read(self.config.cover_shader or "Shaders/cover.fs.glsl")
  assert(cover_source, "Unable to read cover shader: " .. tostring(cover_error))
  local cover_ok, cover_shader = pcall(love.graphics.newShader, cover_source)
  assert(cover_ok, "Unable to compile cover shader: " .. tostring(cover_shader))
  self.cover_shader = cover_shader
  local flame_source, flame_error = love.filesystem.read(self.config.flame_shader)
  assert(flame_source, "Unable to read flame shader: " .. tostring(flame_error))
  local flame_ok, flame_shader = pcall(love.graphics.newShader, flame_source)
  assert(flame_ok, "Unable to compile flame shader: " .. tostring(flame_shader))
  self.flame_shader = flame_shader
  self.audio = Audio.new({
    audio_volume = self.config.audio_volume,
    boink = self.config.boink,
    music = self.config.music
  })

  self:next_level()
  return self
end

function Game:commit_completed_quilt()
  local completed = self.pending_completed_quilt
  if not completed then return false end
  self.completed_quilts[#self.completed_quilts + 1] = completed
  while #self.completed_quilts > MAX_COMPLETED_SHEETS do
    table.remove(self.completed_quilts, 1)
  end
  self.pending_completed_quilt = nil
  return true
end

function Game:create_board(number)
  local rows = math.min(10, 5 + number)
  local columns = rows + 2
  return Board.new({
    rows = rows * QUILT_GRID, columns = columns * QUILT_GRID,
    seed = self.seed + number * 7919,
    brush_radii = self.config.brush_radii,
    on_event = function(...) self:on_event(...) end,
  })
end

function Game:fill_stack()
  while #self.stack < STACK_SIZE do
    self.stack[#self.stack + 1] = self:create_board(self.level_number + #self.stack)
  end
end

function Game:start_game()
  if not self.tutorial then return end
  self.tutorial = false
  self.tutorial_active = false
  self.tutorial_time = 0
  self.pointer, self.touches = nil, {}
  self:fill_stack()
end

function Game:next_level()
  local stacked = self:commit_completed_quilt()
  local score = self.board and self.board.score or self.score
  if #self.stack > 0 then table.remove(self.stack, 1) end
  self.level_number = self.level_number + 1
  if #self.stack == 0 then self.stack[1] = self:create_board(self.level_number) end
  self.board = self.stack[1]
  self.board.score = score
  self.score = score
  if not self.tutorial then self:fill_stack() end
  local rows = math.min(10, 5 + self.level_number)
  local columns = rows + 2
  local seed = self.seed + self.level_number * 7919
  self.state_images = {}
  self.quilt_states = {}
  if self.maze_states then
    for index = 1, QUILT_GRID * QUILT_GRID do
      local action_id = self.shader_actions[((self.level_number + index - 2) % #self.shader_actions) + 1]
      local args = ("--rows=%d --columns=%d --algo=dfs -s %d -d -o PNG --base64")
          :format(rows, columns, seed + (index - 1) * 104729)
      local epoch = os.time() + self.level_number + index / 100
      local entry = self.maze_states:put_maze(args, epoch, { action_id })
      assert(entry, "MazeStates could not generate PNG level: " .. args)
      self.quilt_states[#self.quilt_states + 1] = entry
    end
    love.filesystem.write("maze_states.json", self.maze_states:to_json(2))
  end
  self.current_maze_state = self.quilt_states[1]
  self.quilt_cell_rows, self.quilt_cell_columns = rows, columns
  self.player_trail, self.trail_timer = {}, 0
  self:apply_state_shader_action()
  self.complete_timer = nil
  self.pointer, self.touches = nil, {}
  self.stack_settle = 0
  self.stack_drop = stacked and 1 or 0
  self:update_layout(true)
  if stacked then self.tweens:to(self, "stack_drop", 0, 0.65, "outBack") end
end

function Game:update_layout(reset_camera)
  local width, height = love.graphics.getDimensions()
  local board = self.board
  local top = 56
  local bottom = 96
  local available_height = height - top - bottom
  local base_tile = math.min(width * 0.86 / self.quilt_cell_columns,
    available_height * 0.86 / self.quilt_cell_rows, 72)
  local tile = math.max(8, math.floor(base_tile * self.zoom))
  local card_w = tile * self.quilt_cell_columns
  local card_h = tile * self.quilt_cell_rows
  local world_w, world_h = card_w * QUILT_GRID, card_h * QUILT_GRID
  self.quilt_metrics = {
    grid = QUILT_GRID,
    card_w = card_w,
    card_h = card_h,
    world_w = world_w,
    world_h = world_h,
    top = top,
    available_height = available_height,
    base_x = world_w < width and math.floor((width - world_w) / 2) or 0,
    base_y = world_h < available_height
        and math.floor(top + (available_height - world_h) / 2) or top,
  }
  if reset_camera then self.camera_x, self.camera_y = 0, 0 end
  self.layout = {
    tile = tile,
    gap = math.max(3, math.floor(tile * 0.16)),
    depth = math.max(3, tile * 0.14),
    tile_x = world_w / board.columns,
    tile_y = world_h / board.rows,
    ox = self.quilt_metrics.base_x - self.camera_x,
    oy = self.quilt_metrics.base_y - self.camera_y,
  }
  if not self.canvas or self.canvas:getWidth() ~= width or self.canvas:getHeight() ~= height then
    self.canvas = love.graphics.newCanvas(width, height)
  end
  self.backdrop = love.graphics.newMesh({
    { 0,     0,      0, 0, 1.00, 0.91, 0.78, 1 }, { width, 0, 0, 0, 1.00, 0.91, 0.78, 1 },
    { width, height, 0, 0, 0.90, 0.68, 0.66, 1 }, { 0, height, 0, 0, 0.90, 0.68, 0.66, 1 },
  }, "fan")
  self:update_camera(0, true)
end

function Game:update_camera(dt, snap)
  local metrics = self.quilt_metrics
  if not metrics then return end
  local width = love.graphics.getWidth()
  local player = self.board.player
  local player_x = (player.x - 0.5) * self.layout.tile_x
  local player_y = (player.y - 0.5) * self.layout.tile_y
  local max_x = math.max(0, metrics.world_w - width)
  local max_y = math.max(0, metrics.world_h - metrics.available_height)
  local target_x = math.max(0, math.min(max_x, player_x - width * 0.5))
  local target_y = math.max(0, math.min(max_y, player_y - metrics.available_height * 0.5))
  local blend = snap and 1 or 1 - math.exp(-7 * dt)
  self.camera_x = self.camera_x + (target_x - self.camera_x) * blend
  self.camera_y = self.camera_y + (target_y - self.camera_y) * blend
  self.layout.ox = metrics.base_x - self.camera_x
  self.layout.oy = metrics.base_y - self.camera_y
end

function Game:set_zoom(zoom)
  local next_zoom = math.max(MIN_ZOOM, math.min(MAX_ZOOM, zoom))
  if math.abs(next_zoom - self.zoom) < 1e-9 then return false end
  self.zoom = next_zoom
  self:update_layout()
  return true
end

function Game:grid_to_pixel(x, y)
  local L = self.layout
  return L.ox + (x - 0.5) * (L.tile_x or L.tile),
      L.oy + (y - 0.5) * (L.tile_y or L.tile)
end

function Game:tile_color(tile)
  return hsv((0.55 + tile.distance / self.board.max_distance * 0.9) % 1, 0.42, 0.97)
end

function Game:record_maze_action(action_id)
  if not (self.maze_states and self.current_maze_state) then return end
  local actions = {}
  for _, id in ipairs(self.current_maze_state.actions) do
    if id ~= action_id then actions[#actions + 1] = id end
  end
  actions[#actions + 1] = action_id
  if self.maze_states:update(self.current_maze_state.b64, self.current_maze_state.epoch, actions) then
    self.current_maze_state.actions = actions
    love.filesystem.write("maze_states.json", self.maze_states:to_json(2))
  end
end

function Game:apply_state_shader_action()
  if not self.current_maze_state then return end
  local action = self.current_maze_state.actions[1]
  if action == MazeStates.ACTION.FADE_IN then
    self.fade = 0.35
    self.tweens:to(self, "fade", 0, 0.8, "inOutQuad")
  elseif action == MazeStates.ACTION.SLIDE then
    self.pulse_origin = { 0.15, 0.5 }
    self.pulse = 0.7
    self.tweens:to(self, "pulse", 0.2, 0.7, "inOutQuad")
  elseif action == MazeStates.ACTION.FLAME then
    self.pulse_origin = { 0.5, 0.5 }
    self.pulse = 1
  end
end

function Game:on_event(name, tile, combo, points)
  self.score = self.board.score
  local x, y = self:grid_to_pixel(tile.column, tile.row)
  local color = self:tile_color(tile)
  local width, height = love.graphics.getDimensions()
  if name == "tile" then
    self.audio:play("tile", combo)
    self.effects:burst(x, y, color, 10)
    self.effects:shake(1.5)
    self.pulse, self.pulse_origin = 0, { x / width, y / height }
    self.tweens:to(self, "pulse", 1, 0.9, "linear")
    self.effects:text("+" .. (points or Board.POINTS.tile), x - 10, y - 20, { 1, 1, 1 })
    return
  end
  if name == "collision" then
    self.effects:shake(3)
    self.effects:burst(x, y, { 1, 0.45, 0.18 }, 8, 150)
    self.effects:text(COMMENTS.collision, x - 28, y - 28, { 1, 0.7, 0.4 })
    return
  end
  self.audio:play(name)
  if name == "level" then
    self:record_maze_action(MazeStates.ACTION.SOLVED)
    if #self.quilt_states > 0 then
      local states = {}
      for index, entry in ipairs(self.quilt_states) do states[index] = entry end
      self.pending_completed_quilt = {
        level_number = self.level_number,
        states = states,
      }
    end
    self.stack_settle = 0
    self.tweens:to(self, "stack_settle", 1, 0.7, "inOutQuad")
    self.complete_timer = COMPLETE_DELAY
    self.effects:flash(0.8, { 1, 0.95, 0.7 })
    self.effects:burst(width / 2, height / 2, { 1, 0.85, 0.4 }, 120, 260)
    self.tweens:to(self, "fade", 1, 0.6, "inOutQuad", COMPLETE_DELAY - 0.6)
    return
  end
  self.effects:text(COMMENTS[name], x - 40, y - 34, { 1, 0.95, 0.6 })
  self.effects:text("+" .. (points or Board.POINTS[name]), x - 10, y - 8, { 1, 0.85, 0.3 })
  self.effects:burst(x, y, { 1, 0.9, 0.5 }, name == "cheese" and 40 or 20, 130)
  if name == "cheese" then
    self.effects:flash(0.5, { 1, 0.9, 0.5 })
    self.effects:text(COMMENTS.mouse, x - 70, y - 54, { 1, 1, 1 })
  end
end

function Game:progress_bar_bounds()
  local width = love.graphics.getWidth()
  local height = love.graphics.getHeight()
  local bar_w = math.min(520, width * 0.62)
  return math.floor((width - bar_w) / 2), height - 56, bar_w, 28
end

function Game:shift_up()
  if self.tutorial_active or self.tutorial or self.paused or self.complete_timer then return end
  local shifted, book = self.board:shift()
  if shifted then
    self.last_shift_book = book
    self.audio:play("shift", self.board.radius_index)
    self:record_maze_action(MazeStates.ACTION.SHIFT)
    if self.current_maze_state and self.current_maze_state.actions then
      local action_id = self.current_maze_state.actions[1]
      self.pulse = action_id == MazeStates.ACTION.FLAME and 0.45 or 0.8
    end
    self.hint_time = 0
    local x, y = self:grid_to_pixel(self.board.player.x, self.board.player.y)
    self.effects:burst(x, y, { 1, 1, 1 }, 8, 60)
    local bar_x, bar_y, bar_w = self:progress_bar_bounds()
    local progress = self.board:progress()
    self.effects:flame_burst(bar_x + bar_w * progress, bar_y + 18,
      math.max(16, bar_w * progress), progress)
    return true
  end
  if not self.board.complete then
    local x, y = self:grid_to_pixel(self.board.player.x, self.board.player.y)
    self.effects:text("Find a book to Shift", x - 72, y - 38, { 1, 0.78, 0.32 })
  end
  return false
end

function Game:input_vector()
  local dx, dy = 0, 0
  if love.keyboard.isDown("left", "a") then dx = dx - 1 end
  if love.keyboard.isDown("right", "d") then dx = dx + 1 end
  if love.keyboard.isDown("up", "w") then dy = dy - 1 end
  if love.keyboard.isDown("down", "s") then dy = dy + 1 end
  for _, joystick in ipairs(love.joystick.getJoysticks()) do
    if joystick:isGamepad() then
      dx = dx + joystick:getGamepadAxis("leftx") + (joystick:isGamepadDown("dpright") and 1 or 0)
          - (joystick:isGamepadDown("dpleft") and 1 or 0)
      dy = dy + joystick:getGamepadAxis("lefty") + (joystick:isGamepadDown("dpdown") and 1 or 0)
          - (joystick:isGamepadDown("dpup") and 1 or 0)
    end
  end
  if self.pointer then
    local L, player = self.layout, self.board.player
    local px, py = self:grid_to_pixel(player.x, player.y)
    local ox, oy = self.pointer.x - px, self.pointer.y - py
    local distance = math.sqrt(ox * ox + oy * oy)
    -- Ease off near the pointer so the painter settles on it instead of jittering.
    local strength = math.min(1, distance / L.tile)
    if distance > 4 then dx, dy = dx + ox / distance * strength, dy + oy / distance * strength end
  end
  if math.abs(dx) < 0.2 and math.abs(dy) < 0.2 then return 0, 0 end
  return dx, dy
end

function Game:update(dt)
  self.audio:update(dt)
  if self.tutorial_active or self.tutorial then
    if self.tutorial_active then
      self.tutorial_time = (self.tutorial_time + dt) % TUTORIAL_DURATION
    end
    return
  end
  if self.paused then return end
  self.time = self.time + dt
  self.hint_time = self.hint_time - dt
  self.tweens:update(dt)
  self.effects:update(dt)

  for index = #self.player_trail, 1, -1 do
    local point = self.player_trail[index]
    point.age = point.age + dt
    if point.age >= point.life then table.remove(self.player_trail, index) end
  end
  self.trail_timer = self.trail_timer - dt
  local player = self.board.player
  if player.moving and self.trail_timer <= 0 then
    self.player_trail[#self.player_trail + 1] = {
      x = player.x,
      y = player.y,
      speed = player.speed_ratio or 0,
      age = 0,
      life = 0.5,
    }
    self.trail_timer = 1 / 60
  end

  if self.complete_timer then
    self.board.tweens:update(dt)
    self.complete_timer = self.complete_timer - dt
    if self.complete_timer <= 0 then
      self:next_level()
    end
  else
    self.board:steer(self:input_vector())
    self.board:update(dt)
  end
  self:update_camera(dt)
end

function Game:draw_item(image, quad, frame_w, frame_h, x, y, size, flip, scale_extra)
  local scale = size / frame_h * (scale_extra or 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(image, quad, x, y, 0, flip and -scale or scale, scale, frame_w / 2, frame_h)
end

function Game:draw_tile(tile)
  local L = self.layout
  local size = L.tile - L.gap
  local cx, gy = self:grid_to_pixel(tile.column, tile.row)
  local lift = tile.lift * L.depth
  local s = size * (1 + (tile.done and 0.1 * math.sin(math.pi * tile.shine) or 0))
  local thick, cy, corner = L.depth * 0.5, gy - lift, size * 0.2
  local color = self:tile_color(tile)

  love.graphics.setColor(0.25, 0.12, 0.15, 0.18)
  rounded(cx - s / 2 + 2, gy - s / 2 + thick + 3, s, s, corner)
  love.graphics.setColor(tile.done and mix(color, { 0, 0, 0 }, 0.3) or { 0.74, 0.68, 0.62 })
  rounded(cx - s / 2, cy - s / 2 + thick, s, s + lift, corner)
  love.graphics.setColor(PAPER)
  rounded(cx - s / 2, cy - s / 2, s, s, corner)
  if tile.paint > 0 then
    local blob = s * math.sqrt(tile.paint)
    love.graphics.setColor(color[1], color[2], color[3], 0.95)
    rounded(cx - blob / 2, cy - blob / 2, blob, blob, corner * math.sqrt(tile.paint))
  end
  if tile.collision and not tile.done then
    local pin = s * 0.22
    love.graphics.setColor(0.22, 0.08, 0.04, 0.55)
    love.graphics.circle("fill", cx + 1, cy - lift + 2, pin)
    love.graphics.setColor(1, 0.42, 0.16, 0.95)
    love.graphics.circle("fill", cx, cy - lift, pin * 0.72)
    love.graphics.setColor(1, 0.86, 0.42, 1)
    love.graphics.circle("fill", cx - pin * 0.16, cy - lift - pin * 0.16, pin * 0.24)
  end
  if tile.done then
    love.graphics.setColor(1, 1, 1, 0.3)
    rounded(cx - s / 2 + 3, cy - s / 2 + 3, s - 6, s * 0.14, 2)
    if tile.shine < 1 then
      love.graphics.setColor(1, 1, 1, 0.7 * (1 - tile.shine))
      rounded(cx - s / 2, cy - s / 2, s, s, corner)
    end
  end
end

function Game:draw_bridges()
  local L, board = self.layout, self.board
  local size = L.tile - L.gap
  for id = 0, board.total - 1 do
    local a, links = board.tiles[id], board.cells[id].links
    local ax, ay = self:grid_to_pixel(a.column, a.row)
    for _, name in ipairs({ "right", "down" }) do
      local other = links[name] and board.tiles[links[name]]
      if other then
        local source = (a.done and a) or (other.done and other) or nil
        love.graphics.setColor(source and mix(self:tile_color(source), PAPER, 0.35) or { 0.86, 0.80, 0.73 })
        if name == "right" then
          love.graphics.rectangle("fill", ax + size / 2 - 2, ay - size * 0.2, L.gap + 4, size * 0.4)
        else
          love.graphics.rectangle("fill", ax - size * 0.2, ay + size / 2 - 2, size * 0.4, L.gap + 4)
        end
      end
    end
  end
end

function Game:collect_items(board, include_player)
  local L, items = self.layout, {}
  board = board or self.board
  include_player = include_player ~= false
  for _, tile in pairs(board.tiles) do
    if tile.done and tile.reveal > 0 then
      local x, y = self:grid_to_pixel(tile.column, tile.row)
      local bob = math.sin(self.time * 3 + tile.id) * 2
      local top = y - tile.lift * L.depth
      if tile.kind == "book" then
        items[#items + 1] = {
          y = y,
          draw = function()
            self:draw_item(self.book_image, self.book_quads[math.floor(tile.book / 8)][tile.book % 8],
              BOOK_SIZE, BOOK_SIZE, x, top + L.tile * 0.2 + bob, L.tile * 0.55, false, tile.reveal)
          end
        }
      elseif tile.kind == "cheese" then
        items[#items + 1] = {
          y = y,
          draw = function()
            self:draw_item(self.cheese_image, self.cheese_quad, 16, 16, x, top + L.tile * 0.2 + bob,
              L.tile * 0.55, false, tile.reveal)
          end
        }
      end
    end
  end
  for _, body in ipairs(board.wanderers) do
    local x, y = self:grid_to_pixel(body.x, body.y)
    items[#items + 1] = {
      y = y,
      draw = function()
        if body.kind == "mouse" then
          local quad = self.mouse_quads[FACING_ROWS[body.facing]][math.floor(self.time * 8) % 3]
          self:draw_item(self.mouse_image, quad, 32, 32, x, y + L.tile * 0.35, L.tile * 0.8)
        else
          local quad = self.snake_quads[0][math.floor(self.time * 8) % 10]
          self:draw_item(self.snake_image, quad, 32, 32, x, y + L.tile * 0.4, L.tile * 0.9, body.facing == "left")
        end
      end
    }
  end
  if include_player then
    local player = board.player
    local px, py = self:grid_to_pixel(player.x, player.y)
    items[#items + 1] = {
      y = py + 1,
      draw = function()
        local frame = player.moving and math.floor(self.time * 10) % 3 or 1
        local quad = self.player_quads[FACING_ROWS[player.facing]][frame]
        self:draw_item(self.player_image, quad, self.player_frame.w, self.player_frame.h,
          px, py + L.tile * 0.4, L.tile * 0.95)
      end
    }
  end
  table.sort(items, function(a, b) return a.y < b.y end)
  return items
end

function Game:state_image(entry)
  local cached = self.state_images[entry.b64]
  if cached then return cached end
  local png = love.data.decode("data", "base64", entry.b64)
  local image = love.graphics.newImage(love.image.newImageData(png))
  image:setFilter("nearest", "nearest")
  self.state_images[entry.b64] = image
  return image
end

function Game:draw_state_quilt()
  local metrics = self.quilt_metrics
  local plate_x, plate_y = self.layout.ox - 14, self.layout.oy - 14
  local plate_w, plate_h = metrics.world_w + 28, metrics.world_h + 28
  local shake_x, shake_y = self.effects:shake_offset()
  love.graphics.push()
  love.graphics.translate(shake_x, shake_y)
  for index = #self.stack, 2, -1 do
    local offset = (index - 1) * 3
    local shade = (index - 2) / STACK_SIZE
    love.graphics.setColor(0.55, 0.40, 0.32)
    rounded(plate_x + offset, plate_y + offset, plate_w, plate_h, 18)
    love.graphics.setColor(0.93 - shade * 0.12, 0.89 - shade * 0.12, 0.82 - shade * 0.12)
    rounded(plate_x + offset + 3, plate_y + offset + 3, plate_w - 6, plate_h - 6, 15)
  end

  if #self.quilt_states == 0 then
    self:draw_bridges()
    for row = 1, self.board.rows do
      for column = 1, self.board.columns do
        self:draw_tile(self.board.tiles[(row - 1) * self.board.columns + column - 1])
      end
    end
    for _, item in ipairs(self:collect_items()) do item.draw() end
    love.graphics.pop()
    return
  end

  local metrics = self.quilt_metrics
  self.quilt_cards = {}
  love.graphics.push()
  if self.complete_timer then
    local progress = 1 - self.complete_timer / COMPLETE_DELAY
    local flip = math.max(0, (progress - 0.25) / 0.75)
    local cx, cy = plate_x + plate_w / 2, plate_y + plate_h / 2
    love.graphics.translate(cx, cy - flip * plate_h)
    love.graphics.rotate(-flip * 0.18)
    love.graphics.scale(1 - flip * 0.15, math.max(0.001, math.cos(flip * math.pi / 2)))
    love.graphics.translate(-cx, -cy)
  end

  for index, entry in ipairs(self.quilt_states) do
    local gx = (index - 1) % metrics.grid
    local gy = math.floor((index - 1) / metrics.grid)
    local card = {
      entry = entry,
      x = self.layout.ox + gx * metrics.card_w,
      y = self.layout.oy + gy * metrics.card_h,
      w = metrics.card_w,
      h = metrics.card_h,
    }
    self.quilt_cards[#self.quilt_cards + 1] = card
    local image = self:state_image(entry)
    local image_w, image_h = image:getDimensions()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image, card.x, card.y, 0, card.w / image_w, card.h / image_h)
  end

  self:draw_cover()
  for _, tile in pairs(self.board.tiles) do
    if tile.collision and not tile.done then
      local cx, cy = self:grid_to_pixel(tile.column, tile.row)
      local pin = (self.layout.tile - self.layout.gap) * 0.22
      love.graphics.setColor(0.22, 0.08, 0.04, 0.55)
      love.graphics.circle("fill", cx + 1, cy + 2, pin)
      love.graphics.setColor(1, 0.42, 0.16, 0.95)
      love.graphics.circle("fill", cx, cy, pin * 0.72)
      love.graphics.setColor(1, 0.86, 0.42, 1)
      love.graphics.circle("fill", cx - pin * 0.16, cy - pin * 0.16, pin * 0.24)
    end
  end
  for _, item in ipairs(self:collect_items()) do item.draw() end
  love.graphics.pop()
  love.graphics.pop()
end

function Game:begin_sheet_transform(offset_x, offset_y, scale, rotation)
  local metrics = self.quilt_metrics
  local center_x = self.layout.ox + metrics.world_w / 2
  local center_y = self.layout.oy + metrics.world_h / 2
  love.graphics.push()
  love.graphics.translate(center_x + offset_x, center_y + offset_y)
  love.graphics.rotate(rotation)
  love.graphics.scale(scale)
  love.graphics.translate(-center_x, -center_y)
end

function Game:draw_sheet_backing(shadow_alpha)
  local metrics = self.quilt_metrics
  local x, y = self.layout.ox, self.layout.oy
  love.graphics.setColor(0.13, 0.08, 0.1, shadow_alpha)
  love.graphics.rectangle("fill", x + 7, y + 9, metrics.world_w, metrics.world_h, 4, 4)
  love.graphics.setColor(0.96, 0.92, 0.84, 1)
  love.graphics.rectangle("fill", x - 3, y - 3, metrics.world_w + 6, metrics.world_h + 6, 3, 3)
end

function Game:draw_quilt_images(states)
  local metrics = self.quilt_metrics
  for index, entry in ipairs(states) do
    local gx = (index - 1) % metrics.grid
    local gy = math.floor((index - 1) / metrics.grid)
    local image = self:state_image(entry)
    local image_w, image_h = image:getDimensions()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(image,
      self.layout.ox + gx * metrics.card_w,
      self.layout.oy + gy * metrics.card_h,
      0, metrics.card_w / image_w, metrics.card_h / image_h)
  end
end

function Game:draw_completed_stack()
  local count = #self.completed_quilts
  for index, completed in ipairs(self.completed_quilts) do
    local depth = count - index + 1
    local offset_x = (depth % 2 == 0 and -1 or 1) * depth * 2
    local offset_y = depth * math.max(5, self.layout.tile * 0.1)
    local scale = 1 - depth * 0.008
    local rotation = (depth % 2 == 0 and -1 or 1) * depth * 0.0025
    self:begin_sheet_transform(offset_x, offset_y, scale, rotation)
    self:draw_sheet_backing(0.12 + depth * 0.015)
    self:draw_quilt_images(completed.states)
    love.graphics.setColor(0.28, 0.16, 0.2, 0.35)
    love.graphics.setLineWidth(1)
    love.graphics.rectangle("line", self.layout.ox, self.layout.oy,
      self.quilt_metrics.world_w, self.quilt_metrics.world_h)
    love.graphics.pop()
  end
end

function Game:draw_scene()
  local width, height = love.graphics.getDimensions()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(self.backdrop)
  self:draw_completed_stack()
  local drop_y = -height * 0.12 * self.stack_drop
  local settle_y = math.max(4, self.layout.tile * 0.08) * self.stack_settle
  local scale = 1 + self.stack_drop * 0.025 - self.stack_settle * 0.006
  self:begin_sheet_transform(0, drop_y + settle_y, scale, self.stack_settle * 0.002)
  self:draw_sheet_backing(0.2)
  self:draw_state_quilt()
  love.graphics.pop()
  self.effects:draw()
  self.effects:draw_flash(width, height)
end

function Game:update_cover_mask()
  local board = self.board
  if not self.cover_data or self.cover_board ~= board then
    self.cover_board = board
    self.cover_data = love.image.newImageData(board.columns, board.rows, "rgba8")
    self.cover_image = love.graphics.newImage(self.cover_data)
    self.cover_image:setFilter("linear", "linear")
    self.cover_image:setWrap("clamp", "clamp")
  end
  for _, tile in pairs(board.tiles) do
    local paint = tile.done and 1 or math.min(1, tile.paint)
    self.cover_data:setPixel(tile.column - 1, tile.row - 1, paint, 0, 0, 1)
  end
  self.cover_image:replacePixels(self.cover_data)
end

-- Paper cover over the background; painted tiles are cut out with soft edges.
function Game:draw_cover()
  if not self.cover_shader then return end
  self:update_cover_mask()
  local L, metrics, player = self.layout, self.quilt_metrics, self.board.player
  local shader = self.cover_shader
  love.graphics.setShader(shader)
  shader:send("mask", self.cover_image)
  shader:send("world_origin", { L.ox, L.oy })
  shader:send("world_size", { metrics.world_w, metrics.world_h })
  shader:send("mask_size", { self.board.columns, self.board.rows })
  shader:send("velocity", { player.vx or 0, player.vy or 0 })
  shader:send("time", self.time)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.rectangle("fill", L.ox, L.oy, metrics.world_w, metrics.world_h)
  love.graphics.setShader()
end

function Game:draw_amazing_overlay()
  if not self.quilt_cards or #self.quilt_cards == 0 then return end
  local width, height = love.graphics.getDimensions()
  love.graphics.setBlendMode("add")

  for _, point in ipairs(self.player_trail) do
    local x, y = self:grid_to_pixel(point.x, point.y)
    local alpha = (1 - point.age / point.life) * (0.12 + point.speed * 0.32)
    love.graphics.setColor(0.18, 0.85, 1, alpha)
    love.graphics.circle("fill", x, y, 3 + point.speed * 7)
  end

  for index, card in ipairs(self.quilt_cards) do
    local phase = 0.5 + 0.5 * math.sin(self.time * 2.2 + index)
    local cyan = index % 2 == 0
    love.graphics.setColor(cyan and 0.12 or 0.65,
      cyan and 0.72 or 0.12,
      cyan and 0.78 or 0.48,
      0.12 + phase * 0.12)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", card.x + 2, card.y + 2, card.w - 4, card.h - 4)
  end

  local player = self.board.player
  local px, py = self:grid_to_pixel(player.x, player.y)
  for ring = 1, 3 do
    local radius = 10 + ring * 8 + 6 * math.sin(self.time * 5)
    love.graphics.setColor(0.35, 1, 0.55, 0.22 / ring)
    love.graphics.setLineWidth(3 - ring * 0.5)
    love.graphics.circle("line", px, py, radius)
  end

  local goal_column, goal_distance = 1, -1
  for _, tile in pairs(self.board.tiles) do
    if tile.distance > goal_distance then
      goal_distance = tile.distance
      goal_column = tile.column
    end
  end
  local gx, gy = self:grid_to_pixel(goal_column, self.board.goal_row)
  local phase = (self.time * 0.24) % 1
  love.graphics.setColor(1, 0.48, 0.12, 0.34 * (1 - phase))
  love.graphics.setLineWidth(4)
  love.graphics.circle("line", gx, gy, 12 + phase * math.min(width, height) * 0.32)

  love.graphics.setBlendMode("alpha")
  love.graphics.setColor(1, 1, 1, 1)
end

function Game:draw_hud()
  local width, height = love.graphics.getDimensions()
  local board = self.board
  love.graphics.setFont(self.big_font)
  love.graphics.setColor(0.3, 0.17, 0.22)
  love.graphics.print(("%d"):format(board.score), 16, 8)
  love.graphics.setFont(self.font)
  love.graphics.print(("Diorama %d  |  %d stacked"):format(self.level_number, #self.stack),
    16 + self.big_font:getWidth(tostring(board.score)) + 14, 20)
  local shift_label = ("Shifts: %d"):format(board:shift_count())
  love.graphics.setColor(board:shift_count() > 0 and { 0.72, 0.2, 0.5 } or { 0.42, 0.3, 0.34 })
  love.graphics.print(shift_label, width - self.font:getWidth(shift_label) - 16, 16)
  if board.combo_multiplier > 1.01 then
    love.graphics.setColor(0.9, 0.22, 0.58)
    love.graphics.print(("x%.1f"):format(board.combo_multiplier), width - 72, 40)
  end

  function Game:draw_tutorial()
    local width, height = love.graphics.getDimensions()
    local phase = self.tutorial_time
    local panel_w = math.min(680, width - 48)
    local panel_h = math.min(330, height - 120)
    local panel_x = (width - panel_w) / 2
    local panel_y = math.max(40, (height - panel_h) / 2 - 20)
    local pulse = 0.5 + 0.5 * math.sin(self.tutorial_time * 4)

    love.graphics.setColor(0.12, 0.06, 0.1, 0.82)
    love.graphics.rectangle("fill", 0, 0, width, height)
    love.graphics.setColor(0.98, 0.91, 0.78, 0.96)
    rounded(panel_x, panel_y, panel_w, panel_h, 18)

    local icon_size = math.min(72, math.max(48, panel_h * 0.2))
    local side_space = panel_x
    local publisher_x, publisher_y, publisher_w
    if side_space >= 150 then
      publisher_w = math.min(132, side_space - 18)
      publisher_x = (side_space - publisher_w) / 2
      publisher_y = math.max(14, panel_y + 12)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(self.publisher_icon, publisher_x + (publisher_w - icon_size) / 2,
        publisher_y, 0,
        icon_size / self.publisher_icon:getWidth(),
        icon_size / self.publisher_icon:getHeight())
      love.graphics.setColor(0.98, 0.91, 0.78, 0.92)
      love.graphics.printf("Flips and Ale gamedev - Shift Happens",
        publisher_x, publisher_y + icon_size + 8, publisher_w, "center")
    else
      icon_size = math.min(icon_size, 56)
      publisher_w = math.min(260, panel_w - icon_size - 20)
      publisher_x = panel_x + 14
      publisher_y = math.max(10, panel_y - icon_size - 12)
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(self.publisher_icon, publisher_x, publisher_y, 0,
        icon_size / self.publisher_icon:getWidth(),
        icon_size / self.publisher_icon:getHeight())
      love.graphics.setColor(0.98, 0.91, 0.78, 0.92)
      love.graphics.printf("Flips and Ale gamedev - Shift Happens",
        publisher_x + icon_size + 10, publisher_y + 8, publisher_w, "left")
    end

    love.graphics.setColor(0.3, 0.17, 0.22)
    love.graphics.setFont(self.big_font)
    local title = phase < BOOK_TUTORIAL_AT and "Paint the Quilt"
        or phase < SHIFT_TUTORIAL_AT and "Collect Books"
        or "Shift the Quilt"
    love.graphics.printf(title,
      panel_x + 28, panel_y + 28, panel_w - 56, "center")
    love.graphics.setFont(self.font)

    local message
    if phase < 5 then
      message = "Move across the grid with WASD, the arrow keys, a stick, or the pointer."
    elseif phase < 10 then
      message = "Your brush paints every tile you cross. Color spreading through a tile shows its progress."
    elseif phase < BOOK_TUTORIAL_AT then
      message = "Finish a tile to lift its paper cover, score points, and discover what is hidden below."
    elseif phase < SHIFT_TUTORIAL_AT then
      message = "Every book you uncover grants one Shift. Books stack in the order you find them."
    elseif phase < 25 then
      message = "Press Shift, E, Y, or Right Shoulder. Shifting uses your newest book and expands your brush."
    else
      message = "Each book-backed Shift fills a guaranteed section of the flame bar. Fill it to rebuild the quilt."
    end
    love.graphics.printf(message, panel_x + 50, panel_y + 92, panel_w - 100, "center")

    local demo_y = panel_y + panel_h - 112
    local tile_size = math.min(58, (panel_w - 150) / 5)
    local first_x = width / 2 - tile_size * 2.4
    local painted = phase < BOOK_TUTORIAL_AT and math.min(5, math.floor(phase / 2.4) + 1) or 5
    for index = 1, 5 do
      local x = first_x + (index - 1) * tile_size * 1.2
      local fill = index < painted and 1 or (index == painted and (phase * 1.8) % 1 or 0)
      love.graphics.setColor(PAPER)
      rounded(x, demo_y, tile_size, tile_size, 8)
      if fill > 0 then
        local color = hsv((0.55 + index * 0.13) % 1, 0.42, 0.97)
        local blob = tile_size * math.sqrt(fill)
        love.graphics.setColor(color)
        rounded(x + (tile_size - blob) / 2, demo_y + (tile_size - blob) / 2,
          blob, blob, 8 * math.sqrt(fill))
      end
    end
    if phase >= BOOK_TUTORIAL_AT then
      local book_x = first_x + 2 * tile_size * 1.2 + tile_size / 2
      local book_y = demo_y + tile_size / 2 - 5 * math.sin((phase - BOOK_TUTORIAL_AT) * 3)
      local book_scale = tile_size * 0.72 / BOOK_SIZE
      love.graphics.setColor(1, 1, 1, 1)
      love.graphics.draw(self.book_image, self.book_quads[0][0], book_x, book_y, 0,
        book_scale, book_scale, BOOK_SIZE / 2, BOOK_SIZE / 2)
    end

    local prompt = "Press any button to play"
    local prompt_w = self.font:getWidth(prompt) + 30
    local prompt_h = self.font:getHeight() + 18
    local prompt_x = width - prompt_w - 22
    local prompt_y = height - prompt_h - 20
    love.graphics.setColor(1, 0.58 + pulse * 0.2, 0.2, 0.88 + pulse * 0.12)
    rounded(prompt_x, prompt_y, prompt_w, prompt_h, 9)
    love.graphics.setColor(0.2, 0.08, 0.08)
    love.graphics.print(prompt, prompt_x + 15, prompt_y + 9)
  end

  local bar_x, bar_y, bar_w, bar_h = self:progress_bar_bounds()
  local progress = board:progress()
  love.graphics.setColor(0.3, 0.17, 0.22, 0.25)
  rounded(bar_x, bar_y, bar_w, bar_h, 8)
  if progress > 0 then
    love.graphics.setShader(self.flame_shader)
    self.flame_shader:send("time", self.time)
    self.flame_shader:send("intensity", progress)
    self.flame_shader:send("bar_origin", { bar_x, bar_y })
    self.flame_shader:send("bar_size", { bar_w, bar_h })
    love.graphics.setColor(1, 1, 1, 1)
    rounded(bar_x, bar_y, math.max(8, bar_w * progress), bar_h, 8)
    love.graphics.setShader()
  end
  local shift_steps = math.max(1, #board.radii - 1)
  for step = 1, shift_steps do
    local x = bar_x + bar_w * step / shift_steps
    love.graphics.setColor(1, 0.9, 0.65, step < shift_steps and 0.5 or 0.9)
    love.graphics.rectangle("fill", x - 1, bar_y + 4, 2, bar_h - 8)
  end

  if self.hint_time > 0 then
    love.graphics.setColor(0.3, 0.17, 0.22, math.min(1, self.hint_time))
    love.graphics.printf("Find books  ·  Travel right  ·  Shift: reveal  ·  Esc: pause",
      0, bar_y + bar_h + 6, width, "center")
  end
  if self.complete_timer then
    love.graphics.setFont(self.big_font)
    local scale = 1 + 0.05 * math.sin(self.time * 6)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("Flame full - rebuilding quilt!", 0, height / 2 - 20, width / scale, "center", 0, scale, scale)
    love.graphics.setFont(self.font)
  end
end

function Game:draw()
  local width, height = love.graphics.getDimensions()
  love.graphics.push("all")
  love.graphics.setCanvas(self.canvas)
  love.graphics.clear(0, 0, 0, 1)
  self:draw_scene()
  love.graphics.pop()

  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setBlendMode("alpha", "premultiplied")
  if self.shader then
    love.graphics.setShader(self.shader)
    self.shader:send("time", self.time)
    self.shader:send("pulse", self.pulse)
    self.shader:send("origin", self.pulse_origin)
    self.shader:send("aspect", width / height)
    self.shader:send("glow", self.complete_timer and 1 or 0)
    local board = self.board
    local player = board.player
    local player_x, player_y = self:grid_to_pixel(player.x, player.y)
    self.shader:send("player_pos", { player_x / width, player_y / height })
    local goal_x, goal_y = self:grid_to_pixel(board.goal_column, board.goal_row)
    self.shader:send("goal_pos", { goal_x / width, goal_y / height })
    local collisions = 0
    for _, tile in pairs(board.tiles) do
      if tile.collision and not tile.done then collisions = collisions + 1 end
    end
    self.shader:send("collision_count", collisions)
    self.shader:send("parallax", (player.x / board.columns - 0.5) * 0.18)
    self.shader:send("speed", player.speed_ratio or 0)
    self.shader:send("velocity", { (player.vx or 0) / 6.4, (player.vy or 0) / 6.4 })
    self.shader:send("combo", (board.combo_multiplier - 1) / 4)
  end
  love.graphics.draw(self.canvas)
  love.graphics.setShader()
  love.graphics.setBlendMode("alpha")

  self:draw_amazing_overlay()
  self:draw_hud()
  if self.paused then
    love.graphics.setColor(0.2, 0.1, 0.14, 0.6)
    love.graphics.rectangle("fill", 0, 0, width, height)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(self.big_font)
    love.graphics.printf("Paused", 0, height / 2 - 50, width, "center")
    love.graphics.setFont(self.font)
    love.graphics.printf("Esc: resume  ·  R: new maze  ·  F: fullscreen",
      0, height / 2 + 4, width, "center")
  end
  if self.tutorial_active then self:draw_tutorial() end
  love.graphics.setColor(1, 1, 1, 1)
end

function Game:dismiss_tutorial()
  if not self.tutorial_active and not self.tutorial then return false end
  self:start_game()
  self.tutorial_time = 0
  return true
end

function Game:toggle_pause()
  if self.tutorial_active or self.tutorial then return end
  self.paused = not self.paused
  self.pointer = nil
end

function Game:new_maze()
  self.stack = {}
  self.level_number = self.level_number - 1
  self.seed = self.seed + 1
  self:next_level()
end

function Game:keypressed(key)
  if self:dismiss_tutorial() then
    return
  elseif key == "escape" or key == "p" then
    self:toggle_pause()
  elseif key == "f" then
    love.window.setFullscreen(not love.window.getFullscreen())
  elseif self.paused then
    if key == "r" then
      self:new_maze()
      self:toggle_pause()
    end
  elseif key == "lshift" or key == "rshift" or key == "e" then
    self:shift_up()
  end
end

function Game:gamepadpressed(button)
  if self:dismiss_tutorial() then
    return
  elseif button == "start" then
    self:toggle_pause()
  elseif button == "y" or button == "rightshoulder" then
    self:shift_up()
  end
end

function Game:wheelmoved(_, dy)
  if self:dismiss_tutorial() then return end
  if dy ~= 0 then self:set_zoom(self.zoom + (dy > 0 and ZOOM_STEP or -ZOOM_STEP)) end
end

function Game:mousepressed(x, y, button, istouch)
  if self:dismiss_tutorial() then return end
  if self.complete_timer then return end
  if button == 1 and not istouch and not self.paused then self.pointer = { x = x, y = y } end
end

function Game:mousemoved(x, y, _, _, istouch)
  if self.pointer and not istouch then self.pointer.x, self.pointer.y = x, y end
end

function Game:mousereleased(button, istouch)
  if button == 1 and not istouch then self.pointer = nil end
end

function Game:touchpressed(id, x, y)
  if self:dismiss_tutorial() then return end
  if self.paused or self.complete_timer then return end
  self.touches[id] = { start_x = x, start_y = y, x = x, y = y }
  self.pointer = { x = x, y = y }
end

function Game:touchmoved(id, x, y)
  local touch = self.touches[id]
  if not touch then return end
  touch.x, touch.y = x, y
  self.pointer = { x = x, y = y }
  local count, raised, first, second = 0, true
  for _, other in pairs(self.touches) do
    count = count + 1
    raised = raised and other.y and other.y < other.start_y - love.graphics.getHeight() * 0.1
    if not first then first = other elseif not second then second = other end
  end
  if count == 2 and not first.shifted and not second.shifted then
    local start_distance = math.sqrt((first.start_x - second.start_x) ^ 2
      + (first.start_y - second.start_y) ^ 2)
    local distance = math.sqrt((first.x - second.x) ^ 2 + (first.y - second.y) ^ 2)
    if start_distance > 0 and distance < start_distance * 0.8 then
      first.shifted, second.shifted = true, true
      self:shift_up()
    end
  end
  -- Three fingers swiping up pause the game.
  if count >= 3 and raised and not self.paused then
    self:toggle_pause()
    self.touches = {}
  end
end

function Game:touchreleased(id)
  self.touches[id] = nil
  if next(self.touches) == nil then self.pointer = nil end
end

return Game
