-- Optional FFI binding to the native maze generator. Returns nil when LuaJIT's
-- ffi or the library is unavailable; level.lua then uses its Lua generator.
local ok, ffi = pcall(require, "ffi")
if not ok then return nil end

local loaded, library = pcall(function()
  ffi.cdef[[
    char *maze(const char *args);
    void maze_free(char *s);
  ]]
  return ffi.load("maze")
end)

if not loaded then return nil end
return {ffi = ffi, lib = library}
