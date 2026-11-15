-- Scoring: incremental run points, integer statistics, letter grades, string
-- formatting, and JSON persistence of run history.
--
-- Scoring never changes difficulty. Each completed level is stored as an
-- integer percentage of its par, tagged with the difficulty it was earned at,
-- so manual shift up/down stays entirely in the player's hands.
local json = require("json")

local Scoring = {}

Scoring.VERSION = 1
Scoring.PASS_MARK = 70
Scoring.MAX_RUNS = 50
-- Letter grades by mean percentage, checked top to bottom.
Scoring.GRADE_SCALE = {
  {letter = "S", min = 95},
  {letter = "A", min = 85},
  {letter = "B", min = 70},
  {letter = "C", min = 55},
  {letter = "D", min = 40},
  {letter = "F", min = -math.huge},
}

local function is_integer(value)
  return type(value) == "number" and value == value and value % 1 == 0 and math.abs(value) < 2^53
end

-- Round half away from zero so positive and negative points round symmetrically.
function Scoring.round(value)
  assert(type(value) == "number" and value == value, "Cannot round a non-number")
  if value >= 0 then return math.floor(value + 0.5) end
  return -math.floor(-value + 0.5)
end

function Scoring.validate(values, label)
  label = label or "Scores"
  assert(type(values) == "table", label .. " must be a table")
  local count = 0
  for _ in pairs(values) do count = count + 1 end
  assert(count == #values, label .. " must be a sequence (array) of integers")
  for index = 1, #values do
    assert(is_integer(values[index]),
      ("%s[%d] must be an integer, got %s"):format(label, index, tostring(values[index])))
  end
  return values
end

-- Descriptive statistics for an integer data set. Mode ties pick the smallest
-- value so the result never depends on table iteration order.
function Scoring.stats(values)
  Scoring.validate(values)
  local count = #values
  if count == 0 then return {count = 0, sum = 0} end

  local sorted, frequency, sum = {}, {}, 0
  for index = 1, count do
    local value = values[index]
    sorted[index] = value
    frequency[value] = (frequency[value] or 0) + 1
    sum = sum + value
  end
  table.sort(sorted)

  local mode, mode_count = nil, 0
  for _, value in ipairs(sorted) do
    if frequency[value] > mode_count then
      mode, mode_count = value, frequency[value]
    end
  end

  local mean = sum / count
  local middle = math.floor((count + 1) / 2)
  local median = count % 2 == 1 and sorted[middle] or (sorted[middle] + sorted[middle + 1]) / 2
  local squares = 0
  for _, value in ipairs(sorted) do
    squares = squares + (value - mean) ^ 2
  end
  local variance = squares / count

  return {
    count = count, sum = sum, min = sorted[1], max = sorted[count],
    mean = mean, median = median, mode = mode, mode_count = mode_count,
    variance = variance, stddev = math.sqrt(variance),
  }
end

-- Integer percentage of par, clamped to 0..100 for grading.
function Scoring.percent(points, par)
  assert(type(points) == "number" and points == points, "Points must be a number")
  assert(type(par) == "number" and par > 0, "Par must be a positive number")
  return math.max(0, math.min(100, Scoring.round(points * 100 / par)))
end

function Scoring.letter(mean)
  if mean == nil then return "-" end
  for _, step in ipairs(Scoring.GRADE_SCALE) do
    if mean >= step.min then return step.letter end
  end
end

-- Grade a data set of integer percentages. Each value at or above the pass mark
-- is a win ("W"), otherwise a loss ("L").
function Scoring.grade(values, pass_mark)
  pass_mark = pass_mark or Scoring.PASS_MARK
  local stats = Scoring.stats(values)
  local wins, marks = 0, {}
  for index = 1, #values do
    local won = values[index] >= pass_mark
    wins = wins + (won and 1 or 0)
    marks[index] = won and "W" or "L"
  end
  return {
    letter = Scoring.letter(stats.mean),
    stats = stats,
    pass_mark = pass_mark,
    wins = wins,
    losses = #values - wins,
    outcomes = table.concat(marks),
  }
end

function Scoring.format_stats(stats)
  if stats.count == 0 then return "n=0" end
  return ("n=%d mean=%.1f median=%g mode=%d sd=%.1f min=%d max=%d")
    :format(stats.count, stats.mean, stats.median, stats.mode, stats.stddev, stats.min, stats.max)
end

-- Incremental, point-based tracker for one run (from a fresh start until loss
-- or quit). Points accumulate per event; completing a level closes the current
-- level total into the graded data set.
local Scoreboard = {}
Scoreboard.__index = Scoreboard
Scoring.Scoreboard = Scoreboard

function Scoreboard.new()
  return setmetatable({
    total = 0,
    level_points = 0,
    levels = {},
    event_counts = {},
    positive_shifts = 0,
    negative_shifts = 0,
    manual_shifts = 0,
    abandoned_levels = 0,
  }, Scoreboard)
end

-- Grader multipliers may produce fractions; points are rounded per event so the
-- data set stays integral.
function Scoreboard:add(event, points)
  assert(type(event) == "string", "Score event must be a string")
  local rounded = Scoring.round(points)
  self.total = self.total + rounded
  self.level_points = self.level_points + rounded
  self.event_counts[event] = (self.event_counts[event] or 0) + 1
  return rounded
end

-- Shifts are recorded, never initiated, here. A manual shift regenerates the
-- level, so its partial points stay in the total but it is not graded.
function Scoreboard:record_shift(direction, manual)
  assert(direction == 1 or direction == -1, "Shift direction must be 1 or -1")
  if direction > 0 then
    self.positive_shifts = self.positive_shifts + 1
  else
    self.negative_shifts = self.negative_shifts + 1
  end
  if manual then
    self.manual_shifts = self.manual_shifts + 1
    self.abandoned_levels = self.abandoned_levels + 1
    self.level_points = 0
  end
end

function Scoreboard:complete_level(par, difficulty)
  assert(is_integer(difficulty) and difficulty >= 1, "Difficulty must be a positive integer")
  local entry = {
    points = self.level_points,
    par = Scoring.round(par),
    percent = Scoring.percent(self.level_points, par),
    difficulty = difficulty,
  }
  self.levels[#self.levels + 1] = entry
  self.level_points = 0
  return entry
end

function Scoreboard:percentages()
  local values = {}
  for index, entry in ipairs(self.levels) do values[index] = entry.percent end
  return values
end

function Scoreboard:is_empty()
  return self.total == 0 and #self.levels == 0 and next(self.event_counts) == nil
end

-- Plain, JSON-safe run record.
function Scoreboard:summary(outcome, timestamp)
  local percentages = self:percentages()
  local grade = Scoring.grade(percentages)
  local peak, difficulty_sum = 0, 0
  for _, entry in ipairs(self.levels) do
    peak = math.max(peak, entry.difficulty)
    difficulty_sum = difficulty_sum + entry.difficulty
  end
  local stats = grade.stats
  return {
    outcome = outcome or "in_progress",
    timestamp = timestamp,
    score = self.total,
    levels = #self.levels,
    percentages = percentages,
    grade = grade.letter,
    mean = stats.mean, median = stats.median, mode = stats.mode, stddev = stats.stddev,
    wins = grade.wins, losses = grade.losses, outcomes = grade.outcomes,
    peak_difficulty = peak,
    mean_difficulty = #self.levels > 0 and difficulty_sum / #self.levels or nil,
    positive_shifts = self.positive_shifts,
    negative_shifts = self.negative_shifts,
    manual_shifts = self.manual_shifts,
    abandoned_levels = self.abandoned_levels,
  }
end

function Scoreboard:to_string()
  return Scoring.format_run(self:summary())
end
Scoreboard.__tostring = Scoreboard.to_string

function Scoring.format_run(run)
  local text = ("%s | %d pts | grade %s | levels %d"):format(
    run.outcome, run.score, run.grade, run.levels)
  if run.levels > 0 then
    text = text .. (" (%s) | mean %.1f%% sd %.1f | peak difficulty %d")
      :format(run.outcomes, run.mean, run.stddev, run.peak_difficulty)
  end
  return text .. (" | shifts +%d/-%d"):format(run.positive_shifts, run.negative_shifts)
end

-- History persistence. `fs` follows the love.filesystem API (getInfo, read,
-- write) and defaults to it; tests inject an in-memory table.
function Scoring.new_history()
  return {version = Scoring.VERSION, runs = {}, totals = {games_won = 0, levels_played = 0}}
end

local function add_totals(totals, run)
  totals.games_won = totals.games_won + (run.outcome == "win" and 1 or 0)
  totals.levels_played = totals.levels_played + (run.levels_played_delta or run.levels_played or run.levels or 0)
end

local function valid_run(run)
  if type(run) ~= "table" or not is_integer(run.score)
      or (run.peak_score ~= nil and not is_integer(run.peak_score)) then return false end
  for _, key in ipairs({"levels", "levels_played", "levels_played_delta"}) do
    local value = run[key]
    if value ~= nil and (not is_integer(value) or value < 0) then return false end
  end
  return true
end

local function default_fs(fs)
  fs = fs or (love and love.filesystem)
  assert(fs, "No filesystem available for score persistence")
  return fs
end

-- Returns a history table, or nil and an error for unreadable/corrupt files so
-- callers can refuse to overwrite them.
function Scoring.load(path, fs)
  fs = default_fs(fs)
  if not fs.getInfo(path) then return Scoring.new_history() end
  local contents, read_err = fs.read(path)
  if not contents then return nil, "Unable to read " .. path .. ": " .. tostring(read_err) end
  local ok, history = pcall(json.decode, contents)
  if not ok then return nil, "Corrupt score file " .. path .. ": " .. tostring(history) end
  if type(history) ~= "table" or history.version ~= Scoring.VERSION or type(history.runs) ~= "table" then
    return nil, "Unsupported score file format in " .. path
  end
  for index, run in ipairs(history.runs) do
    if not valid_run(run) then
      return nil, ("Invalid run %d in %s"):format(index, path)
    end
  end
  if history.best ~= nil and not valid_run(history.best) then
    return nil, "Invalid best score in " .. path
  end
  if history.totals == nil then
    history.totals = {games_won = 0, levels_played = 0}
    for _, run in ipairs(history.runs) do add_totals(history.totals, run) end
  elseif type(history.totals) ~= "table" or not is_integer(history.totals.games_won)
      or history.totals.games_won < 0 or not is_integer(history.totals.levels_played)
      or history.totals.levels_played < 0 then
    return nil, "Invalid lifetime statistics in " .. path
  end
  return history
end

function Scoring.save(history, path, fs)
  fs = default_fs(fs)
  local ok, written, write_err = pcall(fs.write, path, json.encode(history))
  if not ok then return nil, tostring(written) end
  if not written then return nil, "Unable to write " .. path .. ": " .. tostring(write_err) end
  return true
end

-- Append a run, keep the newest MAX_RUNS, and track the best score (ties keep
-- the earlier run). Returns true when the run is a new best.
function Scoring.record_run(history, run, max_runs)
  max_runs = max_runs or Scoring.MAX_RUNS
  add_totals(history.totals, run)
  history.runs[#history.runs + 1] = run
  while #history.runs > max_runs do table.remove(history.runs, 1) end
  if not history.best or (run.peak_score or run.score) > (history.best.peak_score or history.best.score) then
    history.best = run
    return true
  end
  return false
end

function Scoring.format_history(history, limit)
  local lines = {}
  if history.best then lines[1] = "Best: " .. Scoring.format_run(history.best) end
  local first = math.max(1, #history.runs - (limit or #history.runs) + 1)
  for index = #history.runs, first, -1 do
    lines[#lines + 1] = ("#%d %s"):format(index, Scoring.format_run(history.runs[index]))
  end
  return table.concat(lines, "\n")
end

return Scoring
