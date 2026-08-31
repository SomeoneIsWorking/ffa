extends SceneTree

const PlayerStatus = preload("res://godot/game/player_status.gd")
const PlayerVitals = preload("res://godot/game/player_vitals.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const StatusRuntime = preload("res://godot/game/player_status_runtime.gd")

var _checks := 0
var _failures := 0
var _refresh_calls := 0

func _init() -> void:
	var ordinary_defense: Dictionary = StatusRuntime.resolve_effective_defense(14, PlayerStatus.DARK)
	var moogle_defense: Dictionary = StatusRuntime.resolve_effective_defense(14, PlayerStatus.MOOGLE)
	_check(ordinary_defense.ok and ordinary_defense.base_defense == 14 and
		ordinary_defense.effective_defense == 14 and not ordinary_defense.moogle_active,
		"non-Moogle status preserves the authoritative player defense")
	_check(moogle_defense.ok and moogle_defense.base_defense == 14 and
		moogle_defense.effective_defense == 0 and moogle_defense.moogle_active,
		"Moogle status exposes zero defense while retaining the derived base value")
	_check(not StatusRuntime.resolve_effective_defense(0x100, 0).ok and
		not StatusRuntime.resolve_effective_defense(0, 0x100).ok,
		"Moogle defense rejects values outside the source byte fields")
	_check(not StatusRuntime.blocks_player_actions(PlayerStatus.DARK) and
		StatusRuntime.blocks_player_actions(PlayerStatus.MOOGLE),
		"only Moogle's projected special flag blocks normal equipped actions")
	var no_refresh: Dictionary = StatusRuntime.refresh_after_clear(
		{"ok": true, "status_cleared": 0}, Callable(self, "_refresh_totals"))
	var refreshed: Dictionary = StatusRuntime.refresh_after_clear(
		{"ok": true, "status_cleared": PlayerStatus.MOOGLE}, Callable(self, "_refresh_totals"))
	_check(no_refresh.ok and not no_refresh.refreshed and refreshed.ok and refreshed.refreshed and
		_refresh_calls == 1, "status cures share one derived-combat refresh condition")

	var table := PackedByteArray()
	table.resize(RandomState.TABLE_SIZE)
	table[0] = 0x09
	table[1] = 0x08
	var random_state: RefCounted = RandomState.new(table, 0, 1)
	var status: RefCounted = PlayerStatus.new()
	var deferred_random: RefCounted = RandomState.new(table, 0, 1)
	var rolled: Dictionary = StatusRuntime.roll_after_hit(
		deferred_random, PlayerStatus.POISON, 1)
	_check(rolled.ok and rolled.inflicted == PlayerStatus.POISON and
			not status.has(PlayerStatus.POISON),
		"status runtime can consume the production RNG roll without applying before the window")
	var hit: Dictionary = StatusRuntime.resolve_after_hit(
		status, random_state, PlayerStatus.POISON, 1)
	_check(hit.ok and hit.inflicted == PlayerStatus.POISON and status.has(PlayerStatus.POISON),
		"status runtime advances production RNG and applies the resolved infliction")
	var vitals: RefCounted = PlayerVitals.new(20, 20)
	var status_tick: Dictionary = StatusRuntime.tick(status, vitals)
	_check(status_tick.ok and status_tick.damage == 2 and status_tick.remaining_hp == 18 and
		not status_tick.defeated,
		"status runtime applies periodic damage through the authoritative vitals owner")
	_check(not StatusRuntime.resolve_after_hit(null, random_state, PlayerStatus.POISON, 1).ok and
		not StatusRuntime.tick(status, null).ok,
		"status runtime refuses missing composition owners")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _refresh_totals() -> Dictionary:
	_refresh_calls += 1
	return {"ok": true}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
