extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
const DamageResolver = preload("res://godot/game/weapon_damage_resolver.gd")
const CombatSetup = preload("res://godot/game/native_combat_setup.gd")
const NpcSpawnState = preload("res://godot/game/npc_spawn_state.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const PlayerVitals = preload("res://godot/game/player_vitals.gd")
const EnemyContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const NativeNpcActor = preload("res://godot/game/native_npc_actor.gd")
const WillCharge = preload("res://godot/game/will_charge.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const PlayerCombatInputs = preload("res://godot/game/ffa_player_combat_inputs.gd")
const PhysicalInput = preload("res://godot/app/physical_input.gd")
const PlayerState = preload("res://godot/game/player_state.gd")

@onready var world = $World
@onready var player_marker: Sprite3D = $Player
@onready var rabite_marker: Sprite3D = $Rabite
@onready var status_label: Label = $Hud/Status

var _player: RefCounted
var _driver: RefCounted
var _floor_query: Callable
var _rom: PackedByteArray
var _rom_error := ""
var _sword_attack_frame: Dictionary = {}
var _sword_streams: Array = []
var _rabite_definition: Dictionary = {}
var _rabite_stats: Dictionary = {}
var _player_vitals: RefCounted
var _player_stats: Dictionary = {}
var _player_defense: int = 0
var _player_damage_timer: int = 0
var _player_defeated: bool = false
var _will_charge: RefCounted
var _random_state: RefCounted
var _weapon_inputs: Dictionary = {}
var _target_state: RefCounted
var _npc_actor: RefCounted
var _active_attack: RefCounted
var _targets: Array[Dictionary] = []
var _last_hit_target: int = -1
var _last_hit_damage: int = -1
var _last_random_byte: int = -1
var _last_attack_charge: int = 0
var _last_damage_application: Dictionary = {}
var _last_player_damage: Dictionary = {}
var _physical_input: RefCounted = PhysicalInput.new()

func _ready() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_rom_error = loaded.error
		status_label.text = "FFA ROM required\n%s" % _rom_error
		set_process(false)
		return
	_rom = loaded.bytes
	_sword_attack_frame = AttackFrameDecoder.decode_sword_frame(_rom)
	if not _sword_attack_frame.ok:
		_rom_error = "sword attack frame failed: %s" % _sword_attack_frame.error
		status_label.text = _rom_error
		set_process(false)
		return
	_sword_streams.clear()
	for stream_offset in _sword_attack_frame.stream_offsets:
		var stream := AttackFrameDecoder.decode_stream(_rom, stream_offset)
		if not stream.ok:
			_rom_error = "sword attack stream failed: %s" % stream.error
			status_label.text = _rom_error
			set_process(false)
			return
		_sword_streams.append(stream.records)
	_rabite_definition = NpcDecoder.decode_rabite_definition(_rom)
	if not _rabite_definition.ok:
		_rom_error = "Rabite presentation failed: %s" % _rabite_definition.error
		status_label.text = _rom_error
		set_process(false)
		return
	var combat_setup := CombatSetup.load_file()
	if not combat_setup.ok:
		_rom_error = "native combat setup failed: %s" % combat_setup.error
		status_label.text = _rom_error
		set_process(false)
		return
	_rabite_stats = NpcDecoder.decode_stats(_rom, int(_rabite_definition.stat_table_index))
	if not _rabite_stats.ok:
		_rom_error = "Rabite stats failed: %s" % _rabite_stats.error
		status_label.text = _rom_error
		set_process(false)
		return
	_weapon_inputs = PlayerCombatInputs.decode_weapon(_rom, int(combat_setup.equipment_id),
		int(combat_setup.stat_power), int(combat_setup.main_game_state))
	if not _weapon_inputs.ok:
		_rom_error = "weapon setup failed: %s" % _weapon_inputs.error
		status_label.text = _rom_error
		set_process(false)
		return
	var random_table := _rom.slice(RandomState.TABLE_OFFSET,
		RandomState.TABLE_OFFSET + RandomState.TABLE_SIZE)
	_random_state = RandomState.new(random_table, int(combat_setup.random_state0),
		int(combat_setup.random_state1))
	if not _random_state.is_valid():
		_rom_error = "native random setup is invalid"
		status_label.text = _rom_error
		set_process(false)
		return
	var spawn := NpcSpawnState.create(0x11, _rabite_definition.record_bytes,
		_rabite_stats.record_bytes, _random_state)
	if not spawn.ok:
		_rom_error = "Rabite spawn failed: %s" % spawn.error
		status_label.text = _rom_error
		set_process(false)
		return
	var spawned: RefCounted = spawn.state
	var target := TargetState.from_native_values(0, 7, spawned.current_hp, spawned.behavior_delay,
		spawned.movement_speed, 0,
		int(_rabite_stats.source.cpu_address), int(_rabite_definition.source.cpu_address),
		_rabite_stats.record_bytes)
	if not target.ok:
		_rom_error = "Rabite target state failed: %s" % target.error
		status_label.text = _rom_error
		set_process(false)
		return
	_target_state = target.state
	_player_vitals = PlayerVitals.new(int(combat_setup.player_current_hp), int(combat_setup.player_max_hp))
	_player_stats = {
		"stamina": int(combat_setup.stat_stamina),
		"power": int(combat_setup.stat_power),
		"will": int(combat_setup.stat_will),
	}
	_player_defense = int(combat_setup.player_defense)
	_will_charge = WillCharge.new(int(combat_setup.will_charge), int(combat_setup.will_subpoint))
	var rabite_error: Error = rabite_marker.load_from_definition(_rabite_definition)
	if rabite_error != OK:
		_rom_error = "Rabite presentation failed: %s" % error_string(rabite_error)
		status_label.text = _rom_error
		set_process(false)
		return
	var billboard_error: Error = player_marker.load_from_rom(_rom)
	if billboard_error != OK:
		_rom_error = "player presentation failed: %s" % error_string(billboard_error)
		status_label.text = _rom_error
		set_process(false)
		return

	# Every presentation and attack definition is now owned by native Godot state.  Do not retain
	# the source image beyond initialization: gameplay must not become a hidden ROM reader.
	_rom = PackedByteArray()
	var authored_spawn: Variant = world.authored_spawn()
	if not authored_spawn is Vector3:
		_rom_error = "authored native spawn is missing from the world source"
		status_label.text = _rom_error
		set_process(false)
		return
	_player = PlayerState.new(authored_spawn)
	_floor_query = Callable(world, "floor_for_step")
	var npc_position: Vector3 = authored_spawn + Vector3(-0.875, 0.0, -0.5625)
	var actor_result := NativeNpcActor.create(_target_state, npc_position, NativeNpcActor.DIRECTION_SOUTH,
		_floor_query, _random_state)
	if not actor_result.ok:
		_rom_error = "native Rabite actor failed: %s" % actor_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_npc_actor = actor_result.actor
	_targets = [{
		"object_id": 7,
		"collision_flags": spawned.collision_flags,
		"position": _npc_actor.position,
		"current_hp": _target_state.current_hp,
		"pending_damage": _target_state.pending_damage,
		"physical_defense": int(_rabite_stats.physical_defense),
		"weakness_mask": int(_rabite_stats.weakness_mask),
		"immunity_mask": int(_rabite_stats.immunity_mask),
		"touch_damage_elements": int(_rabite_stats.touch_damage_elements),
		"touch_damage": int(_rabite_stats.touch_damage),
		"active": true,
	}]
	_driver = FixedStepDriver.new()
	_update_presentation()

func _process(delta: float) -> void:
	if _player == null:
		return
	_driver.advance(delta, Callable(self, "_fixed_tick"))
	_update_presentation()

func _fixed_tick(injected_held_buttons: int = -1) -> void:
	if _player_defeated:
		return
	var held: int = _physical_input.sample_keyboard() if injected_held_buttons < 0 else injected_held_buttons
	if _player_damage_timer > 0:
		_player_damage_timer -= 1
	_will_charge.tick(int(_player_stats.will))
	var dispatch_requested: bool = _player.tick(held, _floor_query, _active_attack != null and _active_attack.active)
	_tick_npc_actor()
	_sync_target_state()
	_try_enemy_contact_damage()
	if dispatch_requested:
		_start_sword_attack()
	if _active_attack != null and _active_attack.active:
		_active_attack.tick()
		_resolve_active_attack_hit()
		if not _active_attack.active:
			_player.finish_attack_dispatch(false)
	_sync_target_state()

func _tick_npc_actor() -> void:
	var npc_source: Variant = world.source_pixel_position(_npc_actor.position)
	var player_source: Variant = world.source_pixel_position(_player.position)
	if not npc_source is Vector2i or not player_source is Vector2i:
		_rom_error = "native NPC source coordinate conversion failed"
		status_label.text = _rom_error
		set_process(false)
		return
	var result: Dictionary = _npc_actor.tick(npc_source, player_source, _player_vitals.current_hp,
		world.floor_for_step(_npc_actor.position, _npc_actor.position) != null)
	if not result.ok:
		_rom_error = "native NPC actor failed: %s" % result.error
		status_label.text = _rom_error
		set_process(false)
		return
	_last_damage_application = result.get("damage_application", {})

func _sync_target_state() -> void:
	if _npc_actor == null or _targets.is_empty():
		return
	_targets[0]["position"] = _npc_actor.position
	_targets[0]["current_hp"] = _target_state.current_hp
	_targets[0]["pending_damage"] = _target_state.pending_damage
	_targets[0]["active"] = _npc_actor.active
	if not _npc_actor.active:
		rabite_marker.visible = false

func _start_sword_attack() -> void:
	_last_hit_target = -1
	_last_hit_damage = -1
	_last_random_byte = -1
	_last_attack_charge = _will_charge.consume()
	var stream_index: int = ActiveAttack.NORMAL_STANDING_STREAM_BASE + _player.facing
	if stream_index < 0 or stream_index >= _sword_streams.size():
		_rom_error = "sword attack stream index %d is not initialized" % stream_index
		status_label.text = _rom_error
		set_process(false)
		return
	var attack := ActiveAttack.new()
	var stream_records: Array[Dictionary] = _sword_streams[stream_index]
	if not attack.begin(_sword_attack_frame, stream_records, _player.facing, _player.position):
		_rom_error = "sword attack timeline could not start"
		status_label.text = _rom_error
		set_process(false)
		return
	_active_attack = attack
	_resolve_active_attack_hit()

func _resolve_active_attack_hit() -> void:
	if _active_attack == null or not _active_attack.active or _last_hit_target >= 0:
		return
	var hit := CombatResolver.first_player_attack_hit(_active_attack.attack_probe(), _targets)
	if hit.hit:
		_last_hit_target = int(hit.target_id)
		var random_result: Dictionary = _random_state.next_byte()
		if not random_result.ok:
			_rom_error = "native random state failed: %s" % random_result.error
			status_label.text = _rom_error
			set_process(false)
			return
		_last_random_byte = int(random_result.value)
		var damage := DamageResolver.resolve({
			"attack_power": int(_weapon_inputs.attack_power),
			"physical_defense": int(_targets[0].physical_defense),
			"attack_elements": int(_weapon_inputs.attack_elements),
			"weapon_bonus_elements": int(_weapon_inputs.weapon_bonus_elements),
			"weakness_mask": int(_targets[0].weakness_mask),
			"immunity_mask": int(_targets[0].immunity_mask),
			"charge": _last_attack_charge,
			"random_byte": _last_random_byte,
		})
		if not damage.ok:
			_rom_error = "native damage resolution failed: %s" % damage.error
			status_label.text = _rom_error
			set_process(false)
			return
		_last_hit_damage = int(damage.queued_damage)
		if not _target_state.queue_damage(_last_hit_damage):
			_rom_error = "native target pending-damage update failed: %s" % _target_state.validation_error
			status_label.text = _rom_error
			set_process(false)
			return
		_targets[0]["pending_damage"] = _target_state.pending_damage

func _try_enemy_contact_damage() -> void:
	if _player_damage_timer != 0 or _targets.is_empty():
		return
	var target: Dictionary = _targets[0]
	if not bool(target.get("active", true)) or int(target.get("current_hp", 0)) <= 0:
		return
	if not EnemyContactDamage.overlaps(_player.position, target.get("position", null)):
		return
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		_rom_error = "native random state failed during contact damage: %s" % random_result.error
		status_label.text = _rom_error
		set_process(false)
		return
	var damage := EnemyContactDamage.resolve(int(target.get("touch_damage", 0)), _player_defense,
		int(random_result.value))
	if not damage.ok:
		_rom_error = "native contact damage resolution failed: %s" % damage.error
		status_label.text = _rom_error
		set_process(false)
		return
	var applied: Dictionary = _player_vitals.subtract_damage(int(damage.damage))
	if not applied.ok:
		_rom_error = "native player damage application failed: %s" % applied.error
		status_label.text = _rom_error
		set_process(false)
		return
	_player_damage_timer = int(damage.damage_timer)
	_last_player_damage = damage.duplicate()
	_last_player_damage["random_byte"] = int(random_result.value)
	_last_player_damage["remaining_hp"] = int(applied.remaining_hp)
	if applied.defeated:
		_player_defeated = true
		player_marker.visible = false

func _update_presentation() -> void:
	if _player == null:
		return
	player_marker.position = _project_for_presentation(_player.position) + Vector3(0.0, 0.55, 0.0)
	var combat_status := ""
	if _active_attack != null and _active_attack.active:
		combat_status = "\nSword frame %d" % _active_attack.current_step
	if _last_hit_target >= 0:
		combat_status += "\nHit NPC $%02X (queued %d)" % [_last_hit_target, _last_hit_damage]
	if not _last_player_damage.is_empty():
		combat_status += "\nTouched for %d (timer %d)" % [
			int(_last_player_damage.damage), _player_damage_timer]
	if _npc_actor != null and _npc_actor.blocked_on_opaque_action:
		combat_status += "\nNPC action $%02X needs object-jump port" % _npc_actor.current_action
	status_label.text = "FFA native\nHP: %d/%d · DP: %d · AP: %d · Will: %d\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrow keys move · Z/X attack%s" % [
		_player_vitals.current_hp, _player_vitals.max_hp, _player_defense, _weapon_inputs.attack_power,
		_will_charge.charge,
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count, combat_status]
	if _npc_actor != null:
		rabite_marker.position = _project_for_presentation(_npc_actor.position) + Vector3(0.0, 0.55, 0.0)


func _project_for_presentation(source_position: Vector3) -> Vector3:
	var projected: Variant = world.project_authored_position(source_position)
	return projected if projected is Vector3 else source_position
