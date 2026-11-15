return function(suite, game)
  local tile_batch, book_batch = game.tile_batch, game.book_batch
  local fixture = setmetatable({
    tile_batch = tile_batch, book_batch = book_batch, cells = {}, boards = {},
    colors = {}, target_colors = {}, color_transition = 0.37,
    book_defs = game.book_defs,
  }, getmetatable(game))
  local layout = {x = -3.25, y = 2.5, tile_width = 23.5, tile_height = 23.5, visible_cells = {}}
  for id = 0, 23 do
    local cell = {row = math.floor(id / 6) + 1, column = id % 6 + 1, board_id = id + 1}
    fixture.cells[id], layout.visible_cells[id] = cell, cell
    fixture.colors[id + 1] = {0.15, id / 30, 0.7}
    fixture.target_colors[id + 1] = {0.8, 0.4, id / 30}
    fixture.boards[id + 1] = {
      id = id + 1, book_cell = id, visited_path_cells = {[id] = id % 2 == 0},
      path_step_by_cell = {[id] = 1},
      book_def = game.book_defs[id % #game.book_defs + 1],
    }
  end
  local function reference_tiles(source, viewport)
    source, viewport = source or fixture, viewport or layout
    for id, cell in pairs(viewport.visible_cells) do
      local x = viewport.x + (cell.column - 1) * viewport.tile_width
      local y = viewport.y + (cell.row - 1) * viewport.tile_height
      local color, target, t = source.colors[id + 1], source.target_colors[id + 1], source.color_transition
      love.graphics.setColor(color[1] + (target[1] - color[1]) * t,
        color[2] + (target[2] - color[2]) * t, color[3] + (target[3] - color[3]) * t, 0.92)
      love.graphics.rectangle("fill", x, y, viewport.tile_width - viewport.tile_gap, viewport.tile_height - viewport.tile_gap)
      if source.boards[cell.board_id].path_step_by_cell[id] ~= nil then
        love.graphics.setColor(1, 1, 0, source.boards[cell.board_id].visited_path_cells[id] and 0.5 or 0.12)
        love.graphics.rectangle("fill", x, y, viewport.tile_width - viewport.tile_gap, viewport.tile_height - viewport.tile_gap)
      end
    end
  end
  local function reference_books()
    for _, board in ipairs(fixture.boards) do
      if not board.book_collected and layout.visible_cells[board.book_cell] then
        local cell = fixture.cells[board.book_cell]
        local bob = math.sin(love.timer.getTime() * 3 + board.id) * layout.tile_height * 0.05
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(game.book_image, board.book_def.quad,
          layout.x + (cell.column - 1) * layout.tile_width,
          layout.y + (cell.row - 1) * layout.tile_height + bob,
          0, layout.tile_width / 16, layout.tile_height / 16)
      end
    end
  end
  local canvas = love.graphics.newCanvas(144, 104)
  local function render(draw)
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.clear(0.03, 0.05, 0.08, 1)
    love.graphics.setBlendMode("alpha")
    -- Neither batch may inherit the caller's tint.
    love.graphics.setColor(0.1, 0.2, 0.3, 0.4)
    draw()
    love.graphics.pop()
    return canvas:newImageData()
  end
  local function max_difference(a, b)
    local difference = 0
    for y = 0, a:getHeight() - 1 do
      for x = 0, a:getWidth() - 1 do
        local ar, ag, ab, aa = a:getPixel(x, y)
        local br, bg, bb, ba = b:getPixel(x, y)
        difference = math.max(difference, math.abs(ar - br), math.abs(ag - bg), math.abs(ab - bb), math.abs(aa - ba))
      end
    end
    return difference
  end
  for _, gap in ipairs({0, 1}) do
    layout.tile_gap = gap
    for _, transition in ipairs({0, 0.37, 1}) do
      fixture.color_transition = transition
      local reference = render(reference_tiles)
      local batched = render(function() fixture:draw_tiles(layout) end)
      -- SpriteBatch stores per-sprite tint as normalized bytes.
      suite:assert_true(max_difference(reference, batched) <= 2 / 255,
        ("Batched tiles preserve pixels, overlays, fractional scrolling, gap %d and color blend %.2f"):format(gap, transition))
      suite:assert_equal(tile_batch:getCount(), 48, "Tile batch retains lit and unlit yellow path overlays")
    end
  end
  local original_time = love.timer.getTime
  love.timer.getTime = function() return 1.25 end
  local reference = render(reference_books)
  local batched = render(function() fixture:draw_books(layout) end)
  love.timer.getTime = original_time
  suite:assert_equal(batched:getString(), reference:getString(), "Batched books preserve atlas frames, placement and bobbing")
  suite:assert_equal(book_batch:getCount(), 24, "Book batch grows beyond its initial capacity")
  fixture.boards[1].book_collected = true
  layout.visible_cells[1] = nil
  render(function() fixture:draw_books(layout) end)
  suite:assert_equal(book_batch:getCount(), 22, "Book batches drop collected and offscreen goals on the next frame")
  layout.visible_cells = {}
  render(function() fixture:draw_tiles(layout); fixture:draw_books(layout) end)
  suite:assert_true(tile_batch:getCount() == 0 and book_batch:getCount() == 0, "Empty viewports clear stale sprites")

  local dimensions, get_width = love.graphics.getDimensions, love.graphics.getWidth
  for _, size in ipairs({{800, 600}, {1920, 1080}, {3840, 2160}}) do
    love.graphics.getDimensions = function() return size[1], size[2] end
    love.graphics.getWidth = function() return size[1] end
    game:update_camera()
    local viewport = game:get_layout()
    viewport.visible_cells = game:visible_cells(viewport)
    local visible, overlays = 0, 0
    for id, cell in pairs(viewport.visible_cells) do
      visible = visible + 1
      if game.boards[cell.board_id].path_step_by_cell[id] ~= nil then overlays = overlays + 1 end
    end
    local output = love.graphics.newCanvas(size[1], size[2])
    love.graphics.push("all")
    love.graphics.setCanvas(output)
    love.graphics.setShader()
    love.graphics.origin()
    game:draw_tiles(viewport)
    love.graphics.flushBatch()
    local before = love.graphics.getStats().drawcalls
    local start = love.timer.getTime()
    for _ = 1, 10 do game:draw_tiles(viewport) end
    love.graphics.flushBatch()
    local elapsed = (love.timer.getTime() - start) / 10
    local drawcalls = love.graphics.getStats().drawcalls - before
    reference_tiles(game, viewport)
    love.graphics.flushBatch()
    start = love.timer.getTime()
    for _ = 1, 10 do reference_tiles(game, viewport) end
    love.graphics.flushBatch()
    local reference_elapsed = (love.timer.getTime() - start) / 10
    love.graphics.pop()
    suite:assert_equal(drawcalls, 10, ("Board submits one draw per frame at %dx%d"):format(size[1], size[2]))
    suite:assert_equal(tile_batch:getCount(), visible + overlays, "Large-screen batch contains only visible tiles and overlays")
    suite:assert_true(tile_batch:getBufferSize() >= visible + overlays, "Tile batch grows to cover the viewport")
    print(("SpriteBatch %dx%d: %d tiles, %.2fms batched vs %.2fms rectangles CPU submission, %.0f draw/frame")
      :format(size[1], size[2], visible, elapsed * 1000, reference_elapsed * 1000, drawcalls / 10))
    output:release()
  end
  love.graphics.getDimensions, love.graphics.getWidth = dimensions, get_width
  game:update_camera()
  suite:assert_true(game.tile_batch == tile_batch and game.book_batch == book_batch, "Resizing reuses batch resources")
  canvas:release()
end
