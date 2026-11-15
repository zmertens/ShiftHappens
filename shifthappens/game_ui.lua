local Grader = require("grader")
local UI = {}

function UI.status(game)
  if game.phase == "paused" then return "Paused" end
  if game.phase == "transitioning" then return game.level_transition.message end
  if game.phase == "loss" then return "Out of points - return to your cheese checkpoint" end
  return ("Board %d/%d | Follow the mouse, or explore for bonuses | Shift: cheese checkpoint")
    :format(game.active_board, #game.boards)
end

function UI.options(game)
  return {game.run.cheeses > 0 and "Continue" or "Start",
    "Grader: " .. game.grader.ruleset.name, "About / Rules", "Exit"}
end

function UI.keypressed(game, key)
  if game.phase ~= "paused" then return end
  if key == "up" then
    game.menu_selection = (game.menu_selection - 2) % #UI.options(game) + 1
  elseif key == "down" then
    game.menu_selection = game.menu_selection % #UI.options(game) + 1
  elseif key == "return" or key == "space" then
    if game.about_open then game.about_open = false
    elseif game.menu_selection == 1 then game:resume_game()
    elseif game.menu_selection == 2 then game:set_grader(Grader.next_key(game.grader.key))
    elseif game.menu_selection == 3 then game.about_open = true
    else love.event.quit() end
  end
end

function UI.mousepressed(game, x, y)
  local height = game:get_layout().status_y
  if game.about_open then game.about_open = false; return end
  for index = 1, #UI.options(game) do
    local top = height * (0.4 + (index - 1) * 0.08)
    if x >= 0 and x < love.graphics.getWidth() and y >= top and y < top + game.font:getHeight() + 8 then
      game.menu_selection = index
      UI.keypressed(game, "return")
      return
    end
  end
end

function UI.draw_menu(game)
  local width, height = love.graphics.getWidth(), game:get_layout().status_y
  love.graphics.setColor(0, 0, 0, 0.8)
  love.graphics.rectangle("fill", 0, 0, width, height)
  love.graphics.setColor(1, 1, 1)
  love.graphics.printf("Shift Happens", 0, height * 0.2, width, "center")
  if game.about_open then
    local rules = "Follow the mouse's yellow trail, or explore for bonus books.\n"
      .. "Cheese saves your position and points. Shift returns to the last cheese.\n"
      .. "Earn the target points to win. Fire and snakes cost points."
    love.graphics.printf(rules .. "\n\n" .. table.concat(game.config.about_details, "\n"),
      width * 0.1, height * 0.32, width * 0.8, "center")
    love.graphics.printf("Enter / A / tap: back", 0, height * 0.85, width, "center")
    return
  end
  for index, option in ipairs(UI.options(game)) do
    local prefix = index == game.menu_selection and "> " or "  "
    love.graphics.printf(prefix .. option, 0, height * (0.4 + (index - 1) * 0.08), width, "center")
  end
  love.graphics.printf("Arrows / D-pad: select    Enter / A / click: choose    Esc / Start: resume",
    0, height * 0.78, width, "center")
  local controls
  if game.config.auto_run then
    controls = "Auto-run    Space / A: jump    Shift: checkpoint    B: book powers"
  elseif game.config.platform_movement then
    controls = "A / D: move    Space: jump    Q / E: rotate    Shift: checkpoint    B: powers"
  else
    controls = "Shift: checkpoint    Space / A: hop    Q / E: rotate    B: book powers"
  end
  love.graphics.printf(controls,
    0, height * 0.86, width, "center")
end

function UI.draw_scoreboard(game)
  local width, height = love.graphics.getWidth(), game:get_layout().status_y
  local history = game.score_history
  local best = history and history.best
  local high = math.max(game.run.peak_score, best and (best.peak_score or best.score) or 0)
  local totals = history and history.totals or game.session_totals
  love.graphics.setColor(0, 0, 0, 0.85)
  love.graphics.rectangle("fill", 0, 0, width, height)
  love.graphics.setColor(1, 1, 1)
  local text = ("Out of points\n\nHighest score: %d\nGames won: %d\nLevels played: %d\n\n")
    :format(high, totals.games_won, totals.levels_played)
  text = text .. "Press a key, gamepad button, click, or tap to return to your last cheese.\nEsc: menu"
  love.graphics.printf(text, width * 0.1, height * 0.25, width * 0.8, "center")
end

function UI.draw(game, layout, ability_names)
  love.graphics.setColor(0.08, 0.08, 0.1, 1)
  love.graphics.rectangle("fill", 0, layout.status_y, love.graphics.getWidth(), layout.status_height)
  local active = {}
  for name, remaining in pairs(game.active_powers) do
    active[#active + 1] = ("%s %ds"):format(ability_names[name], math.ceil(remaining))
  end
  table.sort(active)
  local lines = {
    ("Score %d | Target %d/%d | Books %d | Cheese %d")
      :format(game.score, math.max(0, game.run.progress), game.run.target, game.books_collected, game.run.cheeses),
    ("Grader: %s | Powers: %s | Ability: %s")
      :format(game.grader.ruleset.name, #active > 0 and table.concat(active, ", ") or "none",
        game.ability_cooldown > 0 and ("%ds"):format(math.ceil(game.ability_cooldown)) or "ready"),
    UI.status(game),
  }
  if game.score_history_error then lines[3] = "Score saving failed: " .. game.score_history_error end
  for index, text in ipairs(lines) do
    love.graphics.setColor(index == 3 and {0.55, 0.9, 1, 1} or {1, 1, 1, 1})
    local width = math.max(1, love.graphics.getWidth() - 24)
    local scale = math.min(1, width / math.max(1, game.font:getWidth(text)))
    love.graphics.printf(text, 12, layout.status_y + 8 + (index - 1) * 22, width / scale, "left", 0, scale, scale)
  end
  if game.phase == "paused" then UI.draw_menu(game)
  elseif game.phase == "loss" then UI.draw_scoreboard(game) end
end

return UI
