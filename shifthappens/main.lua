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

function love.draw()
  local out = maze("--rows=10 --columns=10 --algo=dfs -d")
  assert(type(out) == "string" and #out > 0, "maze() returned no output")
  love.graphics.print(out, 10, 10)
end
