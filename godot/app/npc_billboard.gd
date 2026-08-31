class_name FfaNpcBillboard
extends Sprite3D

const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const OAM_X_FLIP: int = 0x20

var _status_indicator: Label3D

func load_from_definition(definition: Dictionary, direction: int = 3, animation: int = 0) -> Error:
	var pose := NpcDecoder.decode_pose(definition, direction, animation)
	if not pose.ok:
		push_error("FFA NPC billboard could not decode pose: %s" % pose.error)
		return ERR_INVALID_DATA
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var palette = PlayerBillboard.PLAYER_PALETTE
	var tiles: Array[PackedByteArray] = pose.tiles
	var flip_x: bool = (int(pose.attr) & OAM_X_FLIP) != 0
	for tile_index in range(tiles.size()):
		var pixels: PackedByteArray = tiles[tile_index]
		var tile_x := tile_index * 8
		for row in 8:
			for column in 8:
				var source_column := 7 - column if flip_x else column
				image.set_pixel(tile_x + column, row, palette[pixels[row * 8 + source_column]])
	texture = ImageTexture.create_from_image(image)
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	pixel_size = VoxelScale.VOXEL_SIZE
	return OK

func present_status(status: Dictionary) -> void:
	var labels: Array[String] = []
	if bool(status.get("sleep", false)):
		labels.append("SLEEP")
	if bool(status.get("mute", false)):
		labels.append("MUTE")
	if _status_indicator == null:
		_status_indicator = Label3D.new()
		_status_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_status_indicator.outline_size = 4
		_status_indicator.outline_modulate = Color(0.02, 0.03, 0.06)
		_status_indicator.pixel_size = VoxelScale.VOXEL_SIZE * 0.4
		_status_indicator.position = Vector3(0.0, 0.85, 0.0)
		add_child(_status_indicator)
	_status_indicator.text = "\n".join(labels)
	_status_indicator.visible = not labels.is_empty()
