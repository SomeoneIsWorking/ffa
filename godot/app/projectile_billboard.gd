class_name FfaProjectileBillboard
extends Sprite3D

const Decoder = preload("res://godot/assets/ffa_projectile_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

func load_from_definition(definition: Dictionary) -> Error:
	var graphics: Dictionary = definition.get("graphics", {})
	var tile_order: Dictionary = definition.get("tile_order", {})
	var tile_count := int(graphics.get("tile_count", 0))
	if not definition.get("ok", false) or tile_count <= 0 or tile_count > 8 or tile_count % 2 != 0:
		return ERR_INVALID_DATA
	var order: PackedByteArray = tile_order.get("entries", PackedByteArray())
	if order.size() != tile_count:
		return ERR_INVALID_DATA
	var image := Image.create(16, (tile_count / 2) * 8, false, Image.FORMAT_RGBA8)
	for destination in tile_count:
		var decoded := Decoder.decode_tile(definition, int(order[destination]))
		if not decoded.ok:
			return ERR_INVALID_DATA
		var pixels: PackedByteArray = decoded.pixels
		var tile_x := (destination % 2) * 8
		var tile_y := (destination / 2) * 8
		for row in 8:
			for column in 8:
				image.set_pixel(tile_x + column, tile_y + row,
					PlayerBillboard.PLAYER_PALETTE[pixels[row * 8 + column]])
	texture = ImageTexture.create_from_image(image)
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	return OK
