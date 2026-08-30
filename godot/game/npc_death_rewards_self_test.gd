extends SceneTree

const DeathRewards = preload("res://godot/game/npc_death_rewards.gd")
const Progression = preload("res://godot/game/progression_state.gd")

class SequenceRandom extends RefCounted:
	var values: Array[int]
	var calls: int = 0

	func _init(sequence: Array[int]) -> void:
		values = sequence.duplicate()

	func next_byte() -> Dictionary:
		if calls >= values.size():
			return {"ok": false, "error": "sequence exhausted"}
		var value: int = values[calls]
		calls += 1
		return {"ok": true, "value": value}

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	var progression := Progression.new(1, 0, 0)
	var random := SequenceRandom.new([255, 128, 0])
	var rewards := DeathRewards.new(progression, random)
	var result: Dictionary = rewards.apply(_death(0x91, 80, 40))
	_check(result.ok and result.eligible and result.xp_award == 89 and result.gold_award == 42 and
		result.xp_gained == 89 and result.gold_gained == 42 and result.drop_roll_hit and
		progression.experience == 89 and progression.money == 42 and random.calls == 3,
		"reward-class death preserves both bonus formulas and the following chest roll")

	progression = Progression.new(1, 999995, 0xFFFE)
	random = SequenceRandom.new([255, 255, 7])
	rewards = DeathRewards.new(progression, random)
	result = rewards.apply(_death(0x10, 80, 40))
	_check(result.ok and result.xp_award == 89 and result.xp_gained == 4 and
		result.gold_award == 44 and result.gold_gained == 1 and not result.drop_roll_hit and
		progression.experience == Progression.MAX_EXPERIENCE and progression.money == 0xFFFF,
		"death rewards retain computed awards while progression saturates its stored fields")

	progression = Progression.new()
	random = SequenceRandom.new([1, 2, 3])
	rewards = DeathRewards.new(progression, random)
	result = rewards.apply(_death(0x40, 80, 40))
	_check(result.ok and not result.eligible and progression.experience == 0 and
		progression.money == 0 and random.calls == 0,
		"non-reward collision classes destroy without awards or random consumption")
	_check(not rewards.apply({}).ok and random.calls == 0,
		"malformed death input is rejected before progression or RNG mutation")
	progression = Progression.new()
	rewards = DeathRewards.new(progression, SequenceRandom.new([0x100, 0, 0]))
	_check(not rewards.apply(_death(0x91, 1, 2)).ok and progression.experience == 0 and
		progression.money == 0, "non-byte random output is rejected before rewards mutate progression")

	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _death(collision_flags: int, experience: int, gold: int) -> Dictionary:
	return {"object_id": 7, "actor_id": 0x11, "collision_flags": collision_flags,
		"experience": experience, "gold": gold}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
