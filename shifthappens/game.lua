--[[
Game orchestrates the playable LÖVE scene. It owns the current Board, translates
keyboard/gamepad/pointer input into movement and Shift progression, advances
audio/animation/effect state, and renders the board, characters, HUD, and shader.

Main lifecycle:
  love.load -> Game.new -> read_config/load assets -> next_level -> Board.new
                                               -> update_layout
  love.update -> Game:update -> input_vector -> Board:steer -> Board:update
                            -> Tween/Effects/Audio:update
  love.draw -> Game:draw -> draw_scene -> draw_bridges/draw_tile/collect_items
                         -> draw_hud -> shader/fade/pause overlays
  love.resize -> update_layout

Board and level events:
  Board on_event callback -> Game:on_event -> Audio/Effects/Tween
  Board level event -> complete_timer -> Game:update -> next_level

Input flow:
  key/gamepad/wheel/pinch -> shift_up -> Board:shift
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
}
local COMPLETE_DELAY = 3
local BOOK_SIZE = 16
local FACING_ROWS = {down = 0, left = 1, right = 2, up = 3}
local PAPER = {0.93, 0.89, 0.82}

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
  local r, g, b = ({v, q, p, p, t, v})[i % 6 + 1], ({t, v, v, q, p, p})[i % 6 + 1],
    ({p, p, t, v, v, q})[i % 6 + 1]
  return {r, g, b}
end

local function mix(a, b, amount)
  return {a[1] + (b[1] - a[1]) * amount, a[2] + (b[2] - a[2]) * amount, a[3] + (b[3] - a[3]) * amount}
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
  self.maze_states = MazeStates.new()
  if self.maze_states then
    local saved = love.filesystem.read("maze_states.json")
    if saved then self.maze_states:from_json(saved) end
  end
  self.state_images = {}
  self.quilt_states = {}
  self.sublevel_boards = {}
  self.current_sublevel = 1
  self.current_maze_state = nil
  self.shader_actions = self.config.shader_actions or {1, 2, 3}
  self.time, self.fade, self.pulse, self.pulse_origin = 0, 0, 1, {0.5, 0.5}
  self.paused, self.hint_time = false, 9
  self.pointer, self.touches = nil, {}
  self.tweens, self.effects = Tween.new(), Effects.new()

  self.font = love.graphics.newFont(self.config.fonts[1], 16)
  self.big_font = love.graphics.newFont(self.config.fonts[1], 30)
  love.graphics.setFont(self.font)

  self.player_image = load_image(self.config.player)
  local pw, ph = self.player_image:getDimensions()
  self.player_frame = {w = pw / 3, h = ph / 4}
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

  local ok, shader = pcall(function()
    return love.graphics.newShader(assert(love.filesystem.read(self.config.shader)))
  end)
  self.shader = ok and shader or nil
  local flame_source, flame_error = love.filesystem.read(self.config.flame_shader)
  assert(flame_source, "Unable to read flame shader: " .. tostring(flame_error))
  local flame_ok, flame_shader = pcall(love.graphics.newShader, flame_source)
  assert(flame_ok, "Unable to compile flame shader: " .. tostring(flame_shader))
  self.flame_shader = flame_shader
  self.audio = Audio.new({audio_volume = self.config.audio_volume,
    boink = self.config.boink, music = self.config.music})

  self:next_level()
  return self
end

function Game:next_level()
  self.level_number = self.level_number + 1
  local rows = math.min(10, 5 + self.level_number)
  local columns = rows + 2
  local seed = self.seed + self.level_number * 7919
  self.score = self.board and self.board.score or self.score
  self.pointer = nil
  self.touches = {}

  if self.maze_states then
    self.state_images = {}
    self.quilt_states = {}
    for index = 1, 9 do
      local action_id = self.shader_actions[((self.level_number + index - 2) % #self.shader_actions) + 1]
      local args = ("--rows=%d --columns=%d --algo=dfs -s %d -d -o PNG --base64")
        :format(rows, columns, seed + (index - 1) * 104729)
      local epoch = os.time() + self.level_number + index / 100
      local entry = self.maze_states:put_maze(args, epoch, {action_id})
      assert(entry, "MazeStates could not generate PNG level: " .. args)
      self.quilt_states[#self.quilt_states + 1] = entry
    end
    self.current_maze_state = self.quilt_states[1]
    love.filesystem.write("maze_states.json", self.maze_states:to_json(2))
  end

  self.sublevel_boards = {}
  self.current_sublevel = 1
  local sublevel_count = math.max(1, #self.quilt_states)
  for index = 1, sublevel_count do
    self.sublevel_boards[index] = Board.new({
      rows = rows, columns = columns,
      seed = seed + (index - 1) * 104729,
      score = self.score,
      brush_radii = self.config.brush_radii,
      on_event = function(...) self:on_event(...) end,
    })
  end
  self.board = self.sublevel_boards[1]
  self:apply_state_shader_action()
  self.complete_timer = nil
  self:update_layout()
end

function Game:update_layout()
  local width, height = love.graphics.getDimensions()
  local board = self.board
  local top = 56
  local bottom = 96
  local available_height = height - top - bottom
  local tile = math.floor(math.min(width * 0.92 / board.columns, available_height / board.rows, 72))
  self.layout = {
    tile = tile, gap = math.max(3, math.floor(tile * 0.16)), depth = math.max(3, tile * 0.14),
    ox = math.floor((width - tile * board.columns) / 2),
    oy = math.floor(top + (available_height - tile * board.rows) / 2),
  }
  if not self.canvas or self.canvas:getWidth() ~= width or self.canvas:getHeight() ~= height then
    self.canvas = love.graphics.newCanvas(width, height)
  end
  self.backdrop = love.graphics.newMesh({
    {0, 0, 0, 0, 1.00, 0.91, 0.78, 1}, {width, 0, 0, 0, 1.00, 0.91, 0.78, 1},
    {width, height, 0, 0, 0.90, 0.68, 0.66, 1}, {0, height, 0, 0, 0.90, 0.68, 0.66, 1},
  }, "fan")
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
    self.pulse_origin = {0.15, 0.5}
    self.pulse = 0.7
    self.tweens:to(self, "pulse", 0.2, 0.7, "inOutQuad")
  elseif action == MazeStates.ACTION.FLAME then
    self.pulse_origin = {0.5, 0.5}
    self.pulse = 1
  end
end

function Game:on_event(name, tile, combo)
  self.score = self.board.score
  local x, y = self:grid_to_pixel(tile.column, tile.row)
  local color = self:tile_color(tile)
  local width, height = love.graphics.getDimensions()
  if name == "tile" then
    self.audio:play("tile", combo)
    self.effects:burst(x, y, color, 10)
    self.effects:shake(1.5)
    self.pulse, self.pulse_origin = 0, {x / width, y / height}
    self.tweens:to(self, "pulse", 1, 0.9, "linear")
    self.effects:text("+10", x - 10, y - 20, {1, 1, 1})
    return
  end
  self.audio:play(name)
  if name == "level" then
    self:record_maze_action(MazeStates.ACTION.SOLVED)
    for _, board in ipairs(self.sublevel_boards) do
      if not board.complete then
        self.effects:text("Sub-level complete!", x - 70, y - 34, {1, 0.95, 0.7})
        return
      end
    end
    self.complete_timer = COMPLETE_DELAY
    self.effects:flash(0.8, {1, 0.95, 0.7})
    self.effects:burst(width / 2, height / 2, {1, 0.85, 0.4}, 120, 260)
    self.tweens:to(self, "fade", 1, 0.6, "inOutQuad", COMPLETE_DELAY - 0.6)
    return
  end
  self.effects:text(COMMENTS[name], x - 40, y - 34, {1, 0.95, 0.6})
  self.effects:text("+" .. Board.POINTS[name], x - 10, y - 8, {1, 0.85, 0.3})
  self.effects:burst(x, y, {1, 0.9, 0.5}, name == "cheese" and 40 or 20, 130)
  if name == "cheese" then
    self.effects:flash(0.5, {1, 0.9, 0.5})
    self.effects:text(COMMENTS.mouse, x - 70, y - 54, {1, 1, 1})
  end
end

function Game:change_sublevel(column_delta, row_delta)
  if #self.sublevel_boards <= 1 then return false end
  local column = (self.current_sublevel - 1) % 3 + 1
  local row = math.floor((self.current_sublevel - 1) / 3) + 1
  local next_column, next_row = column + column_delta, row + row_delta
  if next_column < 1 or next_column > 3 or next_row < 1 or next_row > 3 then return false end

  local next_index = (next_row - 1) * 3 + next_column
  local source, target = self.board, self.sublevel_boards[next_index]
  if not target then return false end

  target.score = self.score
  target.player.facing = source.player.facing
  target.player.vx, target.player.vy = source.player.vx, source.player.vy
  if column_delta > 0 then
    target.player.x, target.player.y = 1, source.player.y
  elseif column_delta < 0 then
    target.player.x, target.player.y = target.columns, source.player.y
  elseif row_delta > 0 then
    target.player.x, target.player.y = source.player.x, 1
  else
    target.player.x, target.player.y = source.player.x, target.rows
  end

  self.current_sublevel = next_index
  self.board = target
  self.current_maze_state = self.quilt_states[next_index]
  self:apply_state_shader_action()
  return true
end

function Game:move_between_sublevels()
  local player, board = self.board.player, self.board
  if player.x >= board.columns and board.input_x > 0.2 then
    return self:change_sublevel(1, 0)
  elseif player.x <= 1 and board.input_x < -0.2 then
    return self:change_sublevel(-1, 0)
  elseif player.y >= board.rows and board.input_y > 0.2 then
    return self:change_sublevel(0, 1)
  elseif player.y <= 1 and board.input_y < -0.2 then
    return self:change_sublevel(0, -1)
  end
  return false
end

function Game:progress_bar_bounds()
  local width = love.graphics.getWidth()
  local height = love.graphics.getHeight()
  local bar_w = math.min(520, width * 0.62)
  return math.floor((width - bar_w) / 2), height - 56, bar_w, 28
end

function Game:shift_up()
  if self.board:shift() then
    self.audio:play("shift", self.board.radius_index)
    self:record_maze_action(MazeStates.ACTION.SHIFT)
    if self.current_maze_state and self.current_maze_state.actions then
      local action_id = self.current_maze_state.actions[1]
      self.pulse = action_id == MazeStates.ACTION.FLAME and 0.45 or 0.8
    end
    self.hint_time = 0
    local x, y = self:grid_to_pixel(self.board.player.x, self.board.player.y)
    self.effects:burst(x, y, {1, 1, 1}, 8, 60)
    local bar_x, bar_y, bar_w = self:progress_bar_bounds()
    local progress = self.board:progress()
    self.effects:flame_burst(bar_x + bar_w * progress, bar_y + 18,
      math.max(16, bar_w * progress), progress)
  end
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
  if self.paused then return end
  self.time = self.time + dt
  self.hint_time = self.hint_time - dt
  self.tweens:update(dt)
  self.effects:update(dt)
  self.board:steer(self:input_vector())
  self.board:update(dt)
  for _, board in ipairs(self.sublevel_boards) do
    if board ~= self.board then board:update(dt, false) end
  end
  self:move_between_sublevels()

  if self.complete_timer then
    self.complete_timer = self.complete_timer - dt
    if self.complete_timer <= 0 then
      self:next_level()
      self.tweens:to(self, "fade", 0, 0.8, "inOutQuad")
    end
  end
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
  love.graphics.setColor(tile.done and mix(color, {0, 0, 0}, 0.3) or {0.74, 0.68, 0.62})
  rounded(cx - s / 2, cy - s / 2 + thick, s, s + lift, corner)
  love.graphics.setColor(PAPER)
  rounded(cx - s / 2, cy - s / 2, s, s, corner)
  if tile.paint > 0 then
    local blob = s * math.sqrt(tile.paint)
    love.graphics.setColor(color[1], color[2], color[3], 0.95)
    rounded(cx - blob / 2, cy - blob / 2, blob, blob, corner * math.sqrt(tile.paint))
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
    for _, name in ipairs({"right", "down"}) do
      local other = links[name] and board.tiles[links[name]]
      if other then
        local source = (a.done and a) or (other.done and other) or nil
        love.graphics.setColor(source and mix(self:tile_color(source), PAPER, 0.35) or {0.86, 0.80, 0.73})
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
        items[#items + 1] = {y = y, draw = function()
          self:draw_item(self.book_image, self.book_quads[math.floor(tile.book / 8)][tile.book % 8],
            BOOK_SIZE, BOOK_SIZE, x, top + L.tile * 0.2 + bob, L.tile * 0.55, false, tile.reveal)
        end}
      elseif tile.kind == "cheese" then
        items[#items + 1] = {y = y, draw = function()
          self:draw_item(self.cheese_image, self.cheese_quad, 16, 16, x, top + L.tile * 0.2 + bob,
            L.tile * 0.55, false, tile.reveal)
        end}
      end
    end
  end
  for _, body in ipairs(board.wanderers) do
    local x, y = self:grid_to_pixel(body.x, body.y)
    items[#items + 1] = {y = y, draw = function()
      if body.kind == "mouse" then
        local quad = self.mouse_quads[FACING_ROWS[body.facing]][math.floor(self.time * 8) % 3]
        self:draw_item(self.mouse_image, quad, 32, 32, x, y + L.tile * 0.35, L.tile * 0.8)
      else
        local quad = self.snake_quads[0][math.floor(self.time * 8) % 10]
        self:draw_item(self.snake_image, quad, 32, 32, x, y + L.tile * 0.4, L.tile * 0.9, body.facing == "left")
      end
    end}
  end
  if include_player then
    local player = board.player
    local px, py = self:grid_to_pixel(player.x, player.y)
    items[#items + 1] = {y = py + 1, draw = function()
      local frame = player.moving and math.floor(self.time * 10) % 3 or 1
      local quad = self.player_quads[FACING_ROWS[player.facing]][frame]
      self:draw_item(self.player_image, quad, self.player_frame.w, self.player_frame.h,
        px, py + L.tile * 0.4, L.tile * 0.95)
    end}
  end
  table.sort(items, function(a, b) return a.y < b.y end)
  return items
end

function Game:collect_lantern_lights(board, include_player)
  local L, lights = self.layout, {}
  board = board or self.board
  include_player = include_player ~= false
  if include_player then
    local px, py = self:grid_to_pixel(board.player.x, board.player.y)
    lights[#lights + 1] = {
      x = px,
      y = py,
      radius = math.max(18, L.tile * 1.35),
      strength = 1,
    }
  end
  for _, tile in pairs(board.tiles) do
    if tile.done and tile.reveal > 0 and (tile.kind == "book" or tile.kind == "cheese") then
      local x, y = self:grid_to_pixel(tile.column, tile.row)
      lights[#lights + 1] = {
        x = x,
        y = y - tile.lift * L.depth,
        radius = math.max(14, L.tile * (0.65 + tile.reveal * 0.35)),
        strength = 0.7 * tile.reveal,
      }
    end
  end
  return lights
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
  if #self.quilt_states == 0 then return end
  local width, height = love.graphics.getDimensions()
  local first = self:state_image(self.quilt_states[1])
  local image_w, image_h = first:getDimensions()
  local top, bottom, grid = 56, 90, 3
  local scale = math.min(width * 0.96 / (image_w * grid),
    (height - top - bottom) / (image_h * grid))
  local card_w, card_h = image_w * scale, image_h * scale
  local ox = math.floor((width - card_w * grid) / 2)
  local oy = math.floor(top + (height - top - bottom - card_h * grid) / 2)
  self.quilt_cards = {}

  for index, entry in ipairs(self.quilt_states) do
    local gx, gy = (index - 1) % grid, math.floor((index - 1) / grid)
    local card = {
      entry = entry,
      x = ox + gx * card_w,
      y = oy + gy * card_h,
      w = card_w,
      h = card_h,
    }
    self.quilt_cards[#self.quilt_cards + 1] = card
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self:state_image(entry), card.x, card.y, 0, scale, scale)
  end

  self.lantern_lights = {}
  for index, board in ipairs(self.sublevel_boards) do
    local card = self.quilt_cards[index]
    self.layout.ox, self.layout.oy = card.x, card.y
    self.layout.tile_x = card.w / board.columns
    self.layout.tile_y = card.h / board.rows
    self.layout.tile = math.min(self.layout.tile_x, self.layout.tile_y)
    local is_current = index == self.current_sublevel
    for _, item in ipairs(self:collect_items(board, is_current)) do item.draw() end
    for _, light in ipairs(self:collect_lantern_lights(board, is_current)) do
      self.lantern_lights[#self.lantern_lights + 1] = light
    end
  end

  local current = self.quilt_cards[self.current_sublevel]
  self.layout.ox, self.layout.oy = current.x, current.y
  self.layout.tile_x = current.w / self.board.columns
  self.layout.tile_y = current.h / self.board.rows
  self.layout.tile = math.min(self.layout.tile_x, self.layout.tile_y)
end

function Game:draw_scene()
  local width, height = love.graphics.getDimensions()
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(self.backdrop)
  self:draw_state_quilt()
  self.effects:draw()
  self.effects:draw_flash(width, height)
end

function Game:draw_fog()
  if not self.lantern_lights or #self.lantern_lights == 0 then return end
  love.graphics.clear(false, true, false)
  love.graphics.setStencilMode("draw", 1)
  for _, light in ipairs(self.lantern_lights) do
    love.graphics.circle("fill", light.x, light.y, light.radius * 0.72)
  end
  love.graphics.setStencilMode("test", 0)
  love.graphics.setColor(0.025, 0.02, 0.04, 0.9)
  love.graphics.rectangle("fill", 0, 0, love.graphics.getDimensions())
  love.graphics.setStencilMode()

  for _, light in ipairs(self.lantern_lights) do
    for ring = 4, 1, -1 do
      love.graphics.setColor(1, 0.78 + ring * 0.025, 0.42, light.strength * (5 - ring) * 0.025)
      love.graphics.circle("fill", light.x, light.y, light.radius * (0.7 + ring * 0.12))
    end
  end
end

function Game:draw_hud()
  local width, height = love.graphics.getDimensions()
  local board = self.board
  love.graphics.setFont(self.big_font)
  love.graphics.setColor(0.3, 0.17, 0.22)
  love.graphics.print(("%d"):format(board.score), 16, 8)
  love.graphics.setFont(self.font)
  love.graphics.print(("Diorama %d"):format(self.level_number), 16 + self.big_font:getWidth(tostring(board.score)) + 14, 20)

  local bar_x, bar_y, bar_w, bar_h = self:progress_bar_bounds()
  local progress = board:progress()
  love.graphics.setColor(0.3, 0.17, 0.22, 0.25)
  rounded(bar_x, bar_y, bar_w, bar_h, 8)
  if progress > 0 then
    love.graphics.setShader(self.flame_shader)
    self.flame_shader:send("time", self.time)
    self.flame_shader:send("intensity", progress)
    self.flame_shader:send("bar_origin", {bar_x, bar_y})
    self.flame_shader:send("bar_size", {bar_w, bar_h})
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
    love.graphics.printf("Move to paint  ·  Shift: feed the flame  ·  Esc: pause",
      0, bar_y + bar_h + 6, width, "center")
  end
  if self.complete_timer then
    love.graphics.setFont(self.big_font)
    local scale = 1 + 0.05 * math.sin(self.time * 6)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.printf("Diorama complete!", 0, height / 2 - 20, width / scale, "center", 0, scale, scale)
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
  end
  love.graphics.draw(self.canvas)
  love.graphics.setShader()
  love.graphics.setBlendMode("alpha")

  self:draw_fog()
  self:draw_hud()
  if self.fade > 0.01 then
    love.graphics.setColor(1, 0.95, 0.85, self.fade)
    love.graphics.rectangle("fill", 0, 0, width, height)
  end
  if self.paused then
    love.graphics.setColor(0.2, 0.1, 0.14, 0.6)
    love.graphics.rectangle("fill", 0, 0, width, height)
    love.graphics.setColor(1, 1, 1)
    love.graphics.setFont(self.big_font)
    love.graphics.printf("Paused", 0, height / 2 - 50, width, "center")
    love.graphics.setFont(self.font)
    love.graphics.printf("Esc: resume  ·  R: new maze  ·  F: fullscreen", 0, height / 2 + 4, width, "center")
  end
  love.graphics.setColor(1, 1, 1, 1)
end

function Game:toggle_pause()
  self.paused = not self.paused
  self.pointer = nil
end

function Game:new_maze()
  self.level_number = self.level_number - 1
  self.seed = self.seed + 1
  self:next_level()
end

function Game:keypressed(key)
  if key == "escape" or key == "p" then
    self:toggle_pause()
  elseif key == "f" then
    love.window.setFullscreen(not love.window.getFullscreen())
  elseif self.paused then
    if key == "r" then self:new_maze() self:toggle_pause() end
  elseif key == "lshift" or key == "rshift" or key == "e" then
    self:shift_up()
  end
end

function Game:gamepadpressed(button)
  if button == "start" then
    self:toggle_pause()
  elseif button == "y" or button == "rightshoulder" then
    self:shift_up()
  end
end

function Game:wheelmoved(_, dy)
  if dy > 0 then self:shift_up() end
end

function Game:mousepressed(x, y, button, istouch)
  if button == 1 and not istouch and not self.paused then self.pointer = {x = x, y = y} end
end

function Game:mousemoved(x, y, _, _, istouch)
  if self.pointer and not istouch then self.pointer.x, self.pointer.y = x, y end
end

function Game:mousereleased(button, istouch)
  if button == 1 and not istouch then self.pointer = nil end
end

function Game:touchpressed(id, x, y)
  self.touches[id] = {start_x = x, start_y = y, x = x, y = y}
  self.pointer = {x = x, y = y}
end

function Game:touchmoved(id, x, y)
  local touch = self.touches[id]
  if not touch then return end
  touch.x, touch.y = x, y
  self.pointer = {x = x, y = y}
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
