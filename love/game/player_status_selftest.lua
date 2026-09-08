local PlayerStatus = require("love.game.player_status")
local StatusInfliction = require("love.game.status_infliction")
local Input = require("love.input")

local function run()
    local status = PlayerStatus.new()
    local inflicted_status = status:inflict(PlayerStatus.POISON)
    assert(inflicted_status.ok and status:has(PlayerStatus.POISON))
    local first_status_tick = status:tick(100, 100, 0)
    assert(first_status_tick.ok and first_status_tick.damage == 6
        and first_status_tick.ticked == PlayerStatus.POISON)
    for _ = 1, PlayerStatus.STATUS_TICK_INTERVAL_FRAMES - 1 do
        assert(status:tick(100, 94, 0).damage == 0)
    end
    local second_status_tick = status:tick(100, 94, 0)
    assert(second_status_tick.ok and second_status_tick.damage == 6)
    local status_roll = PlayerStatus.resolve_infliction(PlayerStatus.POISON, 0x11)
    assert(status_roll.ok and status_roll.inflicted == PlayerStatus.POISON)

    local status_window = StatusInfliction.new()
    local started_status_window = status_window:begin(PlayerStatus.MOOGLE + PlayerStatus.POISON, 0)
    assert(started_status_window.ok and started_status_window.started)
    for _ = 1, 5 do
        assert(status_window:tick(0).blocks_gameplay)
    end
    assert(status_window:tick(0).label == "Moog")
    assert(status_window:tick(Input.B).phase == StatusInfliction.SCANNING)
    assert(status_window:tick(0).phase == StatusInfliction.SCANNING)
    assert(status_window:tick(0).phase == StatusInfliction.SCANNING)
    assert(status_window:tick(0).label == "Pois")
    assert(status_window:tick(Input.B).phase == StatusInfliction.SCANNING)
    assert(status_window:tick(0).phase == StatusInfliction.CLOSING)
    assert(status_window:tick(0).phase == StatusInfliction.CLOSING)
    for _ = 1, 3 do
        assert(status_window:tick(0).blocks_gameplay)
    end
    local completed_status_window = status_window:tick(0)
    assert(completed_status_window.completed and completed_status_window.status_mask == 9
        and not status_window:is_active())
end

return { run = run }
