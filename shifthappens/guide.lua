local maze = require("maze")
local Level = require("level")

local Guide = {}
Guide.__index = Guide
Guide.LEAD = 4
Guide.CHEESE_INTERVAL = 10
Guide.SPEED_RATIO = 1.1

local function position_key(row, column)
  return row .. ":" .. column
end

function Guide.new(boards, cells, auto_run, platform_movement)
  local self = setmetatable({boards = boards, cells = cells, auto_run = auto_run == true,
    platform_movement = platform_movement == true and not auto_run}, Guide)
  for _, board in ipairs(boards) do
    board.scoring_path = board.scoring_path or Level.shortest_path(cells, board.start_cell, board.goal_cell)
    board.path_step_by_cell, board.visited_path_cells, board.scored_path_cells = {}, {}, {}
    board.path_score, board.path_score_total = 0, (#board.scoring_path - 1) * #board.scoring_path / 2
    for index, id in ipairs(board.scoring_path) do board.path_step_by_cell[id] = index - 1 end
    board.cheese_cells = {}
    for index = 2, #board.scoring_path, Guide.CHEESE_INTERVAL do
      board.cheese_cells[#board.cheese_cells + 1] = board.scoring_path[index]
    end
    local bonus_cells = {}
    for id = board.id_offset, board.id_offset + board.rows * board.columns - 1 do
      if board.path_step_by_cell[id] == nil then bonus_cells[#bonus_cells + 1] = id end
    end
    board.book_cell = #bonus_cells > 0 and bonus_cells[maze.get_int(1, #bonus_cells)] or nil
    board.book_collected = false
  end
  if self.auto_run then self:build_route()
  elseif self.platform_movement then self:build_platform_paths() end
  return self
end

function Guide:build_platform_paths()
  self.platforms, self.platform_cells = {}, {}
  for index, board in ipairs(self.boards) do
    local previous = self.boards[index - 1]
    local entry_row = previous and math.min(previous.rows, board.rows) or 1
    local entry = board.id_offset + (entry_row - 1) * board.columns
    board.mouse_path = Level.shortest_path(self.cells, entry, board.goal_cell)
    local next_board = self.boards[index + 1]
    if next_board then
      -- Meet the next board on a shared row, even when it is shorter.
      for row = board.rows - 1, math.min(board.rows, next_board.rows), -1 do
        board.mouse_path[#board.mouse_path + 1] = board.id_offset + row * board.columns - 1
      end
    end
    for _, id in ipairs(board.mouse_path) do
      if not self.platform_cells[id] then
        self.platform_cells[id] = true
        self.platforms[#self.platforms + 1] = self.cells[id]
      end
    end
  end
end

function Guide:build_route()
  local by_position = {}
  for id, cell in pairs(self.cells) do
    by_position[position_key(cell.row, cell.column)] = id
  end
  self.route, self.route_cells, self.route_index_by_cell = {}, {}, {}
  local function append(id)
    assert(id ~= nil, "Unable to stitch guide route through the configured boards")
    if self.route[#self.route] == id then return end
    self.route[#self.route + 1] = id
    self.route_cells[id] = true
    self.route_index_by_cell[id] = self.route_index_by_cell[id] or #self.route
  end
  local function bridge(from_id, to_id)
    local from, target = self.cells[from_id], self.cells[to_id]
    local row, column = from.row, from.column
    while row > target.row do
      row = row - 1
      append(by_position[position_key(row, column)])
    end
    while row < target.row do
      row = row + 1
      append(by_position[position_key(row, column)])
    end
    while column < target.column do
      column = column + 1
      append(by_position[position_key(row, column)])
    end
    while column > target.column do
      column = column - 1
      append(by_position[position_key(row, column)])
    end
  end
  for index, board in ipairs(self.boards) do
    for _, id in ipairs(board.scoring_path) do append(id) end
    local next_board = self.boards[index + 1]
    if next_board then bridge(board.goal_cell, next_board.start_cell) end
  end
  bridge(self.boards[#self.boards].goal_cell, self.boards[1].start_cell)
  assert(#self.route > 1, "Auto-run requires at least two route cells")
end

function Guide:nearest_route_index(cell_id)
  local exact = self.route_index_by_cell and self.route_index_by_cell[cell_id]
  if exact then return exact end
  local from = self.cells[cell_id]
  local best, distance = 1, math.huge
  for index, id in ipairs(self.route or {}) do
    local cell = self.cells[id]
    local next_distance = math.abs(from.row - cell.row) + math.abs(from.column - cell.column)
    if next_distance < distance then best, distance = index, next_distance end
  end
  return best
end

function Guide:nearest_index(board, cell_id)
  local from = self.cells[cell_id]
  local best, distance = 1, math.huge
  for index, id in ipairs(board.scoring_path) do
    local cell = self.cells[id]
    local next_distance = math.abs(from.row - cell.row) + math.abs(from.column - cell.column)
    if next_distance < distance then best, distance = index, next_distance end
  end
  return best
end

function Guide:spawn_mouse(board, entities, cell_id)
  if self.auto_run then
    return self:spawn_route_mouse(entities, self:nearest_route_index(cell_id))
  end
  if self.platform_movement and board.mouse then return board.mouse end
  if board.mouse then entities:remove(board.mouse) end
  local path = board.mouse_path or board.scoring_path
  local index = self.platform_movement and 1
    or math.min(#path, self:nearest_index(board, cell_id) + Guide.LEAD)
  local mouse = entities:spawn("mouse", path[index])
  mouse.guide, mouse.path_index, mouse.fraction = true, index, 0
  board.mouse = mouse
  board.visited_path_cells[mouse.cell] = true
  return mouse
end

function Guide:spawn_route_mouse(entities, route_index)
  if self.mouse then entities:remove(self.mouse) end
  local index = (route_index - 1 + Guide.LEAD) % #self.route + 1
  local mouse = entities:spawn("mouse", self.route[index])
  mouse.guide, mouse.route_index, mouse.fraction = true, index, 0
  self.mouse = mouse
  self.boards[self.cells[mouse.cell].board_id].visited_path_cells[mouse.cell] = true
  return mouse
end

function Guide:populate(entities)
  if self.auto_run then
    for _, board in ipairs(self.boards) do
      for _, id in ipairs(board.cheese_cells) do entities:spawn("cheese", id) end
    end
    self:spawn_route_mouse(entities, 1)
    return
  end
  for _, board in ipairs(self.boards) do
    for _, id in ipairs(board.cheese_cells) do entities:spawn("cheese", id) end
    if not self.platform_movement or board == self.boards[1] then
      self:spawn_mouse(board, entities, board.start_cell)
    end
  end
end

function Guide:visit(cell_id)
  local board = self.boards[self.cells[cell_id].board_id]
  local step = board.path_step_by_cell[cell_id]
  if step == nil then return 0 end
  board.visited_path_cells[cell_id] = true
  if board.scored_path_cells[cell_id] then return 0 end
  board.scored_path_cells[cell_id] = true
  board.path_score = board.path_score + step
  return step
end

function Guide:catch(cell_id, entities)
  if self.auto_run then
    if not self.mouse or self.mouse.cell ~= cell_id then return false end
    self:spawn_route_mouse(entities, self:nearest_route_index(cell_id))
    return true
  end
  local board = self.boards[self.cells[cell_id].board_id]
  if not board.mouse or board.mouse.cell ~= cell_id then return false end
  if self.platform_movement then return false end
  self:spawn_mouse(board, entities, cell_id)
  return true
end

function Guide:update(dt, player_speed, player_points, player_cell, entities)
  if self.auto_run then
    local contacts = {}
    local mouse = self.mouse
    mouse.points, mouse.speed = player_points, player_speed * Guide.SPEED_RATIO
    local remaining = dt * mouse.speed
    while remaining > 0 do
      local distance = math.min(remaining, 1 - mouse.fraction)
      mouse.fraction = mouse.fraction + distance
      remaining = remaining - distance
      if mouse.fraction >= 1 then
        local previous = self.cells[mouse.cell]
        mouse.route_index = mouse.route_index % #self.route + 1
        mouse.fraction = 0
        mouse.cell = self.route[mouse.route_index]
        local cell = self.cells[mouse.cell]
        mouse.facing = cell.row ~= previous.row and (cell.row > previous.row and "down" or "up")
          or (cell.column > previous.column and "right" or "left")
        self.boards[cell.board_id].visited_path_cells[mouse.cell] = true
        if mouse.cell == player_cell then
          self:spawn_route_mouse(entities, self:nearest_route_index(player_cell))
          contacts[#contacts + 1] = player_cell
          break
        end
      end
    end
    local cell = self.cells[mouse.cell]
    local next_cell = self.cells[self.route[mouse.route_index % #self.route + 1]]
    mouse.row = cell.row + (next_cell.row - cell.row) * mouse.fraction
    mouse.column = cell.column + (next_cell.column - cell.column) * mouse.fraction
    return contacts
  end
  local contacts = {}
  for _, board in ipairs(self.boards) do
    local mouse = board.mouse
    if mouse then
      local path = board.mouse_path or board.scoring_path
      mouse.points, mouse.speed = player_points, player_speed * Guide.SPEED_RATIO
      local remaining = dt * mouse.speed
      while remaining > 0 and mouse.path_index < #path do
        local distance = math.min(remaining, 1 - mouse.fraction)
        mouse.fraction = mouse.fraction + distance
        remaining = remaining - distance
        if mouse.fraction >= 1 then
          local previous = self.cells[mouse.cell]
          mouse.path_index, mouse.fraction = mouse.path_index + 1, 0
          mouse.cell = path[mouse.path_index]
          local cell = self.cells[mouse.cell]
          mouse.facing = cell.row ~= previous.row and (cell.row > previous.row and "down" or "up")
            or (cell.column > previous.column and "right" or "left")
          board.visited_path_cells[mouse.cell] = true
          if mouse.cell == player_cell and not self.platform_movement then
            self:spawn_mouse(board, entities, player_cell)
            contacts[#contacts + 1] = player_cell
            break
          end
        end
      end
      local cell = self.cells[mouse.cell]
      local next_cell = self.cells[path[math.min(#path, mouse.path_index + 1)]]
      mouse.row = cell.row + (next_cell.row - cell.row) * mouse.fraction
      mouse.column = cell.column + (next_cell.column - cell.column) * mouse.fraction
    end
  end
  if self.platform_movement then
    for index, board in ipairs(self.boards) do
      if board.mouse and board.mouse.path_index == #board.mouse_path then
        local next_board = self.boards[index + 1]
        if next_board and not next_board.mouse then
          self:spawn_mouse(next_board, entities, next_board.mouse_path[1])
          break
        end
      end
    end
  end
  return contacts
end

return Guide
