-- Local example of running maze builder with LOVE

local ffi = require("ffi")
ffi.cdef [[
  char *maze(const char *args);
  void  maze_free(char *s);
]]

-- ffi.load("maze") finds maze.dll / libmaze.so
local lib = ffi.load("maze")

local function maze(args)
  local p = lib.maze(args)
  if p == nil then return nil, "maze failed" end
  local s = ffi.string(p)
  lib.maze_free(p)
  return s
end

font = love.graphics.newFont("Fonts/DMSans.ttf", 15)
love.graphics.setFont(font)

local out = nil
local colors = {}
local columns = 10
local distance_values = {}
local transition_elapsed = 0
local transition_interval = 3 -- Seconds to transition between gradients.
local gradients = {
  {near = {0.06, 0.04, 0.02}, far = {1, 0.48, 0.12}},
  {near = {0.02, 0.05, 0.12}, far = {0.12, 0.8, 1}},
}

function find_distance_values(parsed_maze)
  local distance_values = {}
  for _, line in ipairs(parsed_maze) do
    if line:sub(1, 1) == "|" then
      for column = 1, columns do
        local start = 2 + (column - 1) * 4
        local value = line:sub(start, start + 2)
        local distance = tonumber(value, 36)
        assert(distance, "Invalid maze distance: " .. value)
        table.insert(distance_values, distance)
      end
    end
  end
  return distance_values
end

function parse_maze_output(output)
  local parsed = {}
  for line in output:gmatch("[^\r\n]+") do
    table.insert(parsed, line)
  end
  return parsed
end

local function interpolate(a, b, amount)
  return a + (b - a) * amount
end

function compute_color_by_distance_values(distances, transition)
  local computed_colors = {}
  local max_distance = 0
  for _, distance in ipairs(distances) do
    max_distance = math.max(max_distance, distance)
  end

  for i, distance in ipairs(distances) do
    local position = max_distance > 0 and distance / max_distance or 0
    local color = {}
    for channel = 1, 3 do
      local first = interpolate(gradients[1].near[channel], gradients[1].far[channel], position)
      local second = interpolate(gradients[2].near[channel], gradients[2].far[channel], position)
      color[channel] = interpolate(first, second, transition)
    end
    computed_colors[i] = color
  end
  return computed_colors
end

function love.load()
  assert(transition_interval > 0, "transition_interval must be greater than zero")
  local encoded, err = maze("--rows=10 --columns=10 --algo=dfs -d -o b64")
  assert(encoded and #encoded > 0, err or "maze() returned no output")
  out = love.data.decode("string", "base64", encoded)
  distance_values = find_distance_values(parse_maze_output(out))
  assert(#distance_values == 10 * columns, "Unexpected maze dimensions")
  colors = compute_color_by_distance_values(distance_values, 0)
end

function love.update(dt)
  transition_elapsed = (transition_elapsed + dt) % (2 * transition_interval)
  local progress = transition_elapsed / transition_interval
  local transition = progress <= 1 and progress or 2 - progress
  colors = compute_color_by_distance_values(distance_values, transition)
end

function love.draw()
  for i, color in ipairs(colors) do
    love.graphics.setColor(color)
    love.graphics.rectangle("fill", 470 + ((i - 1) % columns) * 20, 10 + math.floor((i - 1) / columns) * 20, 20, 20)
  end
  love.graphics.setColor(1, 1, 1) -- Reset color to white
  if out then
    love.graphics.print(out, 10, 10)
  end
end
