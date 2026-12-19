-- Optional LuaJIT FFI binding for MazeBuilder's hierarchical maze state tree.
-- ShiftHappens keeps working with its Lua maze generator when the native
-- wrapper DLL is not available.
local ok, ffi = pcall(require, "ffi")
if not ok then return { available = function() return false end } end
if not ok then
  return {
    available = function() return false end,
    new = function() return nil end,
    IN_ORDER = 0,
    PRE_ORDER = 1,
    POST_ORDER = 2,
    ACTION = { FADE_IN = 1, SLIDE = 2, FLAME = 3, SOLVED = 4, SHIFT = 5 },
  }
end
if not pcall(ffi.typeof, "mb_state_view") then
  ffi.cdef [[
    typedef struct mb_state_tree mb_state_tree;
    typedef struct mb_state_view {
      double epoch;
      const char *b64;
      size_t b64_len;
      const size_t *action_ids;
      size_t action_count;
      size_t depth;
    } mb_state_view;
    typedef enum mb_traversal { MB_IN_ORDER = 0, MB_PRE_ORDER = 1, MB_POST_ORDER = 2 } mb_traversal;

    mb_state_tree *mb_tree_new(void);
    void mb_tree_free(mb_state_tree *tree);
    size_t mb_tree_size(const mb_state_tree *tree);
    size_t mb_tree_height(const mb_state_tree *tree);
    size_t mb_tree_clear(mb_state_tree *tree);
    int mb_tree_put(mb_state_tree *tree, const char *b64, double epoch, const size_t *ids, size_t n);
    int mb_tree_put_maze(mb_state_tree *tree, const char *args, double epoch, const size_t *ids, size_t n, mb_state_view *out);
    bool mb_tree_update(mb_state_tree *tree, const char *b64, double epoch, const size_t *ids, size_t n);
    bool mb_tree_remove(mb_state_tree *tree, const char *b64, double epoch);
    bool mb_tree_get(const mb_state_tree *tree, const char *b64, double epoch, mb_state_view *out);
    bool mb_tree_first(const mb_state_tree *tree, mb_state_view *out);
    bool mb_tree_last(const mb_state_tree *tree, mb_state_view *out);
    bool mb_tree_successor(const mb_state_tree *tree, const char *b64, double epoch, mb_state_view *out);
    bool mb_tree_predecessor(const mb_state_tree *tree, const char *b64, double epoch, mb_state_view *out);
    size_t mb_tree_walk(const mb_state_tree *tree, mb_traversal order, mb_state_view *out, size_t capacity);
    size_t mb_tree_to_json(mb_state_tree *tree, int indent, char *buffer, size_t capacity);
    int mb_tree_from_json(mb_state_tree *tree, const char *json);
    bool mb_state_is_base64(const char *b64);
    size_t mb_state_decode(const char *b64, char *buffer, size_t capacity);
  ]]
end

local M = {}
M.IN_ORDER, M.PRE_ORDER, M.POST_ORDER = 0, 1, 2
M.ACTION = { FADE_IN = 1, SLIDE = 2, FLAME = 3, SOLVED = 4, SHIFT = 5 }

local lib

local function native()
  if lib then return lib end
  local candidates = {
    "mazebuilder_8.13.213.dll",
    "extlibs/mazebuilder_8.13.213.dll",
  }
  for _, path in ipairs(candidates) do
    local loaded, result = pcall(ffi.load, path)
    if loaded then
      local has_api, symbol_ok = pcall(function()
        return result.mb_tree_new ~= nil and result.mb_tree_put_maze ~= nil
      end)
      if has_api then
        if symbol_ok then
          lib = result
          return lib
        end
      end
    end
  end
end

function M.available()
  return native() ~= nil
end

function M.load(path)
  local loaded, result = pcall(ffi.load, path)
  if loaded then lib = result end
  return loaded and M or nil
end

