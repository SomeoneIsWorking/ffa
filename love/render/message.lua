local Window = require("love.render.ffa_window")

local MessageRender = {}
local DIALOG_WINDOW = { x = 0, y = 10, width_delta = 19, height_delta = 7 }
-- The yes/no window of textCtrlCodeYesNo 00:351A (wDialogType 7). FFA has it in the screen's top left corner, over the question
-- itself when that stands at the top; here it stands beside the dialog, on the side of the picture.
local CHOICE_WIDTH, CHOICE_HEIGHT = 5, 5

function MessageRender.choice_window(dialog)
    return { x = dialog.x + dialog.width_delta - CHOICE_WIDTH, width_delta = CHOICE_WIDTH, height_delta = CHOICE_HEIGHT,
        y = dialog.y == 0 and dialog.height_delta + 1 or dialog.y - CHOICE_HEIGHT - 1 }
end

local function draw_choice(choice, dialog, metrics, font)
    local record = MessageRender.choice_window(dialog)
    local drawn, err = Window.draw(font, record, 0, record.height_delta + 1, metrics)
    assert(drawn, err)
    for index, label in ipairs(choice.labels) do
        local x, y = Window.position(record, metrics, 2, 1 + (index - 1) * 2)
        local text_drawn, text_error = font:draw_text(label, x, y, metrics.scale, false)
        assert(text_drawn, text_error)
    end
    local cursor_x, cursor_y = Window.position(record, metrics, 1, 1 + (choice.cursor - 1) * 2)
    Window.pointer(font, cursor_x, cursor_y, metrics.scale)
end

-- FFA's still screen has the window at the top for a player in the lower half. Our camera goes with the hero, so what counts is
-- `hero_height`, how far down the picture their feet are (0 to 1, nil where none is shown). A window stays where it opened.
local HERO_FREE = 0.57
local on_top
local function stands_on_top(view, hero_height)
    if not hero_height then return math.floor(view.player_source_y / 8) >= DIALOG_WINDOW.y end
    if on_top == nil then on_top = hero_height > HERO_FREE end
    return on_top
end

function MessageRender.draw(view, width, height, font, hero_height)
    if not view or not view.active or view.visible_rows == 0 then
        on_top = nil
        return
    end
    assert(font, "source dialog window requires decoded FFA font tiles")
    local record = DIALOG_WINDOW
    if stands_on_top(view, hero_height) then
        record = { x = DIALOG_WINDOW.x, y = 0,
            width_delta = DIALOG_WINDOW.width_delta, height_delta = DIALOG_WINDOW.height_delta }
    end
    local metrics = Window.metrics(width, height)
    local drawn, err = Window.draw(font, record, view.first_visible_row, view.visible_rows, metrics)
    assert(drawn, err)
    local lines = {}
    for line in ((view.text or "") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    local visible, line_error = Window.text_lines(#lines, record.height_delta + 1,
        view.first_visible_row, view.visible_rows)
    assert(visible, line_error)
    for _, index in ipairs(visible) do
        local x, y = Window.position(record, metrics, 1, 1 + (index - 1) * 2)
        local text_drawn, text_error = font:draw_text(lines[index], x, y, metrics.scale, true)
        assert(text_drawn, text_error)
    end
    if view.choice then draw_choice(view.choice, record, metrics, font) end
end

return MessageRender
