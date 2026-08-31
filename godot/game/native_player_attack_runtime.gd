class_name FfaNativePlayerAttackRuntime
extends RefCounted

## Owns the source-derived player attack dispatch and its bounded object lifetime.
##
## The session supplies current player/world/NPC state at its narrow boundaries. This runtime owns
## only the attack state machine, object executor, and first-hit mutation ordering.

const ActiveAttack = preload("res://godot/game/active_attack.gd")
const PlayerAttackObjects = preload("res://godot/game/player_attack_objects.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
const DamageResolver = preload("res://godot/game/weapon_damage_resolver.gd")
const WillCharge = preload("res://godot/game/will_charge.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")

var active_attack: RefCounted
var attack_objects: RefCounted = PlayerAttackObjects.new()
var last_hit_target := -1
var last_hit_damage := -1
var last_random_byte := -1
var last_attack_charge := 0
var last_attack_was_special := false
var last_error := ""

func start(sword_frame: Dictionary, sword_programs: Array, attack_frames: Dictionary, player: RefCounted,
		will_charge: RefCounted, source_position_projector: Callable) -> Dictionary:
	last_error = ""
	last_hit_target = -1
	last_hit_damage = -1
	last_random_byte = -1
	last_attack_was_special = will_charge.charge == WillCharge.MAX_CHARGE
	last_attack_charge = will_charge.consume()
	var holding_direction: bool = player.last_input.direction_by_priority() != InputFrame.Direction.NONE
	var stream_index: int = ActiveAttack.stream_index(player.facing, holding_direction, last_attack_was_special)
	if stream_index < 0 or stream_index >= sword_programs.size():
		return _failure("sword attack program index %d is not initialized" % stream_index)
	var player_direction: int = ActiveAttack.FACING_DIRECTION_MASKS[player.facing]
	if not last_attack_was_special:
		if not attack_objects.begin(1, attack_frames, stream_index, player.position, player_direction,
				source_position_projector):
			return _failure("native normal sword attack could not start: %s" % attack_objects.last_error)
		return {"ok": true, "probes": attack_objects.attack_probes()}
	var attack := ActiveAttack.new()
	if not attack.begin(sword_frame, sword_programs[stream_index], player.facing, player.position):
		return _failure("sword attack timeline could not start")
	active_attack = attack
	return {"ok": true, "probes": [active_attack.attack_probe()]}

func tick(attack_frames: Dictionary, player: RefCounted) -> Dictionary:
	last_error = ""
	if active_attack != null and active_attack.active:
		active_attack.tick()
		return {"ok": true, "probes": [active_attack.attack_probe()] if active_attack.active else [],
			"completed": not active_attack.active}
	if attack_objects == null or attack_objects.active_slots().is_empty():
		return {"ok": true, "probes": [], "completed": false}
	if not attack_objects.tick(attack_frames, player.position, ActiveAttack.FACING_DIRECTION_MASKS[player.facing]):
		return _failure("native attack object update failed: %s" % attack_objects.last_error)
	return {"ok": true, "probes": attack_objects.attack_probes(),
		"completed": attack_objects.active_slots().is_empty()}

func is_active() -> bool:
	return (active_attack != null and active_attack.active) or \
		(attack_objects != null and not attack_objects.active_slots().is_empty())

func display_step() -> int:
	if active_attack != null and active_attack.active:
		return active_attack.current_step
	if attack_objects != null and not attack_objects.active_slots().is_empty():
		return int(attack_objects.active_slots()[0].step)
	return -1

func resolve_hit(attack_probe: Dictionary, targets: Array[Dictionary], npc_roster: RefCounted,
		weapon_inputs: Dictionary, random_state: RefCounted) -> Dictionary:
	if last_hit_target >= 0:
		return {"ok": true, "hit": false}
	var probe := attack_probe
	if probe.is_empty():
		if active_attack == null or not active_attack.active:
			return {"ok": true, "hit": false}
		probe = active_attack.attack_probe()
	var hit := CombatResolver.first_player_attack_hit(probe, targets)
	if not hit.hit:
		return {"ok": true, "hit": false}
	last_hit_target = int(hit.target_id)
	var target_index: int = npc_roster.target_index(last_hit_target)
	if target_index < 0:
		return _failure("native attack resolved an unknown NPC object")
	var target: Dictionary = targets[target_index]
	var target_state: RefCounted = npc_roster.records[target_index].target
	if bool(hit.shielded):
		last_hit_damage = 0
		if not target_state.set_pending_damage(0):
			return _failure("native shielded-hit clear failed: %s" % target_state.validation_error)
		target["pending_damage"] = 0
		return {"ok": true, "hit": true}
	var random_result: Dictionary = random_state.next_byte()
	if not random_result.ok:
		return _failure("native random state failed: %s" % random_result.error)
	last_random_byte = int(random_result.value)
	var damage := DamageResolver.resolve({
		"attack_power": int(weapon_inputs.attack_power),
		"physical_defense": int(target.physical_defense),
		"attack_elements": int(weapon_inputs.attack_elements),
		"weapon_bonus_elements": int(weapon_inputs.weapon_bonus_elements),
		"weakness_mask": int(target.weakness_mask),
		"immunity_mask": int(target.immunity_mask),
		"charge": last_attack_charge,
		"random_byte": last_random_byte,
	})
	if not damage.ok:
		return _failure("native damage resolution failed: %s" % damage.error)
	last_hit_damage = int(damage.queued_damage)
	if not target_state.queue_damage(last_hit_damage):
		return _failure("native target pending-damage update failed: %s" % target_state.validation_error)
	target["pending_damage"] = target_state.pending_damage
	return {"ok": true, "hit": true}

func reset() -> void:
	active_attack = null
	attack_objects = PlayerAttackObjects.new()
	last_hit_target = -1
	last_hit_damage = -1
	last_random_byte = -1
	last_attack_charge = 0
	last_attack_was_special = false
	last_error = ""

func _failure(message: String) -> Dictionary:
	last_error = message
	return {"ok": false, "error": message}
