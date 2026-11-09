-- Observes gameplay and provides feedback on player events and level generation
local Grader = {}
Grader.__index = Grader

local GRADER_RULESETS = {
  classic = {name = "Classic", difficulty = 1.0, hazard_penalty = 1.0, bonus_multiplier = 1.0},
  fan = {name = "Fan", difficulty = 1.5, hazard_penalty = 0.75, bonus_multiplier = 1.5},
  player = {name = "Player", difficulty = 2.0, hazard_penalty = 0.5, bonus_multiplier = 2.0},
}

-- Cycle order used by the pause menu to swap graders.
Grader.ORDER = {"classic", "fan", "player"}

-- Mask correction marks graders may place before the mask is finalized into
-- 'X' and '.' values. Example: 'S' marks a snake spawn, '$' marks the end of
-- that path (see README "Game Logic and Scoring").
local MARK_EVENTS = {
  S = {event = "snake_constricts", points = -25, hazard = true},
  F = {event = "fire", points = -5, hazard = true},
  C = {event = "cheese_collected", points = 25, hazard = false},
  M = {event = "mouse_found", points = 10, hazard = false},
  ["$"] = {event = "win", points = 500, hazard = false},
}

function Grader.next_key(current_key)
  for index, key in ipairs(Grader.ORDER) do
    if key == current_key then
      return Grader.ORDER[index % #Grader.ORDER + 1]
    end
  end
  return Grader.ORDER[1]
end

function Grader.new(ruleset_key)
  local self = setmetatable({}, Grader)
  self.key = ruleset_key or "classic"
  self.ruleset = GRADER_RULESETS[self.key]
  assert(self.ruleset, "Invalid grader ruleset: " .. tostring(ruleset_key))
  self.event_ledger = {}
  return self
end

-- A rectangular mask source: 'X' border cells are unlinked, '.' cells are
-- linkable and traversable.
function Grader.blank_mask(rows, columns)
  local lines = {}
  local border = string.rep("X", columns + 2)
  lines[1] = border
  for _ = 1, rows do
    lines[#lines + 1] = "X" .. string.rep(".", columns) .. "X"
  end
  lines[#lines + 1] = border
  return lines
end

-- Place correction marks into a mask source. Corrections are
-- {row = r, column = c, mark = "S"} entries in 1-based maze coordinates;
-- the border offsets them by one. Marks stay readable (and changeable) by
-- other graders until the mask is finalized.
function Grader:place_corrections(mask_lines, corrections)
  local annotated = {}
  for index, line in ipairs(mask_lines) do
    annotated[index] = line
  end
  for _, correction in ipairs(corrections) do
    local line_index = correction.row + 1
    local char_index = correction.column + 1
    local line = annotated[line_index]
    assert(line and char_index <= #line - 1, "Correction outside mask bounds")
    annotated[line_index] = line:sub(1, char_index - 1)
      .. correction.mark .. line:sub(char_index + 1)
  end
  return annotated
end

-- Convert every correction mark back into mask conventions: marked cells are
-- entity spawns on traversable paths, so they finalize to '.'.
function Grader.finalize_mask(mask_lines)
  local finalized = {}
  for index, line in ipairs(mask_lines) do
    finalized[index] = line:gsub("[^X.]", ".")
  end
  return finalized
end

-- Each grader predicts a final score from the corrections it can read,
-- weighted by its own ruleset.
function Grader:predict_score(corrections)
  local prediction = 0
  for _, correction in ipairs(corrections) do
    local info = MARK_EVENTS[correction.mark]
    if info then
      local multiplier = info.hazard and self.ruleset.hazard_penalty or self.ruleset.bonus_multiplier
      prediction = prediction + info.points * multiplier
    end
  end
  return prediction
end

function Grader:record_event(event_type, raw_points, multiplier)
  multiplier = multiplier or 1
  local adjusted_points = raw_points * multiplier
  table.insert(self.event_ledger, {
    type = event_type,
    raw_points = raw_points,
    multiplier = multiplier,
    adjusted_points = adjusted_points,
    timestamp = os.clock(),
  })
  return adjusted_points
end

local HAZARD_EVENTS = {fire = true, snake_bite = true, snake_constricts = true}

function Grader:apply_ruleset(event_type, raw_points)
  local multiplier = 1
  if event_type == "path_step" then
    multiplier = self.ruleset.bonus_multiplier
  elseif HAZARD_EVENTS[event_type] then
    multiplier = self.ruleset.hazard_penalty
  end
  return self:record_event(event_type, raw_points, multiplier)
end

function Grader:total_score()
  local total = 0
  for _, entry in ipairs(self.event_ledger) do
    total = total + entry.adjusted_points
  end
  return total
end

function Grader:get_ledger()
  return self.event_ledger
end

return Grader
