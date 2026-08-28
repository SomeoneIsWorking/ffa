extends Node3D

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerState = preload("res://godot/game/player_state.gd")

@onready var world = $World
@onready var player_marker: Sprite3D = $Player
@onready var status_label: Label = $Hud/Status

var _player: RefCounted
var _driver: RefCounted
var _floor_query: Callable
var _rom: PackedByteArray
var _rom_error := ""

func _ready() -> void:
	var loaded := RomSource.load_base_rom()
	if not loaded.ok:
		_rom_error = loaded.error
		status_label.text = "FFA ROM required\n%s" % _rom_error
		set_process(false)
		return
	_rom = loaded.bytes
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
	_player.tick(held, _floor_query)

func _update_presentation() -> void:
	if _player == null:
		return
	player_marker.position = _player.position + Vector3(0.0, 0.55, 0.0)
	status_label.text = "FFA native\nroom-space: %.3f, %.3f, %.3f\nticks: %d\nArrow keys move · Z/X attack" % [
		_player.position.x, _player.position.y, _player.position.z, _player.tick_count]
