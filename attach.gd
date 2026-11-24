@tool
class_name Attach
extends Node2D
## Makes the object this node sits under ride along with another object.
##
## Add an Attach as a CHILD of anything (arrow shooter, lever, pressure plate, spike strip, torch, a crate...), then drag the
## thing it should ride on (a platform on a Track, a loose PhysicsPlatform, a pushable block...) into `host`.
##
## In the editor nothing is moved or re-parented: the object stays exactly where you placed it (and keeps its grid
## snapping), with a dashed line drawn to its host. When the level starts, the object is re-parented under the host
## without moving, so from then on it follows the host exactly: it is carried by a Track, and it falls, tips and tumbles
## with a loose physics object. Ropes, arrows and other things tied to or stuck in the attached object come along too.
##
## If the attached object is a physics body (an ArrowShooter is a StaticBody2D, for example) it is also told not to collide
## with the host's body. Otherwise an object placed against or inside a loose host would shove it around.
##
## (Dragging an object onto the host in the Scene dock re-parents it in the editor and works too, but then grid snapping
## becomes relative to the host. Use this when you would rather keep placing it on the level grid.)

## The object to ride on. Anything that moves: a platform, a crate, even another attached object.
@export var host: Node2D:
	set(value):
		host = value
		queue_redraw()
		update_configuration_warnings()

@export_group("Editor")
## Draws a dashed line from the attached object to its host in the editor.
@export var show_link := true:
	set(value):
		show_link = value
		queue_redraw()

var _last_host_pos := Vector2.INF
var _last_own_pos := Vector2.INF


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(true)
		queue_redraw()
		return
	set_process(false)
	_attach.call_deferred()   # (not mid-setup: the level and the host are still running their own _ready)


# Game start: re-parent the object under the host (keeping where it is) and stop it colliding with the host's body
func _attach() -> void:
	var thing := get_parent() as Node2D
	if thing == null or not is_instance_valid(host) or not host.is_inside_tree():
		push_warning("Attach '%s': needs a host and a Node2D parent." % name)
		return
	if thing == host or thing.is_ancestor_of(host):
		push_warning("Attach '%s': an object can't ride on itself or on something it carries." % name)
		return
	if not host.is_ancestor_of(thing):
		thing.reparent(host, true)

	var host_body := _body_of(host)
	if host_body == null:
		return
	for body in _bodies_in(thing):
		body.add_collision_exception_with(host_body)
		host_body.add_collision_exception_with(body)


# The physics body `n` is, or the closest one above it
static func _body_of(n: Node) -> PhysicsBody2D:
	while n != null:
		if n is PhysicsBody2D:
			return n as PhysicsBody2D
		n = n.get_parent()
	return null


# `n` and everything below it that is a physics body
static func _bodies_in(n: Node) -> Array[PhysicsBody2D]:
	var found: Array[PhysicsBody2D] = []
	if n is PhysicsBody2D:
		found.append(n as PhysicsBody2D)
	for child in n.get_children():
		found.append_array(_bodies_in(child))
	return found


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not (get_parent() is Node2D):
		warnings.append("Put this under the object that should ride along (it has to be a Node2D).")
	if host == null:
		warnings.append("Pick the object to ride on in 'host'.")
	return warnings


# --- Editor: the dashed link to the host ----------------------------------------------

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	var host_pos := host.global_position if is_instance_valid(host) else Vector2.INF
	if host_pos != _last_host_pos or global_position != _last_own_pos:
		_last_host_pos = host_pos
		_last_own_pos = global_position
		queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint() or not show_link or not is_instance_valid(host) or not host.is_inside_tree():
		return
	var colour := Color(0.4, 0.9, 1.0, 0.9)
	var end := to_local(host.global_position)
	var length := end.length()
	if length < 1.0:
		return
	var dir := end / length
	var d := 0.0
	while d < length:
		draw_line(dir * d, dir * minf(d + 8.0, length), colour, 2.0)
		d += 14.0
	draw_circle(end, 5.0, colour)
	draw_circle(Vector2.ZERO, 3.0, colour)
