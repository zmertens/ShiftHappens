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

return json
