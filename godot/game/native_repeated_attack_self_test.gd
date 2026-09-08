extends SceneTree

const Actor = preload("res://godot/game/native_npc_actor.gd")
const AttackStep = preload("res://godot/app/native_attack_step.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const Player = preload("res://godot/game/player_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const Runtime = preload("res://godot/game/native_player_attack_runtime.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const Will = preload("res://godot/game/will_charge.gd")

const ATTACK_POSITION := Vector3(2.0, 0.0, 1.0)
const ATTACK_PROBE := {
	"object_id": 5,
	"collision_flags": 0x50,
	"range_pixels": 10,
	"direction": 0x01,
	"position": ATTACK_POSITION,
}
const SOURCE_CLASS := 0x90
const RECOVERY_CLASS := 0x10

class AudioProbe extends Node:
	var requests: Array[int] = []

	func request_sfx(request: int) -> Dictionary:
		requests.append(request)
		return {"ok": true, "request": request}

class RosterProbe extends RefCounted:
	var records: Array[Dictionary] = []

	func target_index(object_id: int) -> int:
		for index in records.size():
			if int(records[index].target.object_id) == object_id:
				return index
		return -1

class ScanHarness extends RefCounted:
	var runtime: RefCounted
	var targets: Array[Dictionary]
	var roster: RefCounted
	var random: RefCounted
	var audio: Node

	func resolve(probe: Dictionary) -> Dictionary:
		return AttackStep.resolve_hit(runtime, probe, targets, roster,
			{"attack_power": 20, "attack_elements": 1, "weapon_bonus_elements": 0}, random, audio)

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_two_targets_share_scan()
	_test_shield_and_element_immunity_consume_scan()
	_test_flying_sword_outbound_tick()
	print("Native repeated attack: %d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _test_two_targets_share_scan() -> void:
	var fixture := _fixture(false, false, false)
	if not fixture.ok:
		_check(false, fixture.error)
		return
	var actors: Array = fixture.actors
	var targets: Array[Dictionary] = fixture.targets
	var runtime: RefCounted = fixture.runtime
	var roster: RefCounted = fixture.roster
	var random: RefCounted = fixture.random
	var audio: Node = fixture.audio
	var player := Player.new(ATTACK_POSITION)
	player.set_facing(Player.Facing.EAST)
	player.last_input = InputFrame.new(InputFrame.A)
	var will := Will.new()
	will.charge = Will.MAX_CHARGE
	var frame := _standing_frame()
	var harness := ScanHarness.new()
	harness.runtime = runtime
	harness.targets = targets
	harness.roster = roster
	harness.random = random
	harness.audio = audio
	for actor: RefCounted in actors:
		_check(actor.tick(Vector2i(32, 16), Vector2i(32, 16), 100).ok,
			"each source-class $90 actor runs its production tick before the attack scan")
	var started: Dictionary = runtime.start(frame, frame.programs, {1: frame}, player, will,
		Callable(self, "_project"), Callable(self, "_allow_collision"))
	_check(started.ok and runtime.standing_sword != null and runtime.flying_sword == null,
		"full-Will standing launch enters the production retained sword lifecycle")
	_sync_target_record(targets[0], actors[0])
	_sync_target_record(targets[1], actors[1])
	var first_rng := [random.state0, random.state1]
	AttackStep.publish(started, player, Callable(harness, "resolve"))
	_check(started.ok and runtime.last_hit_target == 7 and targets[0].pending_damage != 0 and
			targets[1].pending_damage == 0 and actors[0].runtime_collision_flags == RECOVERY_CLASS and
			actors[1].runtime_collision_flags == SOURCE_CLASS,
		"standing launch placement enters recovery on one NPC and leaves the next source-class target hittable")
	_check(audio.requests.size() == 1 and audio.requests[0] == 0x0D,
		"the first NPC hit publishes the source damage-reaction SFX through AttackStep's audio seam")
	_check(first_rng != [random.state0, random.state1], "a damaging hit consumes the shared production random state")
	var restored := false
	var rehit := false
	for frame_index in range(1, 101):
		player.last_input = InputFrame.new(InputFrame.A)
		for actor_index in actors.size():
			var tick_result: Dictionary = actors[actor_index].tick(Vector2i(32, 16),
				Vector2i(32, 16), 100)
			_check(tick_result.ok, "NPC actor ticks before standing-sword frame %d" % frame_index)
			_sync_target_record(targets[actor_index], actors[actor_index])
		if actors[0].runtime_collision_flags == SOURCE_CLASS and not restored:
			restored = true
			_check(actors[0].target_state.current_hp < 100 and actors[0].target_state.pending_damage == 0,
				"recovery expiry applies deferred damage before restoring hit eligibility")
		var previous_audio: int = audio.requests.size()
		var previous_pending: int = targets[0].pending_damage
		var advanced: Dictionary = AttackStep.advance(runtime, {1: frame}, player, Callable(self, "_floor_query"),
			audio, Callable(harness, "resolve"))
		_check(advanced.ok, "standing-sword executor advances on source frame %d" % frame_index)
		_sync_target_record(targets[0], actors[0])
		_sync_target_record(targets[1], actors[1])
		if restored and targets[0].pending_damage != previous_pending and targets[0].pending_damage != 0:
			rehit = true
			break
		if not restored:
			if frame_index == 4:
				_check(audio.requests.size() == 2 and runtime.last_hit_target == 8 and
					targets[0].pending_damage == previous_pending and targets[1].pending_damage != 0,
					"the next source-class NPC is hit by the first later standing-sword placement")
			else:
				_check(audio.requests.size() == previous_audio and targets[0].pending_damage == previous_pending and
						(frame_index > 3 or targets[1].pending_damage == 0),
					"recovery-class NPCs emit no repeated hit SFX before restoration")
	_check(restored and rehit and audio.requests.size() == 3 and targets[0].pending_damage != 0,
		"the restored source class is hit again by a later real standing-sword placement")
	audio.free()

func _test_shield_and_element_immunity_consume_scan() -> void:
	var shield_fixture := _fixture(true)
	if not shield_fixture.ok:
		_check(false, shield_fixture.error)
		return
	var shield_random: RefCounted = shield_fixture.random
	var shield_seed := [shield_random.state0, shield_random.state1]
	var shield_target: RefCounted = shield_fixture.actors[0].target_state
	var shield_bystander: RefCounted = shield_fixture.actors[1].target_state
	var shield_result := AttackStep.resolve_hit(shield_fixture.runtime, ATTACK_PROBE,
		shield_fixture.targets, shield_fixture.roster, _weapon_inputs(), shield_random, shield_fixture.audio)
	_check(shield_result.ok and shield_fixture.runtime.last_hit_target == 7 and
			shield_target.pending_damage == 0 and shield_target.damage_timer == 0 and
			shield_bystander.pending_damage == 0 and shield_fixture.audio.requests == [0x15] and
			shield_seed == [shield_random.state0, shield_random.state1],
		"a shielded first candidate consumes the scan without damage, reaction, or RNG")
	shield_fixture.audio.free()

	var immune_fixture := _fixture(false, true)
	if not immune_fixture.ok:
		_check(false, immune_fixture.error)
		return
	var immune_random: RefCounted = immune_fixture.random
	var immune_seed := [immune_random.state0, immune_random.state1]
	var immune_target: RefCounted = immune_fixture.actors[0].target_state
	var immune_result := AttackStep.resolve_hit(immune_fixture.runtime, ATTACK_PROBE,
		immune_fixture.targets, immune_fixture.roster, _weapon_inputs(), immune_random, immune_fixture.audio)
	_check(immune_result.ok and immune_fixture.runtime.last_hit_target == 7 and immune_target.pending_damage == 0 and
			immune_target.damage_timer == 0 and immune_fixture.audio.requests == [0x15] and
			immune_seed == [immune_random.state0, immune_random.state1],
		"an elementally immune first candidate consumes the scan without deferred damage, reaction, or RNG")
	var low_ap_fixture := _fixture(false, false)
	var low_ap_random: RefCounted = low_ap_fixture.random
	var low_ap_seed := [low_ap_random.state0, low_ap_random.state1]
	var low_ap_target: RefCounted = low_ap_fixture.actors[0].target_state
	var low_ap_result := AttackStep.resolve_hit(low_ap_fixture.runtime, ATTACK_PROBE,
		low_ap_fixture.targets, low_ap_fixture.roster, {"attack_power": 1, "attack_elements": 0,
			"weapon_bonus_elements": 0}, low_ap_random, low_ap_fixture.audio)
	_check(low_ap_result.ok and low_ap_fixture.runtime.last_hit_target == 7 and
			low_ap_target.pending_damage == 0 and low_ap_target.damage_timer == 0 and
			low_ap_fixture.audio.requests == [0x15] and
			low_ap_seed == [low_ap_random.state0, low_ap_random.state1],
		"AP at physical defense consumes the scan without damage, reaction, or RNG")
	low_ap_fixture.audio.free()
	immune_fixture.audio.free()

func _test_flying_sword_outbound_tick() -> void:
	var frame := _flying_frame()
	var player := Player.new(ATTACK_POSITION)
	player.set_facing(Player.Facing.EAST)
	player.last_input = preload("res://godot/game/input_frame.gd").new(1)
	var will := Will.new()
	will.charge = Will.MAX_CHARGE
	var runtime := Runtime.new()
	var started := runtime.start(frame, frame.programs, {1: frame}, player, will,
		Callable(self, "_project"), Callable(self, "_allow_collision"))
	_check(started.ok and runtime.flying_sword != null and
			runtime.flying_sword.phase == runtime.flying_sword.Phase.OUTBOUND,
		"full-Will directional launch enters the production flying-sword outbound phase")
	var ticked := runtime.tick({1: frame}, player, Callable(self, "_floor_query"))
	_check(ticked.ok and runtime.flying_sword.phase == runtime.flying_sword.Phase.OUTBOUND,
		"an active flying-sword outbound object advances through the production runtime without a fallthrough failure")

func _fixture(shield_first: bool = false, immune_first: bool = false,
		block_actor: bool = true) -> Dictionary:
	var table := PackedByteArray()
	table.resize(RandomState.TABLE_SIZE)
	var random := RandomState.new(table, 0, 1)
	var roster := RosterProbe.new()
	var targets: Array[Dictionary] = []
	var actors: Array[RefCounted] = []
	for index in 2:
		var stats := PackedByteArray()
		stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
		stats[TargetState.STATS_PHYSICAL_DEFENSE_OFFSET] = 1
		stats[TargetState.STATS_IMMUNITY_MASK_OFFSET] = 1 if index == 0 and immune_first else 0
		stats[TargetState.STATS_TOUCH_DAMAGE_ELEMENTS_OFFSET] = 0x40 if index == 0 and shield_first else 0
		var target_result := TargetState.from_native_values(index, 7 + index, 100, 1, 1, 0,
			0xD020 + index, 0xD000 + index, stats)
		if not target_result.ok:
			return {"ok": false, "error": target_result.error}
		var target: RefCounted = target_result.state
		var floor_query := Callable(self, "_floor_query") if block_actor else \
			Callable(self, "_blocked_floor_query")
		var actor_result := Actor.create(target, ATTACK_POSITION, 0x01,
			floor_query, random, -1, PackedByteArray(), {}, SOURCE_CLASS)
		if not actor_result.ok:
			return {"ok": false, "error": actor_result.error}
		var actor: RefCounted = actor_result.actor
		if block_actor:
			actor.blocked_on_opaque_action = true
			# Keep the source behavior owner at the already-running >=$20 action in the narrow
			# resolver fixture; actor.tick still performs the real recovery transition.
			actor.current_action = 0x20
		actors.append(actor)
		roster.records.append({"target": target, "actor": actor})
		targets.append({"object_id": 7 + index, "collision_flags": SOURCE_CLASS,
			"position": ATTACK_POSITION, "direction": 0x01, "current_hp": target.current_hp,
			"pending_damage": target.pending_damage, "physical_defense": target.physical_defense,
			"weakness_mask": target.weakness_mask, "immunity_mask": target.immunity_mask,
			"weapon_bonus_elements": 0, "has_shield": target.has_shield, "active": true})
	var runtime := Runtime.new()
	runtime.configure_attack_object_seams(Callable(self, "_project"), Callable(self, "_allow_collision"), {}, Callable())
	var audio := AudioProbe.new()
	return {"ok": true, "runtime": runtime, "roster": roster, "targets": targets,
		"actors": actors, "random": random, "audio": audio}

func _weapon_inputs() -> Dictionary:
	return {"attack_power": 20, "attack_elements": 1, "weapon_bonus_elements": 0}

func _flying_frame() -> Dictionary:
	var programs: Array = []
	for index in 16:
		var records: Array = [{"control": 0xC5, "sprite_selector": 1,
			"source_x_offset": 0, "source_y_offset": 0}]
		programs.append({"ok": true, "sprite_offset": 1, "terminator_offset": 1, "records": records})
	return {"ok": true, "object_id": 5, "speed_ticks": 2, "collision_flags": 0x48,
		"programs": programs, "range_pixels": 10}

func _standing_frame() -> Dictionary:
	var programs: Array = []
	for _index in 16:
		programs.append({"ok": true, "sprite_offset": 1, "terminator_offset": 1,
			"records": [{"control": 0x91, "sprite_selector": 1,
				"source_x_offset": 0, "source_y_offset": 0}]})
	return {"ok": true, "object_id": 5, "speed_ticks": 4, "collision_flags": 0x48,
		"programs": programs, "range_pixels": 10}

func _floor_query(_from: Vector3, to: Vector3) -> float:
	return to.y

func _blocked_floor_query(from: Vector3, to: Vector3) -> Variant:
	return from.y if from == to else null

func _allow_collision(_flags: int, _source: Vector2i, _anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": true}

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16.0), roundi(position.z * 16.0))

func _sync_target_record(record: Dictionary, actor: RefCounted) -> void:
	record["position"] = actor.position
	record["direction"] = actor.direction
	record["collision_flags"] = actor.runtime_collision_flags
	record["current_hp"] = actor.target_state.current_hp
	record["pending_damage"] = actor.target_state.pending_damage

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
