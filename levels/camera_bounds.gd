@tool
extends TileMapLayer

var _selection


func _ready():
	add_to_group("level_bounds")

	if Engine.is_editor_hint():
		_connect_editor_selection()
	else:
		visible = false   # hidden in-game; the painted cells still count for the camera


func _connect_editor_selection():
	if not Engine.has_singleton("EditorInterface"):
		return
	_selection = Engine.get_singleton("EditorInterface").get_selection()
	_selection.selection_changed.connect(_refresh_editor_visibility)
	_refresh_editor_visibility()


# Visible in the editor only while this node is selected
func _refresh_editor_visibility():
	var selected: Array = _selection.get_selected_nodes()
	RenderingServer.canvas_item_set_visible(get_canvas_item(), selected.has(self))


func _exit_tree():
	if _selection != null and _selection.selection_changed.is_connected(_refresh_editor_visibility):
		_selection.selection_changed.disconnect(_refresh_editor_visibility)
