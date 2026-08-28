extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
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
var _active_attack: RefCounted
var _targets: Array[Dictionary] = []
var _last_hit_target: int = -1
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
	_targets = [{
		"object_id": 7,
		"collision_flags": 0x91,
		"position": authored_spawn + Vector3(-0.875, 0.0, -0.5625),
	}]
	_driver = FixedStepDriver.new()
	_floor_query = Callable(world, "floor_for_step")
	_update_presentation()

func _process(delta: float) -> void:
	if _player == null:
		return
	_driver.advance(delta, Callable(self, "_fixed_tick"))
	_update_presentation()

func _fixed_tick(injected_held_buttons: int = -1) -> void:
	var held: int = _physical_input.sample_keyboard() if injected_held_buttons < 0 else injected_held_buttons
	var dispatch_requested: bool = _player.tick(held, _floor_query, _active_attack != null and _active_attack.active)
	if dispatch_requested:
		_start_sword_attack()
	if _active_attack != null and _active_attack.active:
		_active_attack.tick()
		_resolve_active_attack_hit()
		if not _active_attack.active:
			_player.finish_attack_dispatch(false)

func _start_sword_attack() -> void:
	_last_hit_target = -1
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

func _update_presentation() -> void:
	if _player == null:
		return
	player_marker.position = _project_for_presentation(_player.position) + Vector3(0.0, 0.55, 0.0)
	var combat_status := ""
	if _active_attack != null and _active_attack.active:
		combat_status = "\nSword frame %d" % _active_attack.current_step
	if _last_hit_target >= 0:
		combat_status += "\nHit NPC $%02X (damage deferred)" % _last_hit_target
	status_label.text = "FFA native\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrow keys move · Z/X attack%s" % [
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count, combat_status]
	rabite_marker.position = _project_for_presentation(_targets[0].position) + Vector3(0.0, 0.55, 0.0)


func _project_for_presentation(source_position: Vector3) -> Vector3:
	var projected: Variant = world.project_authored_position(source_position)
	return projected if projected is Vector3 else source_position
