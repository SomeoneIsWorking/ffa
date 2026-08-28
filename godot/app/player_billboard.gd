extends Sprite3D

const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const PLAYER_PALETTE := [
	Color(0.03, 0.05, 0.08, 0.0),
	Color(0.17, 0.23, 0.28, 1.0),
	Color(0.52, 0.65, 0.63, 1.0),
	Color(0.90, 0.75, 0.49, 1.0),
]

func load_from_rom(rom: PackedByteArray) -> Error:
	var pose: Dictionary = PlayerDecoder.decode_pose(rom, 3, false)
	if not pose.ok:
		push_error("FFA player billboard could not decode pose: %s" % pose.error)
		return ERR_INVALID_DATA

	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var tiles: Array[PackedByteArray] = pose.tiles
	for tile_index in range(tiles.size()):
		var pixels: PackedByteArray = tiles[tile_index]
		var tile_x := (tile_index % 2) * 8
		var tile_y := (tile_index / 2) * 8
		for row in range(8):
			for column in range(8):
				image.set_pixel(tile_x + column, tile_y + row, PLAYER_PALETTE[pixels[row * 8 + column]])

	texture = ImageTexture.create_from_image(image)
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	return OK
