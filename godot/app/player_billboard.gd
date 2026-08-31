extends Sprite3D

const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const PLAYER_PALETTE: Array[Color] = [
	Color(0.03, 0.05, 0.08, 0.0),
	Color(0.17, 0.23, 0.28, 1.0),
	Color(0.52, 0.65, 0.63, 1.0),
	Color(0.90, 0.75, 0.49, 1.0),
]
# setDarkGraphicEffect writes $bf to OBP1: source indices 1/2 select the darkest shade and
# index 3 selects the next lighter shade. Keep the transparent source index transparent.
const DARK_PLAYER_PALETTE: Array[Color] = [
	PLAYER_PALETTE[0],
	PLAYER_PALETTE[1],
	PLAYER_PALETTE[1],
	PLAYER_PALETTE[2],
]

var _normal_pose_textures: Dictionary = {}
var _dark_pose_textures: Dictionary = {}
var current_animation := -1
var current_dark := false

func load_from_pose_set(pose_set: Dictionary) -> Error:
	var validation_error := PlayerDecoder.validate_pose_set(pose_set)
	if not validation_error.is_empty():
		push_error("FFA player billboard pose set is invalid: %s" % validation_error)
		return ERR_INVALID_DATA
	var normal_textures: Dictionary = {}
	var dark_textures: Dictionary = {}
	for pose in pose_set.poses:
		var animation := int(pose.animation)
		normal_textures[animation] = _texture_from_pose(pose, PLAYER_PALETTE)
		dark_textures[animation] = _texture_from_pose(pose, DARK_PLAYER_PALETTE)
	_normal_pose_textures = normal_textures
	_dark_pose_textures = dark_textures
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	current_animation = PlayerDecoder.animation_index(3, false)
	current_dark = false
	texture = _normal_pose_textures[current_animation]
	return OK

func present(projected_position: Vector3, player: RefCounted, status_flags: int) -> void:
	position = projected_position + Vector3(0.0, 0.55, 0.0)
	var walking := bool(player.walking) and (status_flags & PlayerStatus.STONE) == 0
	var moogle := (status_flags & PlayerStatus.MOOGLE) != 0
	var animation := PlayerDecoder.animation_index(int(player.facing), walking, moogle)
	var dark := (status_flags & PlayerStatus.DARK) != 0
	var pose_textures: Dictionary = _dark_pose_textures if dark else _normal_pose_textures
	if pose_textures.has(animation):
		current_animation = animation
		current_dark = dark
		texture = pose_textures[animation]

func _texture_from_pose(pose: Dictionary, palette: Array[Color]) -> Texture2D:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var tiles: Array[PackedByteArray] = pose.tiles
	for tile_index in range(tiles.size()):
		var pixels: PackedByteArray = tiles[tile_index]
		var tile_x := (tile_index % 2) * 8
		var tile_y := (tile_index / 2) * 8
		for row in range(8):
			for column in range(8):
				var color_index := int(pixels[row * 8 + column])
				image.set_pixel(tile_x + column, tile_y + row, palette[color_index])
	return ImageTexture.create_from_image(image)
