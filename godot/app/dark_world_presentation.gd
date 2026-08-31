class_name FfaDarkWorldPresentation
extends WorldEnvironment

const PlayerStatus = preload("res://godot/game/player_status.gd")

# setDarkGraphicEffect writes BGP $3f: three of four source indices become the darkest shade.
# The authored 3D world has no Game Boy colour indices, so retain the evidenced one-in-four light
# fraction across its background and two lighting sources instead of inventing a pixel remap.
const DARK_LIGHT_FRACTION := 1.0 / 4.0

@export var sun_path := NodePath("../Sun")

var current_dark := false
var _sun: DirectionalLight3D
var _base_background_color: Color
var _base_ambient_energy := 0.0
var _base_sun_energy := 0.0

func _ready() -> void:
	_sun = get_node_or_null(sun_path) as DirectionalLight3D
	if environment == null or _sun == null:
		return
	environment = environment.duplicate(true)
	_base_background_color = environment.background_color
	_base_ambient_energy = environment.ambient_light_energy
	_base_sun_energy = _sun.light_energy

func present(status_flags: int) -> Error:
	if status_flags < 0 or status_flags > 0xFF:
		return ERR_INVALID_PARAMETER
	if environment == null or _sun == null:
		return ERR_UNCONFIGURED
	var dark := (status_flags & PlayerStatus.DARK) != 0
	if dark == current_dark:
		return OK
	current_dark = dark
	var light_fraction := DARK_LIGHT_FRACTION if dark else 1.0
	environment.background_color = Color(
		_base_background_color.r * light_fraction,
		_base_background_color.g * light_fraction,
		_base_background_color.b * light_fraction,
		_base_background_color.a)
	environment.ambient_light_energy = _base_ambient_energy * light_fraction
	_sun.light_energy = _base_sun_energy * light_fraction
	return OK
