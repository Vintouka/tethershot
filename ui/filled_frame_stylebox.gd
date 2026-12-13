@tool
class_name FilledFrameStyleBox
extends StyleBox
## A button/panel style made of a flat fill with a 9-slice frame texture drawn on top.
## Used because the frame art (textboxT.png) has a transparent middle: a plain
## StyleBoxTexture can't draw a fill colour behind it, so this draws both.
## Tint the frame per button state with `frame_modulate`.
##
## The inside can also be a tiled picture (`fill_texture`), e.g. a stone or brick tile from the world tileset,
## drawn over the flat fill and under the frame.

## The 9-slice frame image (transparent in the middle).
@export var frame_texture: Texture2D:
	set(value):
		frame_texture = value
		_sync_frame()
## Size in source pixels of the non-stretching corners/edges of the 9-slice.
@export_range(0.0, 256.0, 1.0, "suffix:px") var slice_margin: float = 24.0:
	set(value):
		slice_margin = value
		_sync_frame()
## How the four edge pieces fill their length. Tile repeats the art at its native
## size (no stretching, the last tile may be clipped); Tile Fit repeats it but
## scales the tiles slightly so they end evenly.
@export_enum("Stretch", "Tile", "Tile Fit") var edge_mode: int = 1:
	set(value):
		edge_mode = value
		_sync_frame()
## Flat colour drawn behind the frame, over the whole rect.
@export var fill_color: Color = Color(0.18, 0.18, 0.18, 1.0):
	set(value):
		fill_color = value
		emit_changed()
## Multiplied into the frame texture (white = unchanged).
@export var frame_modulate: Color = Color.WHITE:
	set(value):
		frame_modulate = value
		_sync_frame()
## Size of the frame art compared to its source pixels (1 = native, 0.5 = half size: thinner corners and edges). For small
## buttons. The content margins don't follow it; set those to fit.
@export_range(0.25, 1.0, 0.05) var frame_scale: float = 1.0:
	set(value):
		frame_scale = value
		emit_changed()

@export_group("Tiled Fill")
## A picture repeated over the whole inside (on top of `fill_color`, under the frame). Empty = just the flat colour.
@export var fill_texture: Texture2D:
	set(value):
		fill_texture = value
		emit_changed()
## Which part of `fill_texture` is repeated, in source pixels (e.g. one 32x32 tile out of a tileset image).
## An empty rect uses the whole texture.
@export var fill_region := Rect2():
	set(value):
		fill_region = value
		emit_changed()
## Multiplied into the tiled picture (white = unchanged). Darken it to make a state look pressed / disabled.
@export var fill_tint: Color = Color.WHITE:
	set(value):
		fill_tint = value
		emit_changed()
## Size of each tile compared to the source picture. Whole numbers keep pixel art crisp.
@export_range(0.25, 8.0, 0.25) var fill_scale := 1.0:
	set(value):
		fill_scale = value
		emit_changed()

var _frame := StyleBoxTexture.new()


func _sync_frame() -> void:
	_frame.texture = frame_texture
	_frame.set_texture_margin_all(slice_margin)
	_frame.modulate_color = frame_modulate
	_frame.axis_stretch_horizontal = edge_mode as StyleBoxTexture.AxisStretchMode
	_frame.axis_stretch_vertical = edge_mode as StyleBoxTexture.AxisStretchMode
	_frame.draw_center = false
	emit_changed()


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	RenderingServer.canvas_item_add_rect(to_canvas_item, rect, fill_color)
	if fill_texture != null:
		_draw_tiles(to_canvas_item, rect)
	if frame_texture != null:
		if is_equal_approx(frame_scale, 1.0):
			_frame.draw(to_canvas_item, rect)
		else:
			# Draw into a rect `frame_scale` times bigger and shrink it back, so the corners shrink with it.
			RenderingServer.canvas_item_add_set_transform(to_canvas_item,
					Transform2D().scaled(Vector2(frame_scale, frame_scale)))
			_frame.draw(to_canvas_item, Rect2(rect.position / frame_scale, rect.size / frame_scale))
			RenderingServer.canvas_item_add_set_transform(to_canvas_item, Transform2D.IDENTITY)


# Repeats the chosen part of the fill texture over the rect, starting at its top-left corner. (A texture's own
# tiling can't be used for one piece of a bigger image, so every tile is drawn separately, and the ones at the
# right and bottom edges are cut short instead of running past the rect.)
func _draw_tiles(to_canvas_item: RID, rect: Rect2) -> void:
	var source := fill_region if fill_region.has_area() else Rect2(Vector2.ZERO, fill_texture.get_size())
	var step := source.size * fill_scale
	if step.x < 1.0 or step.y < 1.0:
		return
	var texture := fill_texture.get_rid()
	var y := 0.0
	while y < rect.size.y:
		var h := minf(step.y, rect.size.y - y)
		var x := 0.0
		while x < rect.size.x:
			var w := minf(step.x, rect.size.x - x)
			var part := Rect2(source.position, Vector2(w, h) / fill_scale)
			RenderingServer.canvas_item_add_texture_rect_region(
				to_canvas_item, Rect2(rect.position + Vector2(x, y), Vector2(w, h)), texture, part, fill_tint)
			x += step.x
		y += step.y
