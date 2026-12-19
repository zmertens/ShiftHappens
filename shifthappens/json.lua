local json = {}
json.null = {}

local escapes = {
  ['"'] = '"',
  ["\\"] = "\\",
  ["/"] = "/",
  b = "\b",
  f = "\f",
  n = "\n",
  r = "\r",
  t = "\t",
}

function json.decode(source)
  local position = 1
  local length = #source

  local function skip_whitespace()
    while position <= length and source:sub(position, position):match("%s") do
      position = position + 1
    end
  end

  local parse_value

  local function parse_string()
    position = position + 1
    local parts = {}
    local start = position

    while position <= length do
      local character = source:sub(position, position)
      if character == '"' then
        parts[#parts + 1] = source:sub(start, position - 1)
        position = position + 1
        return table.concat(parts)
      elseif character == "\\" then
        parts[#parts + 1] = source:sub(start, position - 1)
        position = position + 1
        local escaped = source:sub(position, position)
        if escaped == "u" then
          error("Unicode escapes are not supported in init.json")
        end
        local replacement = escapes[escaped]
        if not replacement then
          error("Invalid JSON escape at position " .. position)
        end
        parts[#parts + 1] = replacement
        position = position + 1
        start = position
      else
        position = position + 1
      end
    end

    error("Unterminated JSON string")
  end

  local function parse_array()
    position = position + 1
    local result = {}
    skip_whitespace()
    if source:sub(position, position) == "]" then
      position = position + 1
      return result
    end

    while true do
      result[#result + 1] = parse_value()
      skip_whitespace()
      local separator = source:sub(position, position)
      if separator == "]" then
        position = position + 1
        return result
      end
      if separator ~= "," then
        error("Expected ',' or ']' at position " .. position)
      end
      position = position + 1
    end
  end

  local function parse_object()
    position = position + 1
    local result = {}
    skip_whitespace()
    if source:sub(position, position) == "}" then
      position = position + 1
      return result
    end

    while true do
      skip_whitespace()
      if source:sub(position, position) ~= '"' then
        error("Expected a JSON object key at position " .. position)
      end
      local key = parse_string()
      skip_whitespace()
      if source:sub(position, position) ~= ":" then
        error("Expected ':' at position " .. position)
      end
      position = position + 1
      result[key] = parse_value()
      skip_whitespace()
      local separator = source:sub(position, position)
      if separator == "}" then
        position = position + 1
        return result
      end
      if separator ~= "," then
        error("Expected ',' or '}' at position " .. position)
      end
      position = position + 1
    end
  end

  parse_value = function()
    skip_whitespace()
    local character = source:sub(position, position)
    if character == '"' then
      return parse_string()
    elseif character == "{" then
      return parse_object()
    elseif character == "[" then
      return parse_array()
    elseif source:sub(position, position + 3) == "true" then
      position = position + 4
      return true
    elseif source:sub(position, position + 4) == "false" then
      position = position + 5
      return false
    elseif source:sub(position, position + 3) == "null" then
      position = position + 4
      return json.null
    end

    local number = source:sub(position):match("^-?%d+%.?%d*[eE]?[+-]?%d*")
    if not number or number == "" then
      error("Invalid JSON value at position " .. position)
    end
    position = position + #number
    return tonumber(number)
  end

  local result = parse_value()
  skip_whitespace()
  if position <= length then
    error("Unexpected JSON content at position " .. position)
  end
  return result
end

local encode_escapes = {
  ['"'] = '\\"',
  ["\\"] = "\\\\",
  ["\b"] = "\\b",
  ["\f"] = "\\f",
  ["\n"] = "\\n",
  ["\r"] = "\\r",
  ["\t"] = "\\t",
}

-- Deterministic encoder: object keys are sorted so saved files diff cleanly.
-- Tables with only consecutive integer keys from 1 (or empty) are arrays.
function json.encode(value)
  local parts = {}
  local active = {}

  local function encode_value(item)
    local kind = type(item)
    if item == json.null or item == nil then
      parts[#parts + 1] = "null"
    elseif kind == "boolean" then
      parts[#parts + 1] = tostring(item)
    elseif kind == "number" then
      assert(item == item and item ~= math.huge and item ~= -math.huge,
        "Cannot encode NaN or infinity as JSON")
      if item % 1 == 0 and math.abs(item) < 2 ^ 53 then
        parts[#parts + 1] = ("%d"):format(item)
      else
        parts[#parts + 1] = ("%.14g"):format(item)
      end
    elseif kind == "string" then
      assert(not item:find("[%z\1-\7\11\14-\31]"), "Cannot encode control characters as JSON")
      parts[#parts + 1] = '"' .. item:gsub('[%c"\\]', encode_escapes) .. '"'
    elseif kind == "table" then
      assert(not active[item], "Cannot encode cyclic tables as JSON")
      active[item] = true
      local count, keys = 0, {}
      for key in pairs(item) do
        count = count + 1
        keys[#keys + 1] = key
      end
      if count == #item then
        parts[#parts + 1] = "["
        for index = 1, #item do
          if index > 1 then parts[#parts + 1] = "," end
          encode_value(item[index])
        end
        parts[#parts + 1] = "]"
      else
        for _, key in ipairs(keys) do
          assert(type(key) == "string", "JSON object keys must be strings")
        end
        table.sort(keys)
        parts[#parts + 1] = "{"
        for index, key in ipairs(keys) do
          if index > 1 then parts[#parts + 1] = "," end
          encode_value(key)
          parts[#parts + 1] = ":"
          encode_value(item[key])
        end
        parts[#parts + 1] = "}"
      end
      active[item] = nil
    else
      error("Cannot encode " .. kind .. " as JSON")
    end
  end

  encode_value(value)
  return table.concat(parts)
end

return json
