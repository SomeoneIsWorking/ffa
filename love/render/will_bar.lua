local WillBar = {}
WillBar.MAX_CHARGE = 0x40
WillBar.FILL_CELLS = 16
WillBar.CHARGE_PER_CELL = 4
WillBar.FULL_TILE, WillBar.EMPTY_TILE = 0xF9, 0xFA

function WillBar.tiles(empty_row, charge)
    if type(empty_row) ~= "table" or #empty_row ~= 20 then
        return nil, "Will bar requires the source 20-tile empty row"
    end
    if type(charge) ~= "number" or charge ~= math.floor(charge)
        or charge < 0 or charge > WillBar.MAX_CHARGE then
        return nil, "Will charge must be in the source range 0..$40"
    end
    local row = {}
    for index, tile_id in ipairs(empty_row) do row[index] = tile_id end
    local full_cells = math.floor(charge / WillBar.CHARGE_PER_CELL)
    local partial_steps = charge % WillBar.CHARGE_PER_CELL
    for cell = 0, WillBar.FILL_CELLS - 1 do
        if cell < full_cells then row[cell + 3] = WillBar.FULL_TILE
        elseif cell == full_cells and partial_steps > 0 then
            row[cell + 3] = WillBar.EMPTY_TILE + partial_steps
        end
    end
    return row
end

return WillBar
