extends SceneTree

const Events = preload("res://godot/game/native_script_events.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const Runner = preload("res://godot/game/native_authored_event_runner.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var inventory_result := Inventory.create({9: {"multi_use": false, "default_amount": 0}}, {1: {}}, {1: {"power": 4}})
	_check(inventory_result.ok, "runner fixture creates the native inventory owner")
	if not inventory_result.ok:
		_finish()
		return
	var progression: RefCounted = Progression.new()
	var effects: RefCounted = Events.new(progression, inventory_result.inventory)
	var runner: RefCounted = Runner.new(effects)
	var idle_runner: RefCounted = Runner.new(effects)
	_check(not idle_runner.completion().ok and idle_runner.completion().state == "idle",
		"completion reports an idle runner as incomplete")
	var steps := [
		{"kind": "effect", "command": {"op": "set_flag", "index": 2}},
		{"kind": "wait", "ticks": 2},
		{"kind": "effect", "command": {"op": "give_xp", "amount": 40}},
		{"kind": "effect", "command": {"op": "if_flags", "conditions": [0x82]}},
	]
	var started: Dictionary = runner.start("opening_cache", steps)
	_check(started.ok and runner.is_running() and started.step_count == 4,
		"runner starts a copied authored event in the running state")
	steps[0]["command"]["index"] = 7
	_check(progression.get_script_flag(2).set == false and progression.experience == 0,
		"start does not execute effects before a native tick")
	var flag_tick: Dictionary = runner.tick()
	_check(flag_tick.ok and flag_tick.state == "running" and progression.get_script_flag(2).set,
		"one tick delegates the first semantic effect to FfaNativeScriptEvents")
	var wait_started: Dictionary = runner.tick()
	_check(wait_started.ok and wait_started.state == "running" and wait_started.wait_remaining == 2,
		"wait begins with its authored bounded duration")
	var wait_one: Dictionary = runner.tick()
	var wait_done: Dictionary = runner.tick()
	_check(wait_one.wait_remaining == 1 and wait_done.wait_remaining == 0 and
		progression.experience == 0,
		"wait consumes exactly its bounded number of subsequent ticks")
	var reward_tick: Dictionary = runner.tick()
	_check(reward_tick.ok and progression.experience == 40,
		"runner resumes after waiting and delegates the reward effect")
	var condition_tick: Dictionary = runner.tick()
	_check(condition_tick.ok and condition_tick.state == "completed" and runner.is_complete() and
		condition_tick.last_effect.matched,
		"runner reports deterministic completion after the final supported effect")
	var repeat_tick: Dictionary = runner.tick()
	_check(repeat_tick.ok and repeat_tick.state == "completed" and progression.experience == 40,
		"completed events do not execute their effects again")

	var active_runner: RefCounted = Runner.new(effects)
	_check(active_runner.start("busy", [{"kind": "wait", "ticks": 1}]).ok,
		"a second fixture can start independently")
	var rejected_start: Dictionary = active_runner.start("replacement", steps)
	_check(not rejected_start.ok and active_runner.is_running() and rejected_start.error != "",
		"starting while active fails without replacing the current event")

	var malformed: RefCounted = Runner.new(effects)
	var malformed_result: Dictionary = malformed.start("bad_wait", [{"kind": "wait", "ticks": 0}])
	_check(not malformed_result.ok and malformed.has_failed() and
		"range" in malformed_result.error,
		"out-of-range waits fail deterministically before execution")
	var unsupported: RefCounted = Runner.new(effects)
	_check(unsupported.start("bad_effect", [{"kind": "effect", "command": {"op": "warp_room"}}]).ok,
		"well-formed semantic steps reach the effect boundary at tick time")
	var unsupported_result: Dictionary = unsupported.tick()
	_check(not unsupported_result.ok and unsupported.has_failed() and
		"not ported" in unsupported_result.error,
		"unsupported effects fail through FfaNativeScriptEvents without a duplicated op list")

	_finish()

func _finish() -> void:
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
