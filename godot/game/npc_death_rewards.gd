class_name FfaNpcDeathRewards
extends RefCounted

## Applies the reward prefix of FFA's processNpcDeath at bank03:$480a.
##
## Reward-class NPCs add independent 0..12.5% random bonuses to their stat-row XP and gold,
## then consume the 1-in-8 chest roll. Converting a successful roll into a chest remains with the
## room spawn/script owner; this boundary reports the roll without inventing that missing state.

var _progression: RefCounted
var _random: RefCounted

func _init(progression: RefCounted, random: RefCounted) -> void:
	_progression = progression
	_random = random

func apply(death: Dictionary) -> Dictionary:
	if _progression == null or not _progression.has_method("add_experience") or \
			not _progression.has_method("add_money"):
		return _failure("NPC death rewards require the native progression owner")
	if _random == null or not _random.has_method("next_byte"):
		return _failure("NPC death rewards require the native FFA random owner")
	if not death.has_all(["object_id", "actor_id", "collision_flags", "experience", "gold"]):
		return _failure("NPC death reward input is missing a required field")
	for key in ["object_id", "actor_id", "collision_flags", "experience", "gold"]:
		if not _is_u8(int(death[key])):
			return _failure("NPC death reward fields must be unsigned bytes")
	var collision_class := int(death.collision_flags) & 0xF0
	if collision_class != 0x10 and collision_class != 0x90:
		return {"ok": true, "eligible": false, "object_id": int(death.object_id),
			"actor_id": int(death.actor_id), "xp_gained": 0, "gold_gained": 0}

	var xp_random: Dictionary = _random.next_byte()
	var gold_random: Dictionary = _random.next_byte()
	var drop_random: Dictionary = _random.next_byte()
	if not xp_random.ok or not gold_random.ok or not drop_random.ok:
		return _failure("NPC death reward random sequence failed")
	for random_result in [xp_random, gold_random, drop_random]:
		if not random_result.has("value") or not _is_u8(int(random_result.value)):
			return _failure("NPC death reward random sequence produced a non-byte value")
	var xp_award := _with_random_bonus(int(death.experience), int(xp_random.value))
	var gold_award := _with_random_bonus(int(death.gold), int(gold_random.value))
	var xp_result: Dictionary = _progression.add_experience(xp_award)
	if not xp_result.ok:
		return xp_result
	var gold_result: Dictionary = _progression.add_money(gold_award)
	if not gold_result.ok:
		return gold_result
	return {
		"ok": true,
		"eligible": true,
		"object_id": int(death.object_id),
		"actor_id": int(death.actor_id),
		"base_xp": int(death.experience),
		"base_gold": int(death.gold),
		"xp_random": int(xp_random.value),
		"gold_random": int(gold_random.value),
		"drop_random": int(drop_random.value),
		"xp_award": xp_award,
		"gold_award": gold_award,
		"xp_gained": int(xp_result.gained),
		"gold_gained": int(gold_result.gained),
		"drop_roll_hit": (int(drop_random.value) & 0x07) == 0,
	}

static func _with_random_bonus(base: int, random_byte: int) -> int:
	return base + ((base * random_byte) >> 11)

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
