@tool
class_name TextBillboard
extends Control
## A framed sign / billboard that sits in a level and shows text.
##
## It uses the same frame as the GUI panels and buttons (FilledFrameStyleBox with textboxT.png), but the frame art is
## drawn smaller (`border_scale`) so it suits the world rather than the screen. By default it is a dark gray panel with
## a gray frame (the same tints the GUI uses for its gray buttons).
## It is still a 9-slice with tiled edges, so it can be any size: drag the handles in the 2D editor, or set `size`.
##
## It does NOT snap to the grid and has no collision or input: the mouse and keyboard focus pass straight through it.
## It is a Control only so the editor gives it resize handles; in the level it just draws, like any other node.
##
## Layout:
##   * The top-left corner is the node's position (like any Control).
##   * The text is wrapped to the inside of the frame, with `padding` between the frame and the text.
##   * In the editor, a red outline appears when the text does not fit; make the billboard bigger or the font smaller.
##     (The outline is never drawn in the game.)

## The frame art, in source pixels, that does not stretch: the same value the GUI panels use (24).
const FRAME_SLICE := 24.0
const FRAME_TEXTURE := preload("res://image_assets/textboxT.png")

## The words on the sign. Newlines start a new line; long lines wrap to the width.
@export_multiline var text := "Text":
	set(value):
		text = value
		queue_redraw()
## How big the frame art is drawn, compared to the GUI (1.0 = the same size as on the screen UI).
## The minimum size of the billboard follows this, so the corners never overlap.
@export_range(0.1, 1.0, 0.05) var border_scale := 0.5:
	set(value):
		border_scale = value
		update_minimum_size()
		queue_redraw()
## Space between the inside of the frame and the text, in world pixels.
@export var padding := Vector2(6, 4):
	set(value):
		padding = value
		queue_redraw()
## Text size in pixels.
@export_range(4, 128, 1, "suffix:px") var font_size := 16:
	set(value):
		font_size = value
		queue_redraw()
## Leave empty to use the project's default font.
@export var font: Font:
	set(value):
		font = value
		queue_redraw()
@export var text_color := Color(0.93, 0.94, 0.98, 1.0):
	set(value):
		text_color = value
		queue_redraw()
@export var h_align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER:
	set(value):
		h_align = value
		queue_redraw()
@export_enum("Top", "Center", "Bottom") var v_align := 1:
	set(value):
		v_align = value
		queue_redraw()
@export_group("Frame colours")
## The flat colour behind the text (dark gray).
@export var fill_color := Color(0.13, 0.13, 0.14, 1.0):
	set(value):
		fill_color = value
		queue_redraw()
## Tint multiplied into the frame art (gray).
@export var frame_color := Color(0.55, 0.55, 0.55, 1.0):
	set(value):
		frame_color = value
		queue_redraw()

var _style: FilledFrameStyleBox


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # a sign must never eat clicks
	focus_mode = Control.FOCUS_NONE


func _get_minimum_size() -> Vector2:
	# Two frame corners side by side: any smaller and the corners would overlap
	return Vector2.ONE * FRAME_SLICE * border_scale * 2.0


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	_draw_frame(rect)
	_draw_text(rect)


func _draw_frame(rect: Rect2) -> void:
	if _style == null:
		_style = FilledFrameStyleBox.new()
		_style.frame_texture = FRAME_TEXTURE
		_style.slice_margin = FRAME_SLICE
	_style.fill_color = fill_color
	_style.frame_modulate = frame_color
	# Draw the style box in a smaller coordinate space: the frame art (and its tiles) shrink, while the rect passed
	# in is enlarged by the same factor so that the frame still fills exactly `rect`.
	draw_set_transform(rect.position, 0.0, Vector2.ONE * border_scale)
	_style.draw(get_canvas_item(), Rect2(Vector2.ZERO, rect.size / border_scale))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_text(rect: Rect2) -> void:
	var inset := Vector2.ONE * FRAME_SLICE * border_scale + padding
	var inner := rect.size - inset * 2.0
	if inner.x < 1.0 or inner.y < 1.0 or text.is_empty():
		return
	var the_font: Font = font if font != null else get_theme_default_font()
	var paragraph := TextParagraph.new()
	paragraph.width = inner.x
	paragraph.alignment = h_align
	paragraph.add_string(text, the_font, font_size)
	var text_height := paragraph.get_size().y
	var y := inset.y
	match v_align:
		1:
			y += (inner.y - text_height) * 0.5
		2:
			y += inner.y - text_height
	paragraph.draw(get_canvas_item(), Vector2(inset.x, y), text_color)
	if Engine.is_editor_hint() and text_height > inner.y + 0.5:
		draw_rect(rect, Color(1.0, 0.3, 0.3, 0.9), false, 2.0)
