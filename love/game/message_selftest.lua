local Decoder = require("love.game.message_decoder")
local Controller = require("love.game.message_controller")
local Input = require("love.input")

local Selftest = {}

local function tick_until(controller, phase)
    for _ = 1, 200 do
        if controller.phase == phase then return end
        assert(controller:tick(0).ok)
    end
    error("message never reached phase " .. phase)
end

-- `<13>` (textCtrlCodeYesNo 00:351A): the window stays open after the answer, a following message prints
-- into it without `<10>`, up/down stop at the ends, A answers the cursor and B answers No.
function Selftest.yes_no()
    local question = string.char(0x10, 0xBA, 0x13)
    local steps = assert(Decoder.decode(question)).steps
    assert(#steps == 3 and steps[1].kind == "open" and steps[3].kind == "yes_no")
    local controller = Controller.new()
    assert(controller:begin(question, 80).started)
    tick_until(controller, Controller.CHOOSING)
    assert(controller:view().choice.cursor == 1, "the cursor starts on Yes")
    assert(controller:tick(Input.UP).ok and controller:tick(0).ok and controller:view().choice.cursor == 1)
    assert(controller:tick(Input.DOWN).ok and controller:tick(0).ok and controller:view().choice.cursor == 2)
    assert(controller:tick(Input.DOWN).ok and controller:tick(0).ok and controller:view().choice.cursor == 2)
    local answered = controller:tick(Input.A)
    assert(answered.acknowledged and answered.answer == Controller.NO and not controller:is_active()
        and controller:view().active and controller:view().text == "A", "the window stays open after the answer")
    assert(controller:begin(string.char(0xBA, 0x13), 80).started and controller.phase == Controller.PRINTING,
        "a message without <10> prints into the open window")
    tick_until(controller, Controller.CHOOSING)
    assert(controller:view().text == "AA")
    local declined = controller:tick(Input.B)
    assert(declined.acknowledged and declined.answer == Controller.NO, "B answers No")
    assert(controller:begin(string.char(0x13, 0x11), 80).started)
    local accepted = controller:tick(Input.A)
    assert(not accepted.acknowledged and accepted.answer == Controller.YES and controller.phase == Controller.CLOSING)
    tick_until(controller, Controller.IDLE)
    assert(not controller:view().active)
end

function Selftest.run()
    local bytes = string.char(0x10, 0xBA, 0x12, 0x1A, 0x14, 0x11)
    local decoded = assert(Decoder.decode(bytes, "HERO", "HEROINE"))
    assert(decoded.text == "A\nHERO" and decoded.wait_count == 1
        and decoded.opens_dialog and decoded.closes_dialog and decoded.page_texts[1] == "A\nHERO")
    assert(Decoder.decode(string.char(0x80)).text == ", "
        and Decoder.decode(string.char(0x9F)).text == "nt")
    local controller = Controller.new()
    assert(controller:begin(bytes, 80, "HERO", "HEROINE").started)
    assert(controller:view().visible_rows == 0)
    assert(controller:tick(0).ok and controller:view().visible_rows == 0)
    for _ = 1, Controller.WINDOW_OUTER_ROWS do controller:tick(0) end
    assert(controller.phase == Controller.PRINTING and controller:view().visible_rows == 8)
    -- `<12>` waits where it stands in the message: after "A", before the newline.
    for _ = 1, 5 * #"A" do controller:tick(0) end
    assert(controller.phase == Controller.RELEASING and controller:view().text == "A")
    assert(controller:tick(1).ok and controller.phase == Controller.RELEASING, "a button still held is not the answer")
    assert(controller:tick(0).ok and controller.phase == Controller.WAITING)
    assert(controller:tick(1).ok and controller.phase == Controller.PRINTING)
    for _ = 1, 5 * #"\nHERO" - 1 do controller:tick(0) end
    assert(controller.phase == Controller.PRINTING and controller:view().text == "A\nHER")
    local closing = controller:tick(0)
    assert(closing.ok and controller.phase == Controller.CLOSING and controller:view().visible_rows == 8)
    assert(controller:tick(0).ok and controller:view().visible_rows == 7)
    for _ = 1, Controller.WINDOW_OUTER_ROWS - 2 do controller:tick(0) end
    local acknowledged = controller:tick(0)
    assert(acknowledged.acknowledged and not controller:is_active())
    Selftest.yes_no()
    return true
end

return Selftest
