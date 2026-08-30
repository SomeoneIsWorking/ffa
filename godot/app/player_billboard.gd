extends Sprite3D

const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const PLAYER_PALETTE := [
	Color(0.03, 0.05, 0.08, 0.0),
	Color(0.17, 0.23, 0.28, 1.0),
	Color(0.52, 0.65, 0.63, 1.0),
	Color(0.90, 0.75, 0.49, 1.0),
]

var _pose_textures: Dictionary = {}
var current_animation := -1

func load_from_pose_set(pose_set: Dictionary) -> Error:
	var validation_error := PlayerDecoder.validate_pose_set(pose_set)
	if not validation_error.is_empty():
		push_error("FFA player billboard pose set is invalid: %s" % validation_error)
		return ERR_INVALID_DATA
	var textures: Dictionary = {}
	for pose in pose_set.poses:
		var animation := int(pose.animation)
		textures[animation] = _texture_from_pose(pose)
	_pose_textures = textures
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	current_animation = PlayerDecoder.animation_index(3, false)
	texture = _pose_textures[current_animation]
	return OK

func present(projected_position: Vector3, player: RefCounted, status_flags: int) -> void:
	position = projected_position + Vector3(0.0, 0.55, 0.0)
	var walking := bool(player.walking) and (status_flags & PlayerStatus.STONE) == 0
	var moogle := (status_flags & PlayerStatus.MOOGLE) != 0
	var animation := PlayerDecoder.animation_index(int(player.facing), walking, moogle)
	if _pose_textures.has(animation):
		current_animation = animation
		texture = _pose_textures[animation]

func _texture_from_pose(pose: Dictionary) -> Texture2D:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var tiles: Array[PackedByteArray] = pose.tiles
	for tile_index in range(tiles.size()):
		var pixels: PackedByteArray = tiles[tile_index]
		var tile_x := (tile_index % 2) * 8
		var tile_y := (tile_index / 2) * 8
		for row in range(8):
			for column in range(8):
				var color_index := int(pixels[row * 8 + column])
				image.set_pixel(tile_x + column, tile_y + row, PLAYER_PALETTE[color_index])
	return ImageTexture.create_from_image(image)
