extends Node
## Autoload "UIFocusVisibility": the keyboard/gamepad selection outline (the focus stylebox)
## is only shown while you are navigating with navigation inputs.
##
## - Any mouse click hides the outline (focus is released, but remembered).
## - The next navigation input (arrows / WASD / d-pad / Tab) shows it again, on the control that
##   was last selected. That first press only reveals the outline; it doesn't also move it.
## - Scripts that call grab_focus() while the outline is hidden (e.g. a menu opening right after
##   a mouse click) don't make it appear either.

## Inputs that count as "moving the selection". move_* (WASD) is bound to these in GameManager.
const NAV_ACTIONS: Array[StringName] = [
	&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev",
]

var _outline_visible := false
var _last_focus: Variant = null  # last Control that had focus; may be freed after a scene change
var _release_queued := false
var _mouse_held := false  # a mouse button is currently down


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # must keep working while the pause menu has the tree paused
	get_viewport().gui_focus_changed.connect(_on_gui_focus_changed)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		# Left/right/middle clicks only; scrolling the wheel shouldn't hide anything.
		if mouse_event.button_index <= MOUSE_BUTTON_MIDDLE:
			_mouse_held = mouse_event.pressed
			if mouse_event.pressed:
				_outline_visible = false
			_queue_release()
		return
	if _outline_visible or not _is_nav_event(event):
		return

	var viewport := get_viewport()
	if viewport.gui_get_focus_owner() != null:
		# Something is still focused (a release is pending); just let it navigate normally.
		_outline_visible = true
		return
	var target := _find_reveal_target()
	if target == null:
		return  # no menu on screen (e.g. WASD while playing): nothing to reveal
	_outline_visible = true
	target.grab_focus()
	viewport.set_input_as_handled()  # reveal only; don't also move the selection


func _is_nav_event(event: InputEvent) -> bool:
	for action in NAV_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false


func _on_gui_focus_changed(control: Control) -> void:
	_last_focus = control
	if not _outline_visible:
		_queue_release()


## Waits until the mouse button is up and the click has been fully handled. Releasing focus
## mid-click would cancel the button press (BaseButton drops a press when it loses focus), and
## the clicked control only receives focus after our _input has already run.
func _queue_release() -> void:
	if _release_queued:
		return
	_release_queued = true
	await get_tree().process_frame
	while _mouse_held:
		await get_tree().process_frame
	_release_queued = false
	if _outline_visible:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or focus is LineEdit or focus is TextEdit:
		return  # never take focus away from a text field the player is typing in
	_last_focus = focus
	focus.release_focus()


func _find_reveal_target() -> Control:
	if _is_focusable(_last_focus):
		return _last_focus as Control
	return _find_first_focusable(get_tree().root)


func _find_first_focusable(node: Node) -> Control:
	if node is CanvasItem and not (node as CanvasItem).visible:
		return null
	if _is_focusable(node):
		return node as Control
	for child in node.get_children():
		var found := _find_first_focusable(child)
		if found != null:
			return found
	return null


func _is_focusable(candidate: Variant) -> bool:
	if not is_instance_valid(candidate) or not candidate is Control:
		return false
	var control := candidate as Control
	if control.focus_mode != Control.FOCUS_ALL or not control.is_visible_in_tree():
		return false
	return not (control is BaseButton and (control as BaseButton).disabled)
