local json = require("json")
local maze = require("maze")
local Level = require("level")
local Scoring = require("scoring")
local Game = require("game")

return function(suite, new_game)
  print("\nTesting seeded native randomness...")
  local function draws(seed)
    maze.seed(seed)
    local values, in_range = {}, true
    for _ = 1, 100 do
      local integer, float = maze.get_int(-3, 7), maze.get_float(-0.5, 0.5)
      values[#values + 1] = {integer, float}
      in_range = in_range and integer % 1 == 0 and integer >= -3 and integer <= 7
        and float >= -0.5 and float <= 0.5
    end
    return json.encode(values), in_range
  end
  local first, in_range = draws(123)
  suite:assert_true(in_range, "Native integer and float draws stay inside their requested ranges")
  suite:assert_equal(draws(123), first, "Reseeding repeats mixed native integer and float draws")
  suite:assert_true(draws(124) ~= first, "Different native seeds produce different sequences")
  suite:assert_equal(maze.get_int(7, 7), 7, "Native integer bounds are inclusive")
  suite:assert_equal(draws(2147483647), draws(2147483647), "The maximum supported seed is reproducible")

  local function config(seed, legacy)
    local value = json.decode(assert(love.filesystem.read("init.json")))
    value.seed = seed
    value.scores = "rng-tests.json"
    if legacy then value.maze_file = nil else value.maze_file = "test_mazes.json" end
    return value
  end

  local function snapshot(game, cosmetic_noise)
    local result = {seed = game.level_seed, cells = {}, books = {}, spawns = {}, ticks = {}, abilities = {}}
    for id = 0, #game.distances - 1 do
      local cell = game.cells[id]
      result.cells[#result.cells + 1] = {cell.distance, cell.links}
    end
    for _, board in ipairs(game.boards) do result.books[#result.books + 1] = board.book_def.index end
    for _, entity in ipairs(game.entities.list) do
      result.spawns[#result.spawns + 1] = {entity.type, entity.cell}
    end
    game.book_inventory = {"shield", "speed", "surge"}
    for _ = 1, 12 do
      if cosmetic_noise then
        for _ = 1, 5 do
          game.effects:comment("path_step", 0, 0)
          game.effects:shake(2)
          game.effects:shake_offset()
        end
      end
      local events = game.entities:update(game.entities.move_interval, game.player_cell)
      local positions = {}
      for _, entity in ipairs(game.entities.list) do positions[#positions + 1] = entity.cell end
      result.ticks[#result.ticks + 1] = {positions, events}
      game.ability_cooldown, game.active_powers = 0, {}
      assert(game:activate_ability())
      result.abilities[#result.abilities + 1] = next(game.active_powers)
    end
    return json.encode(result)
  end

  local function session(seed, legacy, cosmetic_noise)
    local game = new_game(config(seed, legacy))
    game.music:stop()
    game:resume_game()
    local first_group = snapshot(game, cosmetic_noise)
    game:start_level(game.shift_index)
    local second_group = snapshot(game, cosmetic_noise)
    return first_group .. "\n" .. second_group, game
  end
  for _, legacy in ipairs({true, false}) do
    local expected = session(12345, legacy, false)
    -- Unrelated maze generation must not influence the next game's sequence.
    assert(Level.generate(1, 9876))
    suite:assert_equal(session(12345, legacy, true), expected,
      (legacy and "Legacy" or "JSON") .. " sessions repeat mazes, books, spawns, movement, and abilities despite cosmetic draws")
  end

  local _, game = session(2147483647, true, false)
  suite:assert_equal(game.level_seed, 1, "Generation seeds wrap without using nondeterministic seed zero")
  suite:assert_equal(game.level.seed, 1, "Legacy maze generation receives the derived gameplay seed")
  local run = game:finish_run("quit")
  suite:assert_equal(run.seed, 2147483647, "Run summaries retain the original seed, not the derived level seed")
  local history = assert(Scoring.load(game.config.scores, Game.scores_filesystem))
  suite:assert_equal(history.runs[#history.runs].seed, run.seed, "The run seed survives score history persistence")
  for _, invalid in ipairs({0, -1, 0.5, 2147483648, "123", false}) do
    local ok, err = pcall(new_game, config(invalid, true))
    suite:assert_true(not ok and tostring(err):find("seed must be an integer", 1, true) ~= nil,
      "Invalid gameplay seed fails explicitly: " .. tostring(invalid))
  end
end