function M.decode(b64)
  local c = native()
  if not c then return nil end
  local length = tonumber(c.mb_state_decode(b64, nil, 0))
  if length == 0 then return nil end
  local buffer = ffi.new("char[?]", length + 1)
  c.mb_state_decode(b64, buffer, length + 1)
  return ffi.string(buffer, length)
end

local scratch = ffi.new("mb_state_view")

local function to_entry(view)
  local actions = {}
  for index = 0, tonumber(view.action_count) - 1 do
    actions[#actions + 1] = tonumber(view.action_ids[index])
  end
  return {
    b64 = ffi.string(view.b64, view.b64_len),
    epoch = view.epoch,
    actions = actions,
    depth = tonumber(view.depth),
  }
end

local function to_ids(actions)
  local count = actions and #actions or 0
  if count == 0 then return nil, 0 end
  local ids = ffi.new("size_t[?]", count)
  for index = 1, count do ids[index - 1] = actions[index] end
  return ids, count
end

local PUT_RESULT = { [1] = "inserted", [0] = "replaced" }
local Tree = {}
Tree.__index = Tree

function M.new()
  local c = native()
  if not c then return nil end
  local handle = c.mb_tree_new()
  if handle == nil then return nil end
  return setmetatable({ _h = ffi.gc(handle, c.mb_tree_free), _lib = c }, Tree)
end

function Tree:free()
  if self._h ~= nil then
    self._lib.mb_tree_free(ffi.gc(self._h, nil))
    self._h = nil
  end
end

function Tree:size() return tonumber(self._lib.mb_tree_size(self._h)) end

function Tree:height() return tonumber(self._lib.mb_tree_height(self._h)) end

function Tree:clear() return tonumber(self._lib.mb_tree_clear(self._h)) end

function Tree:put_maze(args, epoch, actions)
  local ids, count = to_ids(actions)
  local result = self._lib.mb_tree_put_maze(self._h, args, epoch, ids, count, scratch)
  if result < 0 then return nil end
  return to_entry(scratch), PUT_RESULT[result]
end

function Tree:put(b64, epoch, actions)
  local ids, count = to_ids(actions)
  return PUT_RESULT[self._lib.mb_tree_put(self._h, b64, epoch, ids, count)]
end

function Tree:update(b64, epoch, actions)
  local ids, count = to_ids(actions)
  return self._lib.mb_tree_update(self._h, b64, epoch, ids, count)
end

function Tree:remove(b64, epoch)
  return self._lib.mb_tree_remove(self._h, b64, epoch)
end

function Tree:first()
  if self._lib.mb_tree_first(self._h, scratch) then return to_entry(scratch) end
end

function Tree:last()
  if self._lib.mb_tree_last(self._h, scratch) then return to_entry(scratch) end
end

function Tree:successor(b64, epoch)
  if self._lib.mb_tree_successor(self._h, b64, epoch, scratch) then return to_entry(scratch) end
end

function Tree:predecessor(b64, epoch)
  if self._lib.mb_tree_predecessor(self._h, b64, epoch, scratch) then return to_entry(scratch) end
end

function Tree:walk(order)
  local count = self:size()
  if count == 0 then return {} end
  local views = ffi.new("mb_state_view[?]", count)
  self._lib.mb_tree_walk(self._h, order or M.IN_ORDER, views, count)
  local entries = {}
  for index = 0, count - 1 do entries[#entries + 1] = to_entry(views[index]) end
  return entries
end

function Tree:to_json(indent)
  indent = indent or -1
  local length = tonumber(self._lib.mb_tree_to_json(self._h, indent, nil, 0))
  local buffer = ffi.new("char[?]", length + 1)
  self._lib.mb_tree_to_json(self._h, indent, buffer, length + 1)
  return ffi.string(buffer, length)
end

function Tree:from_json(json)
  local count = self._lib.mb_tree_from_json(self._h, json)
  if count >= 0 then return count end
end

return M
