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
const MagicDamageResolver = preload("res://godot/game/magic_damage_resolver.gd")
const WillCharge = preload("res://godot/game/will_charge.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const FlyingSword = preload("res://godot/game/flying_sword_special.gd")
const StandingSword = preload("res://godot/game/standing_sword_special.gd")

var active_attack: RefCounted
var attack_objects: RefCounted = PlayerAttackObjects.new()
var flying_sword: RefCounted
var standing_sword: RefCounted
var last_hit_target := -1
var last_hit_damage := -1
var last_random_byte := -1
var last_attack_charge := 0
var last_attack_was_special := false
var last_error := ""
var _source_position_projector: Callable
var _tile_collision_preflight: Callable
var _fire_homing_patterns: Dictionary = {}
var _fire_homing_targets: Callable
var _attack_frames: Dictionary = {}
var _spell_attack: Dictionary = {}
var _last_player_source_position := Vector3.ZERO

## Offensive spells/items can begin before a sword attack has initialized these shared seams.
## The session configures them once after it owns the authored-world and live-NPC boundaries.
func configure_attack_object_seams(source_position_projector: Callable, tile_collision_preflight: Callable,
		fire_homing_patterns: Dictionary, fire_homing_targets: Callable) -> void:
	_source_position_projector = source_position_projector
	_tile_collision_preflight = tile_collision_preflight
	_fire_homing_patterns = fire_homing_patterns
	_fire_homing_targets = fire_homing_targets

func start(sword_frame: Dictionary, sword_programs: Array, attack_frames: Dictionary, player: RefCounted,
		will_charge: RefCounted, source_position_projector: Callable, tile_collision_preflight: Callable,
		fire_homing_patterns: Dictionary = {}, fire_homing_targets: Callable = Callable()) -> Dictionary:
	last_error = ""
	_source_position_projector = source_position_projector
	_tile_collision_preflight = tile_collision_preflight
	_fire_homing_patterns = fire_homing_patterns
	_fire_homing_targets = fire_homing_targets
	_attack_frames = attack_frames
	_spell_attack = {}
	_last_player_source_position = player.position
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
	flying_sword = null
	standing_sword = null
	if last_attack_was_special:
		var records: Array = sword_programs[stream_index].records
		if records.is_empty():
			return _failure("special sword program has no entry record")
		match int(records[0].control) & PlayerAttackObjects.CONTROL_FUNCTION_MASK:
			1:
				standing_sword = StandingSword.new()
				standing_sword.begin()
			5:
				flying_sword = FlyingSword.new()
				if not flying_sword.begin(player.position, player_direction):
					return _failure("flying sword setup failed: %s" % flying_sword.last_error)
			_:
				return _failure("special sword entry does not select a supported source lifecycle")
	if not attack_objects.begin(1, attack_frames, stream_index, player.position, player_direction,
			source_position_projector, 0x80, tile_collision_preflight, _fire_homing_patterns, _fire_homing_targets):
		return _failure("native sword attack could not start: %s" % attack_objects.last_error)
	return {"ok": true, "probes": attack_objects.attack_probes(),
		"collision_probes": attack_objects.collision_probes(), "completed": not is_active(),
		"clear_player_damage": standing_sword != null}

func start_spell(spell_id: int, frame_type: int, attack_frames: Dictionary, player: RefCounted,
		spell_cast: Dictionary = {}) -> Dictionary:
	last_error = ""
	if spell_id < 1 or spell_id > 0x41:
		return _failure("offensive selection ID %d is outside the unified range" % spell_id)
	if not attack_frames.has(frame_type):
		return _failure("offensive attack frame is not retained in the asset bundle")
	var cast_error := _validate_spell_attack(spell_cast)
	if not cast_error.is_empty():
		return _failure(cast_error)
	if not _source_position_projector.is_valid() or not _tile_collision_preflight.is_valid():
		return _failure("offensive attack-object seams are not configured")
	if spell_id == 5 and not _fire_homing_targets.is_valid():
		return _failure("Fire attack-object target seam is not configured")
	var holding_direction: bool = player.last_input.direction_by_priority() != InputFrame.Direction.NONE
	var stream_index := ActiveAttack.normal_stream_index(player.facing, holding_direction)
	var player_direction: int = ActiveAttack.FACING_DIRECTION_MASKS[player.facing]
	_attack_frames = attack_frames
	_spell_attack = spell_cast.duplicate(true)
	_spell_attack["spell_id"] = spell_id
	_last_player_source_position = player.position
	last_hit_target = -1
	last_hit_damage = -1
	last_random_byte = -1
	last_attack_charge = int(_spell_attack.will_used)
	last_attack_was_special = false
	if not attack_objects.begin(frame_type, attack_frames, stream_index, player.position, player_direction,
			_source_position_projector, 0x80, _tile_collision_preflight, _fire_homing_patterns, _fire_homing_targets):
		return _failure("native offensive attack could not start: %s" % attack_objects.last_error)
	return {"ok": true, "probes": attack_objects.attack_probes(),
		"collision_probes": attack_objects.collision_probes()}

func tick(attack_frames: Dictionary, player: RefCounted, floor_query: Callable) -> Dictionary:
	last_error = ""
	_attack_frames = attack_frames
	_last_player_source_position = player.position
	if standing_sword != null and standing_sword.active:
		return _tick_standing_sword(attack_frames, player)
	if flying_sword != null and flying_sword.phase != FlyingSword.Phase.COMPLETE:
		return _tick_flying_sword(attack_frames, player, floor_query)
	if active_attack != null and active_attack.active:
		active_attack.tick()
		return {"ok": true, "probes": [active_attack.attack_probe()] if active_attack.active else [],
			"collision_probes": [active_attack.attack_probe()] if active_attack.active else [],
			"completed": not active_attack.active}
	if attack_objects == null or attack_objects.active_slots().is_empty():
		return {"ok": true, "probes": [], "collision_probes": [], "completed": true}
	if not attack_objects.tick(attack_frames, player.position, ActiveAttack.FACING_DIRECTION_MASKS[player.facing],
			player.last_input.held_buttons & 0x0f):
		return _failure("native attack object update failed: %s" % attack_objects.last_error)
	return {"ok": true, "probes": attack_objects.attack_probes(),
		"collision_probes": attack_objects.collision_probes(),
		"completed": attack_objects.active_slots().is_empty()}

func _tick_standing_sword(attack_frames: Dictionary, player: RefCounted) -> Dictionary:
	var lifetime: Dictionary = standing_sword.tick(player.last_input.held_buttons)
	if not lifetime.ok:
		return _failure(String(lifetime.error))
	if lifetime.completed:
		attack_objects = PlayerAttackObjects.new()
		lifetime["probes"] = []
		lifetime["collision_probes"] = []
		return lifetime
	if not attack_objects.tick(attack_frames, player.position, ActiveAttack.FACING_DIRECTION_MASKS[player.facing]):
		return _failure("standing sword object update failed: %s" % attack_objects.last_error)
	return {"ok": true, "probes": attack_objects.attack_probes(),
		"collision_probes": attack_objects.collision_probes(), "completed": false}

func _tick_flying_sword(attack_frames: Dictionary, player: RefCounted, floor_query: Callable) -> Dictionary:
	if not attack_objects.tick(attack_frames, player.position, ActiveAttack.FACING_DIRECTION_MASKS[player.facing]):
		return _failure("flying sword object update failed: %s" % attack_objects.last_error)
	if flying_sword.phase == FlyingSword.Phase.OUTBOUND and attack_objects.active_slots().is_empty():
		var returning: Dictionary = flying_sword.begin_return()
		if not returning.ok:
			return _failure(String(returning.error))
		var return_direction: int = int(returning.direction)
		var return_facing := ActiveAttack.FACING_DIRECTION_MASKS.find(return_direction)
		if return_facing < 0 or not player.set_facing(return_facing):
			return _failure("flying sword return has an invalid source direction")
		var stream_index := ActiveAttack.special_stream_index(return_facing, true)
		if not attack_objects.begin(1, attack_frames, stream_index, player.position, return_direction,
				_source_position_projector, 0x80, _tile_collision_preflight, _fire_homing_patterns, _fire_homing_targets):
			return _failure("flying sword return attack could not start: %s" % attack_objects.last_error)
		return {"ok": true, "probes": attack_objects.attack_probes(),
			"collision_probes": attack_objects.collision_probes(), "completed": false}
	if flying_sword.phase == FlyingSword.Phase.OUTBOUND:
		return {"ok": true, "probes": attack_objects.attack_probes(),
			"collision_probes": attack_objects.collision_probes(), "completed": false}
	if flying_sword.phase == FlyingSword.Phase.RETURNING and not attack_objects.active_slots().is_empty():
		var follow: Dictionary = flying_sword.follow_target(attack_objects.attack_probes()[0])
		if not follow.ok or not player.apply_gridless_position(follow.position, int(follow.direction), floor_query):
			return _failure("flying sword follow could not move the player")
		return {"ok": true, "probes": attack_objects.attack_probes(),
			"collision_probes": attack_objects.collision_probes(), "completed": false}
	if flying_sword.phase == FlyingSword.Phase.RETURNING:
		var finish: Dictionary = flying_sword.finish_return()
		if not finish.ok:
			return _failure(String(finish.error))
		player.apply_gridless_position(finish.position, flying_sword.return_direction, floor_query)
		return {"ok": true, "probes": [], "collision_probes": [], "completed": true}
	return _failure("flying sword reached an invalid phase")

func is_active() -> bool:
	return (standing_sword != null and standing_sword.active) or \
		(flying_sword != null and flying_sword.phase != FlyingSword.Phase.COMPLETE) or \
		(active_attack != null and active_attack.active) or \
		(attack_objects != null and not attack_objects.active_slots().is_empty())

func display_step() -> int:
	if active_attack != null and active_attack.active:
		return active_attack.current_step
	if attack_objects != null and not attack_objects.active_slots().is_empty():
		return int(attack_objects.active_slots()[0].step)
	return -1

func resolve_hit(attack_probe: Dictionary, targets: Array[Dictionary], npc_roster: RefCounted,
		weapon_inputs: Dictionary, random_state: RefCounted, main_game_state: int = 0) -> Dictionary:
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
	var result: Dictionary
	if not _spell_attack.is_empty():
		result = _resolve_magic_hit(probe, hit, target, target_state, weapon_inputs, random_state,
				int(weapon_inputs.get("main_game_state", main_game_state)))
	else:
		result = _resolve_weapon_hit(hit, target, target_state, weapon_inputs, random_state)
	if not result.ok or not result.get("damage_reaction", false):
		return result
	var actor: RefCounted = npc_roster.records[target_index].actor
	var source: Variant = _source_position_projector.call(actor.position)
	if not source is Vector2i:
		return _failure("native hit target has no source-pixel position")
	var reaction: Dictionary = actor.begin_attack_damage_reaction(probe.position, source)
	if not reaction.ok:
		return _failure("native hit reaction failed: %s" % reaction.error)
	target["position"] = actor.position
	target["direction"] = actor.direction
	target["collision_flags"] = actor.runtime_collision_flags
	result["sfx_request"] = int(reaction.play_sfx)
	return result

func _resolve_weapon_hit(hit: Dictionary, target: Dictionary, target_state: RefCounted,
		weapon_inputs: Dictionary, random_state: RefCounted) -> Dictionary:
	if bool(hit.shielded):
		return _clear_target_damage(target, target_state)
	var common := {
		"attack_power": int(weapon_inputs.attack_power),
		"physical_defense": int(target.physical_defense),
		"attack_elements": int(weapon_inputs.attack_elements),
		"weapon_bonus_elements": int(weapon_inputs.weapon_bonus_elements),
		"weakness_mask": int(target.weakness_mask),
		"immunity_mask": int(target.immunity_mask),
		"charge": last_attack_charge,
		"random_byte": 0,
	}
	var damage := DamageResolver.resolve(common)
	if not damage.ok:
		return _failure("native damage resolution failed: %s" % damage.error)
	if bool(damage.elementally_immune) or int(damage.base_damage) == 0:
		return _clear_target_damage(target, target_state)
	var random_result: Dictionary = random_state.next_byte()
	if not random_result.ok:
		return _failure("native random state failed: %s" % random_result.error)
	last_random_byte = int(random_result.value)
	common.random_byte = last_random_byte
	damage = DamageResolver.resolve(common)
	if not damage.ok:
		return _failure("native damage resolution failed: %s" % damage.error)
	last_hit_damage = int(damage.queued_damage)
	if not target_state.queue_damage(last_hit_damage):
		return _failure("native target pending-damage update failed: %s" % target_state.validation_error)
	target["pending_damage"] = target_state.pending_damage
	return {"ok": true, "hit": true, "damage_reaction": true}

func _resolve_magic_hit(probe: Dictionary, hit: Dictionary, target: Dictionary, target_state: RefCounted,
		weapon_inputs: Dictionary, random_state: RefCounted, main_game_state: int) -> Dictionary:
	var is_fire := int(_spell_attack.get("spell_id", -1)) == 5
	if is_fire and not _begin_fire_terminal(probe, target):
		return _failure("Fire hit could not start state 7: %s" % attack_objects.last_error)
	if bool(hit.shielded):
		return _clear_magic_target_damage(target, target_state, is_fire)
	var common := {
		"attack_power": int(_spell_attack.magic_power),
		"magic_defense": int(target_state.magical_defense),
		"attack_elements": int(_spell_attack.attack_elements),
		"weapon_bonus_elements": int(weapon_inputs.weapon_bonus_elements),
		"weakness_mask": int(target_state.weakness_mask),
		"immunity_mask": int(target_state.immunity_mask),
		"charge": int(_spell_attack.will_used),
		"random_byte": 0,
		"main_game_state": main_game_state,
	}
	var without_random := MagicDamageResolver.resolve(common)
	if not without_random.ok:
		return _failure("native offensive damage setup failed: %s" % without_random.error)
	if bool(without_random.elementally_immune) or int(without_random.base_damage) == 0:
		return _clear_magic_target_damage(target, target_state, is_fire)
	var random_result: Dictionary = random_state.next_byte()
	if not random_result.ok:
		return _failure("native offensive random state failed: %s" % random_result.error)
	last_random_byte = int(random_result.value)
	common["random_byte"] = last_random_byte
	var damage := MagicDamageResolver.resolve(common)
	if not damage.ok:
		return _failure("native offensive damage resolution failed: %s" % damage.error)
	last_hit_damage = int(damage.queued_damage)
	if not target_state.queue_damage(last_hit_damage):
		return _failure("native offensive pending-damage update failed: %s" % target_state.validation_error)
	target["pending_damage"] = target_state.pending_damage
	var result := {"ok": true, "hit": true, "damage_reaction": true,
		"spell_id": int(_spell_attack.get("spell_id", -1))}
	if is_fire:
		result["fire"] = true
	return result

func _begin_fire_terminal(probe: Dictionary, target: Dictionary) -> bool:
	var slot_id := int(probe.get("object_id", -1))
	return attack_objects.begin_fire_hit(slot_id, target, _attack_frames, _last_player_source_position)

func _clear_magic_target_damage(target: Dictionary, target_state: RefCounted, is_fire: bool) -> Dictionary:
	var result := _clear_target_damage(target, target_state)
	if not result.ok:
		return result
	result["spell_id"] = int(_spell_attack.get("spell_id", -1))
	if is_fire:
		result["fire"] = true
	return result

func _clear_target_damage(target: Dictionary, target_state: RefCounted) -> Dictionary:
	last_hit_damage = 0
	last_random_byte = -1
	if not target_state.set_pending_damage(0):
		return _failure("native offensive damage clear failed: %s" % target_state.validation_error)
	target["pending_damage"] = 0
	return {"ok": true, "hit": true, "sfx_request": 0x15}

func reset() -> void:
	active_attack = null
	attack_objects = PlayerAttackObjects.new()
	flying_sword = null
	standing_sword = null
	last_hit_target = -1
	last_hit_damage = -1
	last_random_byte = -1
	last_attack_charge = 0
	last_attack_was_special = false
	last_error = ""
	_source_position_projector = Callable()
	_fire_homing_patterns = {}
	_fire_homing_targets = Callable()
	_attack_frames = {}
	_spell_attack = {}
	_last_player_source_position = Vector3.ZERO

func _validate_spell_attack(spell_cast: Dictionary) -> String:
	for key in ["will_used", "attack_elements", "magic_power"]:
		if not spell_cast.has(key) or typeof(spell_cast[key]) != TYPE_INT:
			return "offensive spell cast is missing integer %s" % key
	if int(spell_cast.will_used) < 0 or int(spell_cast.will_used) > WillCharge.MAX_CHARGE:
		return "offensive spell Will charge is outside 0..$40"
	for key in ["attack_elements", "magic_power"]:
		if int(spell_cast[key]) < 0 or int(spell_cast[key]) > 0xff:
			return "offensive spell %s is not an unsigned byte" % key
	return ""

func _failure(message: String) -> Dictionary:
	last_error = message
	return {"ok": false, "error": message}
