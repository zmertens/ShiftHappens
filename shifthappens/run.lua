local Scoring = require("scoring")

local Run = {}
Run.__index = Run
Run.START_POINTS = 25

function Run.target_bounds(game_number, previous_target)
  local growth = 1.25 ^ (game_number - 1)
  local low = math.min(2147483647, math.ceil(100 * growth))
  if previous_target then low = math.min(2147483647, math.max(low, math.ceil(previous_target * 1.25))) end
  return low, math.min(2147483647, math.max(low, math.ceil(150 * growth)))
end

function Run.new(target)
  local scoreboard = Scoring.Scoreboard.new()
  scoreboard.total = Run.START_POINTS
  return setmetatable({
    target = target, points = Run.START_POINTS, progress = 0,
    peak_score = Run.START_POINTS, point_vector = {},
    scoreboard = scoreboard, checkpoint = nil, cheeses = 0,
    boards_played = {}, levels_played = 0, reported_levels = 0,
  }, Run)
end

function Run:add(event, amount)
  local points = self.scoreboard:add(event, amount)
  self.points = self.points + points
  self.progress = self.progress + points
  self.peak_score = math.max(self.peak_score, self.points)
  self.point_vector[#self.point_vector + 1] = points
  return points
end

function Run:visit_board(id)
  if self.boards_played[id] then return end
  self.boards_played[id] = true
  self.levels_played = self.levels_played + 1
end

function Run:save_checkpoint(cell)
  self.cheeses = self.cheeses + 1
  self.checkpoint = {
    cell = cell, points = self.points, progress = self.progress,
    vector_size = #self.point_vector,
  }
end

function Run:restore()
  local checkpoint = self.checkpoint
  self.points = checkpoint and checkpoint.points or Run.START_POINTS
  self.progress = checkpoint and checkpoint.progress or 0
  local size = checkpoint and checkpoint.vector_size or 0
  for index = #self.point_vector, size + 1, -1 do self.point_vector[index] = nil end
  self.scoreboard.total, self.scoreboard.level_points = self.points, self.progress
  return checkpoint and checkpoint.cell or 0
end

function Run:speed_multiplier()
  return 1 + math.log(1 + math.max(0, self.points - Run.START_POINTS) / 100) * 0.25
end

function Run:summary(outcome, seed)
  local result = self.scoreboard:summary(outcome, os.time())
  result.seed, result.peak_score = seed, self.peak_score
  result.wins, result.losses = outcome == "win" and 1 or 0, outcome == "loss" and 1 or 0
  result.outcomes = outcome == "win" and "W" or (outcome == "loss" and "L" or "")
  result.target, result.progress = self.target, self.progress
  result.levels_played = self.levels_played
  result.levels_played_delta = self.levels_played - self.reported_levels
  result.point_vector = {}
  for index, value in ipairs(self.point_vector) do result.point_vector[index] = value end
  return result
end

return Run
