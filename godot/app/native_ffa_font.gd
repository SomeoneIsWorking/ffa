class_name FfaNativeFont
extends RefCounted

const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")
const PIXEL_COLORS := [0.0, 0.38, 0.72, 1.0]

var _glyphs: Array = []
var _texture: Texture2D

func configure(font: Dictionary) -> String:
	var validation_error := FontDecoder.validate(font)
	if not validation_error.is_empty():
		return validation_error
	_glyphs = font.glyphs
	var image := Image.create(FontDecoder.TILE_WIDTH * FontDecoder.GLYPH_COUNT,
		FontDecoder.TILE_HEIGHT, false, Image.FORMAT_RGBA8)
	for glyph_index in FontDecoder.GLYPH_COUNT:
		var pixels: PackedByteArray = _glyphs[glyph_index]
		for row in FontDecoder.TILE_HEIGHT:
			for column in FontDecoder.TILE_WIDTH:
				var value := int(pixels[row * FontDecoder.TILE_WIDTH + column])
				image.set_pixel(glyph_index * FontDecoder.TILE_WIDTH + column, row,
					Color(1.0, 1.0, 1.0, PIXEL_COLORS[value]))
	_texture = ImageTexture.create_from_image(image)
	return ""

func is_ready() -> bool:
	return _glyphs.size() == FontDecoder.GLYPH_COUNT and _texture != null

static func configure_overlays(overlays: Array, font: Dictionary) -> String:
	for overlay in overlays:
		var error: String = overlay.set_font_data(font)
		if not error.is_empty():
			return error
	return ""

func draw_text(canvas: CanvasItem, origin: Vector2, text: String, pixel_scale: Vector2,
		color: Color, line_spacing: int = 1) -> void:
	if not is_ready():
		return
	var cursor := origin
	var advance := Vector2(pixel_scale.x * FontDecoder.TILE_WIDTH, 0.0)
	for character in text:
		if character == "\n":
			cursor.x = origin.x
			cursor.y += pixel_scale.y * float(FontDecoder.TILE_HEIGHT + line_spacing)
			continue
		var glyph_index := FontDecoder.glyph_index(character)
		if glyph_index >= 0:
			canvas.draw_texture_rect_region(_texture, Rect2(cursor,
				pixel_scale * Vector2(FontDecoder.TILE_WIDTH, FontDecoder.TILE_HEIGHT)),
				Rect2(glyph_index * FontDecoder.TILE_WIDTH, 0,
					FontDecoder.TILE_WIDTH, FontDecoder.TILE_HEIGHT), color)
		cursor += advance

func draw_tile(canvas: CanvasItem, tile_id: int, destination: Rect2,
		color: Color = Color.WHITE) -> bool:
	var tile_index := FontDecoder.font_tile_index(tile_id)
	if not is_ready() or tile_index < 0:
		return false
	canvas.draw_texture_rect_region(_texture, destination,
		Rect2(tile_index * FontDecoder.TILE_WIDTH, 0,
			FontDecoder.TILE_WIDTH, FontDecoder.TILE_HEIGHT), color)
	return true
