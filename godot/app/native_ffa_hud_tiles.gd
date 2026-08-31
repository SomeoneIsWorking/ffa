class_name FfaNativeHudTiles
extends RefCounted

const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")
const NativeFont = preload("res://godot/app/native_ffa_font.gd")

const TILE_ID_BASE := 0xF0
const ATLAS_COLUMNS := 16
const ATLAS_ROWS := 3

var _texture: Texture2D

func configure(status_bar: Variant) -> String:
	var validation_error := FontDecoder.validate_status_bar(status_bar)
	if not validation_error.is_empty():
		return validation_error
	var tiles: Array = status_bar.tiles
	var image := Image.create(ATLAS_COLUMNS * FontDecoder.TILE_WIDTH,
		ATLAS_ROWS * FontDecoder.TILE_HEIGHT, false, Image.FORMAT_RGBA8)
	for tile_index in FontDecoder.STATUS_BAR_TILE_COUNT:
		var pixels: PackedByteArray = tiles[tile_index]
		for row in FontDecoder.TILE_HEIGHT:
			for column in FontDecoder.TILE_WIDTH:
				var value := int(pixels[row * FontDecoder.TILE_WIDTH + column])
				image.set_pixel(tile_index % ATLAS_COLUMNS * FontDecoder.TILE_WIDTH + column,
					tile_index / ATLAS_COLUMNS * FontDecoder.TILE_HEIGHT + row,
					Color(1.0, 1.0, 1.0, NativeFont.PIXEL_COLORS[value]))
	_texture = ImageTexture.create_from_image(image)
	return ""

func is_ready() -> bool:
	return _texture != null

func draw_block(canvas: CanvasItem, destination: Rect2) -> bool:
	if not is_ready():
		return false
	canvas.draw_texture_rect(_texture, destination, false)
	return true

func draw_tile(canvas: CanvasItem, tile_id: int, destination: Rect2) -> bool:
	var tile_index := tile_id - TILE_ID_BASE
	if not is_ready() or tile_index < 0 or tile_index >= FontDecoder.STATUS_BAR_TILE_COUNT:
		return false
	var source := Rect2(tile_index % ATLAS_COLUMNS * FontDecoder.TILE_WIDTH,
		tile_index / ATLAS_COLUMNS * FontDecoder.TILE_HEIGHT,
		FontDecoder.TILE_WIDTH, FontDecoder.TILE_HEIGHT)
	canvas.draw_texture_rect_region(_texture, destination, source)
	return true
