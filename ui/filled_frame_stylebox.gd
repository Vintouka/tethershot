@tool
class_name FilledFrameStyleBox
extends StyleBox
## A button/panel style made of a flat fill with a 9-slice frame texture drawn on top.
## Used because the frame art (textboxT.png) has a transparent middle: a plain
## StyleBoxTexture can't draw a fill colour behind it, so this draws both.
## Tint the frame per button state with `frame_modulate`.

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
	if frame_texture != null:
		_frame.draw(to_canvas_item, rect)
