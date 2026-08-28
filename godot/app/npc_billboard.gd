class_name FfaNpcBillboard
extends Sprite3D

const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

func load_from_definition(definition: Dictionary, direction: int = 3, animation: int = 0) -> Error:
	var pose := NpcDecoder.decode_pose(definition, direction, animation)
	if not pose.ok:
		push_error("FFA NPC billboard could not decode pose: %s" % pose.error)
		return ERR_INVALID_DATA
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var palette = PlayerBillboard.PLAYER_PALETTE
	var tiles: Array[PackedByteArray] = pose.tiles
	for tile_index in range(tiles.size()):
		var pixels: PackedByteArray = tiles[tile_index]
		var tile_x := tile_index * 8
		for row in 8:
			for column in 8:
				image.set_pixel(tile_x + column, row, palette[pixels[row * 8 + column]])
	texture = ImageTexture.create_from_image(image)
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	return OK
