@tool
class_name LogicTrigger
extends Node2D
## An invisible logic gate for triggers. It watches other triggers and is itself a trigger (it has
## `trigger_changed(active)` and `active`), so it can go anywhere a trigger can: LevelGoal.triggers,
## ArrowShooter.triggers, Door.triggers, or another LogicTrigger (nest them for bigger expressions,
## e.g. (A AND B) OR C).
##
## It does not snap to the grid and it is invisible in the game. In the editor it draws a small marker, its mode,
## and a line to every trigger it watches, so you can see how a puzzle is wired.
##
## Modes (the optional `invert` flips the result, which gives NAND / NOR / XNOR):
##   AND : every watched trigger is active
##   OR  : at least one watched trigger is active
##   XOR : exactly one watched trigger is active (with two triggers this is the classic XOR)
##
## A gate with nothing to watch is inactive (`invert` makes it active).
## `active` is worked out live from the watched triggers, so it is correct whenever something reads it.

signal trigger_changed(active: bool)

enum GateMode { AND, OR, XOR }

## The triggers this gate watches: levers, pressure plates, arrow targets, other LogicTriggers...
@export var triggers: Array[Node] = []:
	set(value):
		triggers = value
		if is_node_ready() and not Engine.is_editor_hint():
			_watch_all()
## How the watched triggers are combined.
@export var mode: GateMode = GateMode.AND
## Flips the result (AND -> NAND, OR -> NOR, XOR -> XNOR). With one trigger and AND/OR it is a plain NOT.
@export var invert := false


# True while the combination of the watched triggers is true
var active: bool:
	get:
		return _evaluate()

var _last := false
var _evaluating := false   # guards against two gates watching each other forever


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(true)   # redraws the editor markers
		return
	set_process(false)
	_watch_all()
	_last = _evaluate()
	_refresh.call_deferred()   # something we watch may still have been setting itself up


func _process(_delta: float) -> void:
	queue_redraw()


func _watch_all() -> void:
	for t in triggers:
		TriggerUtil.watch(t, _on_source_changed, self)


func _on_source_changed(_active: bool) -> void:
	_refresh()


func _refresh() -> void:
	var now := _evaluate()
	if now == _last:
		return
	_last = now
	trigger_changed.emit(now)


func _evaluate() -> bool:
	if _evaluating:
		return false   # a loop of gates: break it here
	_evaluating = true
	var total := 0
	var count := 0
	for t in triggers:
		total += 1
		# An empty slot or a freed trigger counts as inactive (so an AND with one can never be satisfied)
		if is_instance_valid(t) and t.get(&"active"):
			count += 1
	_evaluating = false

	var result := false
	match mode:
		GateMode.AND:
			result = total > 0 and count == total
		GateMode.OR:
			result = count > 0
		GateMode.XOR:
			result = count == 1
	return result != invert


# --- Editor markers ------------------------------------------------------------

func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var colour := Color(0.35, 0.85, 1.0)
	for t in triggers:
		if t is Node2D and is_instance_valid(t):
			draw_line(Vector2.ZERO, to_local((t as Node2D).global_position), Color(colour, 0.5), 1.0)
	var diamond := PackedVector2Array([Vector2(0, -9), Vector2(9, 0), Vector2(0, 9), Vector2(-9, 0)])
	draw_colored_polygon(diamond, Color(colour, 0.35))
	diamond.append(diamond[0])
	draw_polyline(diamond, colour, 1.5)
	var mode_names: Array[String] = ["AND", "OR", "XOR"]
	var label: String = mode_names[mode]
	if invert:
		label = "NOT " + label
	var font := ThemeDB.fallback_font
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, Vector2(-label_width * 0.5, 24), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, colour)
