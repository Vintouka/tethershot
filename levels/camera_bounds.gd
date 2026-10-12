@tool
extends TileMapLayer

var _selection


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		_connect_editor_selection()


func _ready() -> void:
	add_to_group("level_bounds")

	if not Engine.is_editor_hint():
		visible = false # hidden in-game; the painted cells still count for the camera


func _connect_editor_selection() -> void:
	if not Engine.has_singleton("EditorInterface"):
		return
	_selection = Engine.get_singleton("EditorInterface").get_selection()
	if not _selection.selection_changed.is_connected(_refresh_editor_visibility):
		_selection.selection_changed.connect(_refresh_editor_visibility)
	_refresh_editor_visibility()


# Visible in the editor only while this node is selected
func _refresh_editor_visibility() -> void:
	if _selection == null or not is_inside_tree():
		return
	var selected: Array = _selection.get_selected_nodes()
	RenderingServer.canvas_item_set_visible(get_canvas_item(), selected.has(self))


func _exit_tree() -> void:
	if (
		_selection != null
		and _selection.selection_changed.is_connected(_refresh_editor_visibility)
	):
		_selection.selection_changed.disconnect(_refresh_editor_visibility)
