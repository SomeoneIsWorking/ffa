extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const PlayerState = preload("res://godot/game/player_state.gd")

@onready var world = $World
@onready var player_marker: Sprite3D = $Player
@onready var status_label: Label = $Hud/Status

var _player: RefCounted
var _driver: RefCounted
var _floor_query: Callable
var _rom: PackedByteArray
var _rom_error := ""
var _sword_attack_frame: Dictionary = {}
var _active_attack: RefCounted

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
	var billboard_error: Error = player_marker.load_from_rom(_rom)
	if billboard_error != OK:
		_rom_error = "player presentation failed: %s" % error_string(billboard_error)
		status_label.text = _rom_error
		set_process(false)
		return

	_player = PlayerState.new(Vector3(65.0, 11.0, 36.0))
	_driver = FixedStepDriver.new()
	_floor_query = Callable(world, "floor_for_step")
	_update_presentation()

func _process(delta: float) -> void:
	if _player == null:
		return
	_driver.advance(delta, Callable(self, "_fixed_tick"))
	_update_presentation()

func _fixed_tick() -> void:
	var held := 0
	if Input.is_key_pressed(KEY_RIGHT):
		held |= InputFrame.RIGHT
	if Input.is_key_pressed(KEY_LEFT):
		held |= InputFrame.LEFT
	if Input.is_key_pressed(KEY_UP):
		held |= InputFrame.UP
	if Input.is_key_pressed(KEY_DOWN):
		held |= InputFrame.DOWN
	if Input.is_key_pressed(KEY_Z):
		held |= InputFrame.A
	if Input.is_key_pressed(KEY_X):
		held |= InputFrame.B
	var dispatch_requested: bool = _player.tick(held, _floor_query, _active_attack != null and _active_attack.active)
	if dispatch_requested:
		_start_sword_attack()
	if _active_attack != null and _active_attack.active:
		_active_attack.tick()
		if not _active_attack.active:
			_player.finish_attack_dispatch(false)

func _start_sword_attack() -> void:
	var stream_index: int = ActiveAttack.NORMAL_STANDING_STREAM_BASE + _player.facing
	var stream_offset: int = _sword_attack_frame.stream_offsets[stream_index]
	var stream := AttackFrameDecoder.decode_stream(_rom, stream_offset)
	if not stream.ok:
		_rom_error = "sword attack stream failed: %s" % stream.error
		status_label.text = _rom_error
		set_process(false)
		return
	var attack := ActiveAttack.new()
	if not attack.begin(_sword_attack_frame, stream.records, _player.facing, _player.position):
		_rom_error = "sword attack timeline could not start"
		status_label.text = _rom_error
		set_process(false)
		return
	_active_attack = attack

func _update_presentation() -> void:
	if _player == null:
		return
	player_marker.position = _player.position + Vector3(0.0, 0.55, 0.0)
	status_label.text = "FFA native\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrow keys move · Z/X attack" % [
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count]
