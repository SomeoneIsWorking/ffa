extends SceneTree

const StatBuff = preload("res://godot/game/player_stat_buff.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var stats := {"stamina": 90, "power": 2, "wisdom": 3, "will": 4}
	var buff: RefCounted = StatBuff.new()
	var applied: Dictionary = buff.apply(stats, 0xF0, 0x00, 0x40)
	_check(applied.ok and applied.applied and stats ==
		{"stamina": 99, "power": 2, "wisdom": 3, "will": 4} and
		buff.remaining_ticks == 0x4D8,
		"Stamina decodes the high offset-$b nibble, caps at $63, and adds 10 ticks per Will charge")
	var refused: Dictionary = buff.apply(stats, 0x00, 0xF0, 0)
	_check(refused.ok and not refused.applied and stats.wisdom == 3 and
		buff.remaining_ticks == 0x4D8,
		"one active buff preserves its first backup and timer")
	var save_projection: Dictionary = buff.stats_for_save(stats)
	_check(save_projection.ok and save_projection.stats ==
		{"stamina": 90, "power": 2, "wisdom": 3, "will": 4} and stats.stamina == 99 and
		buff.active and buff.remaining_ticks == 0x4D8,
		"save projection exposes base stats without disturbing the live buff")
	for _tick in 0x4D7:
		var ticking: Dictionary = buff.advance()
		if not ticking.ok or ticking.expired_pending:
			_failures += 1
			break
	var pending: Dictionary = buff.advance()
	_check(pending.ok and pending.expired_pending and buff.active and stats.stamina == 99,
		"global timer expiry remains pending until normal player housekeeping")
	_check(buff.advance().expired_pending and stats.stamina == 99,
		"blocked-state timer advances preserve one pending expiry without restoring stats")
	var expired: Dictionary = buff.expire(stats)
	_check(expired.ok and expired.expired and not buff.active and stats ==
		{"stamina": 90, "power": 2, "wisdom": 3, "will": 4},
		"normal housekeeping restores all four backed-up stats after the exact final tick")
	_check(buff.stats_for_save(stats).stats == stats,
		"inactive save projection preserves the current durable stats")
	_check(buff.apply(stats, 0x0F, 0x00, 0).applied and stats.power == 17,
		"Nectar decodes the low offset-$b nibble as Power")
	var cleared: Dictionary = buff.clear(stats)
	_check(cleared.ok and cleared.cleared and stats.power == 2,
		"level-up-style clearing restores the backup before timer expiry")
	_check(buff.apply(stats, 0x00, 0xF0, 0).applied and stats.wisdom == 18,
		"Wisdom decodes the high offset-$c nibble")
	buff.reset()
	_check(not buff.active and buff.remaining_ticks == 0 and stats.wisdom == 18,
		"transient load reset leaves the loaded stat values untouched")
	_check(not buff.apply({"stamina": 1}, 0, 0, 0).ok and
		not buff.apply(stats, 0, 0, 0x41).ok,
		"malformed stats and out-of-range Will charge are rejected")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
