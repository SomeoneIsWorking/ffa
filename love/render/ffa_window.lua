local Codes = require("love.assets.ffa_text_codes")

local Window = {}
Window.SCREEN_WIDTH, Window.SCREEN_HEIGHT = 20, 18

local TOP_LEFT, TOP, TOP_RIGHT = 0x77, 0x78, 0x79
local MIDDLE_LEFT, BLANK, MIDDLE_RIGHT = 0x7A, 0x7F, 0x7B
local BOTTOM_LEFT, BOTTOM, BOTTOM_RIGHT = 0x7C, 0x7D, 0x7E

local function integer(value)
    return type(value) == "number" and value == math.floor(value)
end

function Window.rows(record, first_visible_row, visible_rows)
    if type(record) ~= "table" or not integer(record.x) or not integer(record.y)
        or not integer(record.width_delta) or not integer(record.height_delta)
        or record.x < 0 or record.y < 0 or record.width_delta < 2 or record.height_delta < 2
        or record.x + record.width_delta + 1 > Window.SCREEN_WIDTH
        or record.y + record.height_delta + 1 > Window.SCREEN_HEIGHT then
        return nil, "FFA window record is outside the 20x18 source tile screen"
    end
    local outer_rows = record.height_delta + 1
    if not integer(first_visible_row) or not integer(visible_rows)
        or first_visible_row < 0 or visible_rows < 0
        or first_visible_row + visible_rows > outer_rows then
        return nil, "FFA window visible row range is outside its source height"
    end
    local rows = {}
    for row = first_visible_row, first_visible_row + visible_rows - 1 do
        local left, center, right = MIDDLE_LEFT, BLANK, MIDDLE_RIGHT
        if row == 0 then left, center, right = TOP_LEFT, TOP, TOP_RIGHT
        elseif row == outer_rows - 1 then left, center, right = BOTTOM_LEFT, BOTTOM, BOTTOM_RIGHT end
        local tiles = { left }
        for _ = 1, record.width_delta - 1 do tiles[#tiles + 1] = center end
        tiles[#tiles + 1] = right
        rows[#rows + 1] = tiles
    end
    return rows
end

function Window.text_lines(line_count, outer_rows, first_visible_row, visible_rows)
    if not integer(line_count) or not integer(outer_rows) or line_count < 0 or outer_rows <= 0
        or not integer(first_visible_row) or not integer(visible_rows)
        or first_visible_row < 0 or visible_rows < 0
        or first_visible_row + visible_rows > outer_rows
        or line_count > 0 and 1 + (line_count - 1) * 2 >= outer_rows then
        return nil, "FFA window text row range is invalid"
    end
    local indices = {}
    for line_index = 1, line_count do
        local source_row = 1 + (line_index - 1) * 2
        if source_row >= first_visible_row and source_row < first_visible_row + visible_rows then
            indices[#indices + 1] = line_index
        end
    end
    return indices
end

function Window.metrics(width, height)
    local scale = math.min(width / (Window.SCREEN_WIDTH * 8), height / (Window.SCREEN_HEIGHT * 8))
    return { scale = scale, left = (width - Window.SCREEN_WIDTH * 8 * scale) / 2,
        top = (height - Window.SCREEN_HEIGHT * 8 * scale) / 2 }
end

function Window.position(record, metrics, column, row)
    return metrics.left + (record.x + column) * 8 * metrics.scale,
        metrics.top + (record.y + row) * 8 * metrics.scale
end

-- The paper under rows `first` to `last` of a frame of `rows`: as far as the frame's own line, so that no corner of it shows outside.
local RIM = 2
local function paper(font, x, y, columns, rows, first, last, scale)
    local panel, rim = font:panel_color(), RIM * scale
    local top, bottom = y + first * 8 * scale + (first == 0 and rim or 0), y + (last + 1) * 8 * scale - (last == rows - 1 and rim or 0)
    love.graphics.setColor(panel[1], panel[2], panel[3], 1)
    love.graphics.rectangle("fill", x + rim, top, columns * 8 * scale - 2 * rim, bottom - top)
end

function Window.draw(font, record, first_visible_row, visible_rows, metrics)
    local rows, err = Window.rows(record, first_visible_row, visible_rows)
    if not rows then return false, err end
    if #rows == 0 then return true end
    local x, y = Window.position(record, metrics, 0, 0)
    paper(font, x, y, record.width_delta + 1, record.height_delta + 1, first_visible_row, first_visible_row + visible_rows - 1, metrics.scale)
    for row_index, row in ipairs(rows) do
        for column_index, tile_id in ipairs(row) do
            local tile_x, tile_y = Window.position(record, metrics, column_index - 1,
                first_visible_row + row_index - 1)
            local drawn, draw_error = font:draw_tile(tile_id, tile_x, tile_y, metrics.scale)
            if not drawn then return false, draw_error end
        end
    end
    return true
end

-- The port's own windows: FFA's frame anywhere on the screen, `columns` by `rows` of its tiles.
function Window.frame(font, x, y, columns, rows, scale)
    local size = 8 * scale
    paper(font, x, y, columns, rows, 0, rows - 1, scale)
    love.graphics.setColor(1, 1, 1, 1)
    for row = 0, rows - 1 do
        local left, middle, right = MIDDLE_LEFT, nil, MIDDLE_RIGHT
        if row == 0 then left, middle, right = TOP_LEFT, TOP, TOP_RIGHT
        elseif row == rows - 1 then left, middle, right = BOTTOM_LEFT, BOTTOM, BOTTOM_RIGHT end
        assert(font:draw_tile(left, x, y + row * size, scale))
        for column = 1, middle and columns - 2 or 0 do assert(font:draw_tile(middle, x + column * size, y + row * size, scale)) end
        assert(font:draw_tile(right, x + (columns - 1) * size, y + row * size, scale))
    end
end

-- The pointer before a chosen line, in the space of one letter.
function Window.pointer(font, x, y, scale)
    local ink = font.atlas.colors[4]
    love.graphics.setColor(ink[1], ink[2], ink[3], 1)
    love.graphics.polygon("fill", x + 1.5 * scale, y + scale, x + 6.5 * scale, y + 4 * scale, x + 1.5 * scale, y + 7 * scale)
    love.graphics.setColor(1, 1, 1, 1)
end

-- What FFA's letters lack becomes a space.
function Window.writable(text)
    return (text:gsub(".", function(character) return Codes.encode_direct(character) and character or " " end))
end

-- A sentence in lines of at most `columns` letters.
function Window.wrap(text, columns)
    local lines, line = {}, ""
    for word in Window.writable(text):gmatch("%S+%s*") do
        if #line + #word:gsub("%s+$", "") > columns and line ~= "" then lines[#lines + 1], line = line, "" end
        line = line .. word
    end
    lines[#lines + 1] = line
    for index, text_line in ipairs(lines) do lines[index] = text_line:gsub("%s+$", "") end
    return lines
end

return Window
