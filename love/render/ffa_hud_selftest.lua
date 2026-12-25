local Palette = require("love.render.palette")
local Codes = require("love.assets.ffa_text_codes")
local HudTiles = require("love.assets.hud_tiles")
local Font = require("love.render.ffa_font")
local StatusHud = require("love.render.status_hud")
local WillBar = require("love.render.will_bar")
local NativeMenu = require("love.render.native_menu")
local Window = require("love.render.ffa_window")
local Status = require("love.render.status")
local Message = require("love.render.message")
local Npc = require("love.assets.npc")
local ChestScripts = require("love.assets.npc_chest_scripts")
local MessageDecoder = require("love.game.message_decoder")

local Selftest = {}

local function graphics_probe()
    local calls = { pixels = 0, draws = {}, fills = {}, released = 0 }
    local image = { setFilter = function(_, min, mag)
        assert(min == "nearest" and mag == "nearest")
    end, release = function() calls.released = calls.released + 1 end }
    local graphics = {
        newImage = function() return image end,
        newQuad = function(x, y, width, height, atlas_width, atlas_height)
            assert(width == 8 and height == 8 and atlas_width == 128
                and (atlas_height == 48 or atlas_height == 24))
            return { x = x, y = y }
        end,
        setColor = function() end,
        draw = function(_, quad, x, y, _, scale_x, scale_y)
            assert(scale_x == scale_y)
            calls.draws[#calls.draws + 1] = { quad = quad, x = x, y = y }
        end,
        rectangle = function(mode, x, y, width, height)
            assert(mode == "fill")
            calls.fills[#calls.fills + 1] = { x = x, y = y, width = width, height = height }
        end,
    }
    local image_api = { newImageData = function(width, height)
        assert(width == 128 and (height == 48 or height == 24))
        return { setPixel = function(_, x, y, red, green, blue, alpha)
            assert(x >= 0 and x < width and y >= 0 and y < height)
            local ramp_colour = false
            for _, color in ipairs(Palette.GB_RAMP) do
                if red == color[1] and green == color[2] and blue == color[3] then ramp_colour = true end
            end
            assert(ramp_colour and (alpha == 0 or alpha == 1),
                "UI pixels resolve to the ramp, colour number 0 left clear")
            calls.pixels = calls.pixels + 1
        end }
    end }
    return calls, { graphics = graphics, image = image_api }
end

-- Every menu's texts stand inside its window, on lines of their own, in letters FFA has.
local function assert_menu_layout()
    local options = {}
    for index = 1, 6 do options[index] = { label = "Longsword Weapon 42   in use", selected = index == 2 } end
    for _, view in ipairs({
        { page = 3, pages = require("love.game.native_menu").PAGES, options = options, message = "Press Z again to save slot 1" },
        { heading = "SHOP", options = { { label = "Bronze     110 GP", icon = "ARMOR", selected = true }, { label = "-" } } },
        { heading = "OPTIONS", options = { { label = "Colours", value = "Full colour", selected = true } }, hint = "ARROWS CHANGE   X BACK" },
        { heading = "SHOP   50 GP", options = {}, message = "Sell (one) of these, which is a sentence longer than a line?" },
    }) do
        local layout, lines = NativeMenu.layout(view), {}
        for _, text in ipairs(layout.texts) do
            assert(Font.layout(text.text), "a menu writes what FFA's letters lack")
            assert(text.x >= 1.5 and text.x + #text.text <= layout.columns - 1 and text.y + 2 <= layout.rows, text.text .. " leaves its window")
            for _, other in ipairs(lines) do
                assert(math.abs(other.y - text.y) >= 1.25 or text.x >= other.x + #other.text + 1, text.text .. " runs into " .. other.text)
            end
            lines[#lines + 1] = text
        end
        for _, drawing in ipairs(layout.icons) do
            assert(Font.layout("[" .. drawing.icon .. "]"), "a menu shows a picture FFA has not")
            for _, text in ipairs(lines) do assert(text.y ~= drawing.y or text.x >= drawing.x + 1.25, text.text .. " covers its picture") end
        end
        assert(#layout.pointers == (view.pages and 2 or #view.options > 0 and 1 or 0), "the pointer stands at the page and the line")
    end
end

-- Yes and No hide nothing of the question, wherever it stands (issue 0243).
local function assert_choice_beside()
    for _, y in ipairs({ 0, 10 }) do
        local dialog = { x = 0, y = y, width_delta = 19, height_delta = 7 }
        local choice = Message.choice_window(dialog)
        assert(choice.y > dialog.y + dialog.height_delta or choice.y + choice.height_delta < dialog.y, "the answer hides the question")
        assert(Window.rows(choice, 0, choice.height_delta + 1), "the answer leaves the screen")
    end
end

function Selftest.run(rom)
    assert_menu_layout()
    assert_choice_beside()
    local assets, err = HudTiles.decode(rom)
    assert(assets, err)
    assert(HudTiles.validate(assets) and #assets.font == 96 and #assets.status == 48)
    assert(assets.font_source.rom_offset == 0x22A00 and assets.status_source.rom_offset == 0x22700)
    assert(assets.top_row_source.rom_offset == HudTiles.TOP_ROW_OFFSET
        and assets.will_row_source.rom_offset == HudTiles.WILL_EMPTY_OFFSET)
    for index = 1, HudTiles.SCREEN_ROW_TILES do
        assert(assets.top_row[index] == rom:byte(HudTiles.TOP_ROW_OFFSET + index))
        assert(assets.will_empty_row[index] == rom:byte(HudTiles.WILL_EMPTY_OFFSET + index))
    end
    assert(assets.top_row[2] == 0x41 and assets.top_row[3] == 0x49
        and assets.top_row[15] == 0x40)
    assert(assets.will_empty_row[2] == 0xF8 and assets.will_empty_row[3] == 0xFA
        and assets.will_empty_row[19] == 0xFE)
    assert(not HudTiles.decode(rom:sub(1, HudTiles.FONT_OFFSET)))
    assert(not HudTiles.decode(nil))
    local invalid = { font = assets.font, status = { { 5 } } }
    assert(not HudTiles.validate(invalid))
    invalid = { font = assets.font, status = assets.status, top_row = assets.top_row }
    assert(not HudTiles.validate(invalid))
    local top = assert(StatusHud.top_row(assets.top_row, 19, 6, 50))
    assert(top[6] == 0x31 and top[7] == 0x39 and top[13] == 0x36
        and top[19] == 0x35 and top[20] == 0x30)
    assert(assets.top_row[7] == 0x7F and assets.top_row[13] == 0x7F,
        "live numbers must not mutate the decoded source row")
    local wide = assert(StatusHud.top_row(assets.top_row, 0xFFFF, 0xFFFF, 0xFFFF))
    assert(wide[3] == 0x36 and wide[7] == 0x35
        and wide[9] == 0x36 and wide[13] == 0x35
        and wide[16] == 0x36 and wide[20] == 0x35,
        "source 16-bit number writer may replace label tiles for five-digit HP/MP")
    assert(not StatusHud.top_row(assets.top_row, -1, 0, 0)
        and not StatusHud.top_row(assets.top_row, 0, 0x10000, 0)
        and not StatusHud.top_row(assets.top_row, 0, 0, 0x10000))
    local empty = assert(WillBar.tiles(assets.will_empty_row, 0))
    assert(empty[3] == 0xFA and empty[18] == 0xFA)
    local partial = assert(WillBar.tiles(assets.will_empty_row, 3))
    assert(partial[3] == 0xFD and partial[4] == 0xFA)
    partial = assert(WillBar.tiles(assets.will_empty_row, 4))
    assert(partial[3] == 0xF9 and partial[4] == 0xFA)
    partial = assert(WillBar.tiles(assets.will_empty_row, 63))
    assert(partial[3] == 0xF9 and partial[17] == 0xF9 and partial[18] == 0xFD)
    local full = assert(WillBar.tiles(assets.will_empty_row, 64))
    assert(full[3] == 0xF9 and full[18] == 0xF9 and full[19] == 0xFE)
    assert(assets.will_empty_row[3] == 0xFA,
        "live Will tiles must not mutate the decoded source row")
    assert(not WillBar.tiles(assets.will_empty_row, -1)
        and not WillBar.tiles(assets.will_empty_row, 65)
        and not WillBar.tiles(assets.will_empty_row, 0 / 0))
    local nonzero, different = 0, false
    for index = 1, 64 do
        if assets.font[0x77 - HudTiles.FONT_TILE_BASE + 1][index] ~= 0 then nonzero = nonzero + 1 end
        if assets.font[1][index] ~= assets.font[96][index] then different = true end
    end
    assert(nonzero > 0 and different, "ROM font atlas must contain distinct source artwork")

    for value = 0xB0, 0xF6 do
        local character = Codes.decode_direct(value)
        assert(character and Codes.encode_direct(character) == value)
    end
    assert(Codes.decode_direct(0xFF) == " " and Codes.encode_direct(" ") == 0xFF)
    assert(not Codes.encode_direct("[") and not Codes.decode_direct(0xA0))
    assert(Codes.icon_tile("SHIELD") == 0x20 and Codes.icon_tile("SPEL") == 0x2F)

    local indices = assert(Npc.decode_chest_script_indices(rom))
    local scripts = ChestScripts.decode(rom, indices.script_indices)
    assert(scripts.ok, scripts.error)
    local message_count, line_count = 0, 0
    for _, program in pairs(scripts.programs) do
        for _, instruction in ipairs(program.instructions) do
            if instruction.op == "message" then
                message_count = message_count + 1
                local decoded = MessageDecoder.decode(instruction.bytes)
                assert(decoded.ok, decoded.error)
                for _, page in ipairs(decoded.page_texts) do
                    for line in (page .. "\n"):gmatch("(.-)\n") do
                        local layout, layout_error = Font.layout(line)
                        assert(layout, layout_error)
                        assert(#layout <= 18, "source death-chest message overflows its 18-glyph dialog interior")
                        line_count = line_count + 1
                    end
                end
            end
        end
    end
    assert(message_count > 0 and line_count >= message_count,
        "source message width check must examine actual chest messages")

    local status_record = { x = 11, y = 1, width_delta = 7, height_delta = 3 }
    local rows = assert(Window.rows(status_record, 0, 4))
    assert(#rows == 4 and #rows[1] == 8 and rows[1][1] == 0x77
        and rows[1][2] == 0x78 and rows[1][8] == 0x79
        and rows[2][1] == 0x7A and rows[2][2] == 0x7F and rows[2][8] == 0x7B
        and rows[4][1] == 0x7C and rows[4][2] == 0x7D and rows[4][8] == 0x7E)
    assert(not Window.rows(status_record, 2, 3)
        and not Window.rows({ x = 19, y = 0, width_delta = 7, height_delta = 3 }, 0, 1))
    local visible = assert(Window.text_lines(3, 8, 2, 4))
    assert(#visible == 2 and visible[1] == 2 and visible[2] == 3)
    assert(not Window.text_lines(5, 8, 0, 8))

    local font = assert(Font.new(assets))
    local glyphs = assert(Font.layout("Hi[SHIELD]"))
    assert(#glyphs == 3 and glyphs[1] == 0x41 and glyphs[3] == 0x20)
    assert(#assert(Font.layout("[SHI", true)) == 0 and not Font.layout("[SHI")
        and not Font.layout("[UNKNOWN]"))
    local calls, fake_love = graphics_probe()
    local original_love = love
    love = fake_love
    Status.draw({ active = true, first_visible_row = 0, visible_rows = 2, label = "Pois" },
        1280, 720, font)
    assert(calls.pixels == 96 * 64 and #calls.draws == 8 * 2 + 4
        and calls.fills[1].x == 690 and calls.fills[1].y == 105,
        "status renderer must draw source frame rows and source glyphs in the letterboxed 160x144 view")
    local before = #calls.draws
    Status.draw({ active = true, first_visible_row = 2, visible_rows = 2, label = "Pois" },
        1280, 720, font)
    assert(#calls.draws == before + 16, "closing status rows must not redraw restored text")
    before = #calls.draws
    Message.draw({ active = true, player_source_y = 0x50, first_visible_row = 0,
        visible_rows = 8, text = "Hi\nBye" }, 1280, 720, font)
    assert(#calls.draws == before + 20 * 8 + 5 and calls.fills[#calls.fills].y == 10,
        "source dialog must relocate above a low player and render text on alternate tile rows")
    before = #calls.draws
    Message.draw({ active = true, player_source_y = 0x40, first_visible_row = 4,
        visible_rows = 4, text = "Hi" }, 1280, 720, font)
    assert(#calls.draws == before + 20 * 4 and calls.fills[#calls.fills].y == 560,
        "closing dialog must restore top rows and leave only the source lower suffix")
    before = #calls.draws
    local source_line = "Found [SHIELD]Aegis!"
    assert(font:draw_text(source_line, 0, 0, 1))
    assert(#calls.draws == before + #assert(Font.layout(source_line)),
        "source item icon text must use one atlas tile, not the diagnostic bracket name")
    assert(not font:draw_tile(0x1F, 0, 0, 1))
    local hud = assert(StatusHud.new(assets, font))
    before = #calls.draws
    assert(hud:draw({ hp = 19, mana = 6, money = 50, will_charge = 3 }, 1280, 720))
    assert(#calls.draws == before + 20 + 18 and calls.pixels == (96 + 48) * 64,
        "live HUD must draw the source top row and Will row through both ROM atlases")
    local fill = calls.fills[#calls.fills]
    assert(fill.x == 220 and fill.y == 0 and fill.width == 840 and fill.height == 95)
    assert(not hud:draw({ hp = -1, mana = 6, money = 50, will_charge = 3 }, 1280, 720))
    hud:release()
    font:release()
    love = original_love
    assert(calls.released == 2)
    return true
end

return Selftest
