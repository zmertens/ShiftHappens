-- Scoring tests are pure Lua (no LÖVE APIs) and use an in-memory filesystem.
local json = require("json")
local Scoring = require("scoring")

local function memory_fs(files)
  files = files or {}
  return {
    files = files,
    getInfo = function(path) return files[path] and {type = "file"} or nil end,
    read = function(path)
      if files[path] then return files[path] end
      return nil, "missing"
    end,
    write = function(path, data)
      files[path] = data
      return true
    end,
  }
end

return function(suite)
  print("\nTesting scoring statistics...")
  local game_scores = {97, 95, 89, 99, 89, 95, 96, 100, 98, 89}
  local stats = Scoring.stats(game_scores)
  suite:assert_equal(stats.count, 10, "Stats count every score")
  suite:assert_equal(stats.sum, 947, "Stats sum integer scores")
  suite:assert_equal(stats.mean, 94.7, "Stats mean")
  suite:assert_equal(stats.median, 95.5, "Even-length median averages the middle pair")
  suite:assert_equal(stats.mode, 89, "Mode is the most frequent value")
  suite:assert_equal(stats.mode_count, 3, "Mode frequency is reported")
  suite:assert_equal(stats.min, 89, "Stats minimum")
  suite:assert_equal(stats.max, 100, "Stats maximum")
  suite:assert_true(math.abs(stats.stddev - 4.026) < 0.001, "Population standard deviation")
  suite:assert_equal(Scoring.stats({3, 1, 2}).median, 2, "Odd-length median is the middle value")
  suite:assert_equal(Scoring.stats({5, 1, 5, 1}).mode, 1, "Mode ties pick the smallest value")
  suite:assert_equal(Scoring.stats({}).count, 0, "Empty data sets are allowed")
  suite:assert_true(Scoring.stats({}).mean == nil, "Empty data sets have no mean")
  suite:assert_true(not pcall(Scoring.stats, {1, 2.5}), "Non-integer scores are rejected")
  suite:assert_true(not pcall(Scoring.stats, {1, nil, 3}), "Sparse score tables are rejected")
  suite:assert_true(not pcall(Scoring.stats, {a = 1}), "Keyed score tables are rejected")

  print("\nTesting scoring grades...")
  suite:assert_equal(Scoring.round(2.5), 3, "Rounding is half up for positives")
  suite:assert_equal(Scoring.round(-2.5), -3, "Rounding is symmetric for negatives")
  suite:assert_equal(Scoring.percent(450, 600), 75, "Percent of par")
  suite:assert_equal(Scoring.percent(-50, 600), 0, "Percent clamps at zero")
  suite:assert_equal(Scoring.percent(900, 600), 100, "Percent clamps at one hundred")
  suite:assert_true(not pcall(Scoring.percent, 10, 0), "Par must be positive")
  suite:assert_equal(Scoring.letter(95), "S", "95 is an S")
  suite:assert_equal(Scoring.letter(84.9), "B", "Letters use strict lower bounds")
  suite:assert_equal(Scoring.letter(-10), "F", "Anything low is an F")
  suite:assert_equal(Scoring.letter(nil), "-", "No data has no letter")
  local grade = Scoring.grade({97, 60, 70, 69})
  suite:assert_equal(grade.outcomes, "WLWL", "Outcomes compare each score to the pass mark")
  suite:assert_equal(grade.wins, 2, "Wins counted")
  suite:assert_equal(grade.losses, 2, "Losses counted")
  suite:assert_equal(grade.letter, "B", "Grade letter comes from the mean (74)")
  suite:assert_equal(Scoring.grade(game_scores).letter, "A", "README sample grades as an A")
  suite:assert_equal(Scoring.grade({50}, 40).outcomes, "W", "Pass mark is configurable")
  suite:assert_equal(Scoring.format_stats(Scoring.stats({1, 2, 2})),
    "n=3 mean=1.7 median=2 mode=2 sd=0.5 min=1 max=2", "Stats format as a compact string")

  print("\nTesting incremental scoreboard...")
  local board = Scoring.Scoreboard.new()
  suite:assert_true(board:is_empty(), "New scoreboard is empty")
  suite:assert_equal(board:add("path_step", 1.5), 2, "Fractional grader points round per event")
  board:add("book_collected", 50)
  board:add("win", 500)
  local entry = board:complete_level(600, 3)
  suite:assert_equal(entry.points, 552, "Completed level keeps its point total")
  suite:assert_equal(entry.percent, 92, "Completed level is graded against par")
  suite:assert_equal(entry.difficulty, 3, "Completed level records its difficulty")
  suite:assert_equal(board.level_points, 0, "Level accumulator resets after completion")
  board:record_shift(1, false)
  suite:assert_equal(board.manual_shifts, 0, "Automatic shifts are not manual")
  board:add("snake_constricts", -5)
  board:record_shift(-1, true)
  suite:assert_equal(board.level_points, 0, "Manual shift abandons the partial level")
  suite:assert_equal(board.total, 547, "Abandoned points stay in the run total")
  suite:assert_equal(#board.levels, 1, "Abandoned levels are not graded")
  suite:assert_equal(board.abandoned_levels, 1, "Abandoned levels are counted")
  suite:assert_true(not pcall(board.record_shift, board, 0), "Shift direction is validated")
  suite:assert_true(not pcall(board.complete_level, board, 100, 0), "Difficulty is validated")
  local run = board:summary("loss", 1234)
  suite:assert_equal(run.grade, "A", "Run summary carries the letter grade")
  suite:assert_equal(run.outcomes, "W", "Run summary carries level outcomes")
  suite:assert_equal(run.peak_difficulty, 3, "Run summary tracks peak difficulty")
  suite:assert_equal(run.positive_shifts, 1, "Run summary counts positive shifts")
  suite:assert_equal(run.negative_shifts, 1, "Run summary counts negative shifts")
  suite:assert_equal(Scoring.format_run(run),
    "loss | 547 pts | grade A | levels 1 (W) | mean 92.0% sd 0.0 | peak difficulty 3 | shifts +1/-1",
    "Run formats as a one-line string")
  suite:assert_equal(tostring(Scoring.Scoreboard.new()),
    "in_progress | 0 pts | grade - | levels 0 | shifts +0/-0", "Scoreboard supports tostring")

  print("\nTesting score persistence...")
  local fs = memory_fs()
  local history = Scoring.load("scores.json", fs)
  suite:assert_equal(#history.runs, 0, "Missing score file loads an empty history")
  suite:assert_true(Scoring.record_run(history, run), "First run is the best run")
  local weaker = Scoring.Scoreboard.new():summary("quit", 1235)
  suite:assert_true(not Scoring.record_run(history, weaker), "Lower score is not a new best")
  suite:assert_true(Scoring.save(history, "scores.json", fs), "History saves")
  local reloaded = Scoring.load("scores.json", fs)
  suite:assert_equal(#reloaded.runs, 2, "Saved runs reload")
  suite:assert_equal(reloaded.best.score, 547, "Best run reloads")
  suite:assert_equal(reloaded.runs[1].percentages[1], 92, "Graded data set round-trips")
  suite:assert_equal(json.encode(reloaded), fs.files["scores.json"], "Encoding is deterministic")
  for _ = 1, 5 do Scoring.record_run(history, weaker, 3) end
  suite:assert_equal(#history.runs, 3, "History keeps only the newest runs")
  suite:assert_equal(history.best.score, 547, "Trimming history keeps the best run")
  suite:assert_true(Scoring.format_history(history, 1):find("^Best: loss | 547 pts") ~= nil,
    "History formats with the best run first")
  local corrupt = memory_fs({["scores.json"] = "{not json"})
  local missing, err = Scoring.load("scores.json", corrupt)
  suite:assert_true(missing == nil and err:find("Corrupt") ~= nil, "Corrupt history reports an error")
  local wrong = memory_fs({["scores.json"] = '{"version":99,"runs":[]}'})
  suite:assert_true(Scoring.load("scores.json", wrong) == nil, "Unknown history versions are rejected")
  local failing = memory_fs()
  failing.write = function() return false, "disk full" end
  local saved, save_err = Scoring.save(history, "scores.json", failing)
  suite:assert_true(not saved and save_err:find("disk full") ~= nil, "Write failures are reported")
  suite:assert_equal(json.encode({b = 1, a = {true, "x\n"}}), '{"a":[true,"x\\n"],"b":1}',
    "JSON encodes sorted objects, arrays, and escapes")
  suite:assert_true(not pcall(json.encode, {0 / 0}), "JSON rejects NaN")

  local lifetime = Scoring.new_history()
  Scoring.record_run(lifetime, {score = 0, peak_score = 200, outcome = "loss", levels_played_delta = 2}, 1)
  Scoring.record_run(lifetime, {score = 100, peak_score = 100, outcome = "win", levels_played_delta = 0}, 1)
  suite:assert_equal(lifetime.best.peak_score, 200, "High score compares peaks even when a run ends at zero")
  suite:assert_equal(lifetime.totals.games_won, 1, "Lifetime wins survive history trimming")
  suite:assert_equal(lifetime.totals.levels_played, 2, "Checkpoint retries do not duplicate lifetime levels played")
  suite:assert_true(Scoring.save(lifetime, "lifetime.json", fs), "Lifetime statistics save")
  suite:assert_equal(Scoring.load("lifetime.json", fs).totals.levels_played, 2, "Lifetime totals reload")
  local legacy = memory_fs({["old.json"] = '{"version":1,"runs":[{"score":12,"outcome":"win","levels":3}]}'})
  local migrated = assert(Scoring.load("old.json", legacy))
  suite:assert_true(migrated.totals.games_won == 1 and migrated.totals.levels_played == 3,
    "Older score files derive lifetime totals without losing existing runs")
  suite:assert_equal(#migrated.runs, 1, "History migration preserves old run records")
  local empty_legacy = memory_fs({["empty.json"] = '{"version":1,"runs":[]}'})
  local empty_history = assert(Scoring.load("empty.json", empty_legacy))
  suite:assert_true(Scoring.record_run(empty_history, weaker), "Empty legacy histories can record their first run")
  local invalid_totals = memory_fs({["bad.json"] = '{"version":1,"runs":[],"totals":{"games_won":-1,"levels_played":0}}'})
  suite:assert_equal(Scoring.load("bad.json", invalid_totals), nil, "Invalid lifetime totals fail explicitly, even without runs")
  local invalid_run = memory_fs({["bad.json"] = '{"version":1,"runs":[{"score":0,"levels_played_delta":"bad"}]}'})
  suite:assert_equal(Scoring.load("bad.json", invalid_run), nil, "Malformed level counts cannot crash history migration")
end
