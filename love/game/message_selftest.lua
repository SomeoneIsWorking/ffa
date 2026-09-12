local Decoder = require("love.game.message_decoder")
local Controller = require("love.game.message_controller")

local Selftest = {}

function Selftest.run()
    local bytes = string.char(0x10, 0xBA, 0x12, 0x1A, 0x14, 0x11)
    local decoded = assert(Decoder.decode(bytes, "HERO", "HEROINE"))
    assert(decoded.text == "A\nHERO" and decoded.wait_count == 1
        and decoded.opens_dialog and decoded.closes_dialog and decoded.page_texts[1] == "A\nHERO")
    assert(Decoder.decode(string.char(0x80)).text == ", "
        and Decoder.decode(string.char(0x9F)).text == "nt")
    local unsupported = Decoder.decode(string.char(0x13))
    assert(not unsupported.ok)
    local controller = Controller.new()
    assert(controller:begin(bytes, 80, "HERO", "HEROINE").started)
    assert(controller:view().visible_rows == 0)
    assert(controller:tick(0).ok and controller:view().visible_rows == 0)
    for _ = 1, Controller.WINDOW_OUTER_ROWS do controller:tick(0) end
    assert(controller.phase == Controller.PRINTING and controller:view().visible_rows == 8)
    for _ = 1, 5 * #"A\nHERO" do controller:tick(0) end
    assert(controller:tick(0).ok and controller.phase == Controller.WAITING
        and controller:view().text == "A\nHERO")
    local closing = controller:tick(1)
    assert(closing.ok and controller.phase == Controller.CLOSING and controller:view().visible_rows == 8)
    assert(controller:tick(0).ok and controller:view().visible_rows == 7)
    for _ = 1, Controller.WINDOW_OUTER_ROWS - 2 do controller:tick(0) end
    local acknowledged = controller:tick(0)
    assert(acknowledged.acknowledged and not controller:is_active())
    return true
end

return Selftest
