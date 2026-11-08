local Level = require("level")
local World = {}

function World.generate(configs, shift, generation)
  local world = {boards={}, cells={}, distances={}, lines={}, rows=0, columns=0,
    name=Level.SHIFTS[shift].name, shift_index=shift}
  local offset = 0
  for index, config in ipairs(configs) do
    local board = Level.generate_config(config, generation)
    board.id, board.column_offset, board.id_offset = index, world.columns, offset
    board.start_cell, board.goal_cell = offset, offset + board.rows * board.columns - 1
    local global_cells = {}
    for local_id, cell in pairs(board.cells) do
      cell.local_id, cell.board_id = local_id, index
      cell.id = local_id + offset
      cell.local_column = cell.column
      cell.column = cell.column + board.column_offset
      for direction, neighbor in pairs(cell.links) do cell.links[direction] = neighbor + offset end
      global_cells[cell.id], world.cells[cell.id] = cell, cell
      world.distances[cell.id + 1] = cell.distance
    end
    board.cells = global_cells
    board.scoring_path = Level.shortest_path(board.cells, board.start_cell, board.goal_cell)
    world.boards[index] = board
    world.rows = math.max(world.rows, board.rows)
    world.columns = world.columns + board.columns
    offset = offset + board.rows * board.columns
  end
  return world
end

function World.cell_at(world, row, column)
  if row % 1 ~= 0 or column % 1 ~= 0 then return nil end
  for _, board in ipairs(world.boards) do
    local local_column = column - board.column_offset
    if row >= 1 and row <= board.rows and local_column >= 1 and local_column <= board.columns then
      return board.id_offset + (row - 1) * board.columns + local_column - 1
    end
  end
end

return World
