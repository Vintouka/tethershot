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

@export_group("Physics")
## For attached objects that are RigidBody2Ds themselves (an explosive barrel, a crate): fuse them to the host so the two
## act as ONE rigid object. Without this, a physics object riding on a physics host is still simulated separately, and
## Attach has to turn off collisions between the two, so the host can fall straight through it.
## Has no effect on non-physics objects (levers, shooters...) or when the host isn't a physics body.
@export var weld := true

@export_group("Editor")
## Draws a dashed line from the attached object to its host in the editor.
@export var show_link := true:
	set(value):
		show_link = value
		queue_redraw()

var _last_host_pos := Vector2.INF
var _last_own_pos := Vector2.INF
var _weld_body: RigidBody2D = null           # the welded object (kept in place by _physics_process)
var _weld_host_body: PhysicsBody2D = null    # the body it is welded to
var _weld_offset := Transform2D.IDENTITY     # where the object sits relative to that body


func _ready() -> void:
	set_physics_process(false)   # only turned on by a weld (see _physics_process)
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

	# A physics object (barrel, crate...) can't just ride along as a child: a RigidBody2D inside another RigidBody2D is
	# still simulated on its own. Welding fuses its hitbox into the host's body so they act as one object.
	if weld and thing is RigidBody2D and thing != host_body:
		_weld(thing as RigidBody2D, host_body)
		return

	for body in _bodies_in(thing):
		body.add_collision_exception_with(host_body)
		host_body.add_collision_exception_with(body)


# Fuses `body` (a RigidBody2D) onto `host_body`:
#   - its collision shapes are copied into the host's body, so the host's physics (falling, tipping, landing, being
#     blocked by walls, pressing plates) includes the attached object's shape;
#   - the object itself is frozen so it just follows the host (it keeps drawing itself and keeps its scripts, so a
#     barrel can still explode), and no longer collides on its own;
#   - arrows that hit the copied shapes are passed on to the object (see PhysicsTileBody.hit_by_projectile);
#   - when the object is removed (e.g. the barrel explodes) the copied shapes go with it.
func _weld(body: RigidBody2D, host_body: PhysicsBody2D) -> void:
	body.linear_velocity = Vector2.ZERO
	body.angular_velocity = 0.0
	body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0

	var copies: Array[CollisionShape2D] = []
	for child in body.get_children():
		var original := child as CollisionShape2D
		if original == null or original.shape == null:
			continue
		var copy := CollisionShape2D.new()
		copy.name = "Welded" + body.name
		copy.shape = original.shape
		copy.disabled = original.disabled
		copy.one_way_collision = original.one_way_collision
		copy.one_way_collision_margin = original.one_way_collision_margin
		host_body.add_child(copy)
		copy.global_transform = original.global_transform
		copies.append(copy)

	var parts: Array = host_body.get_meta(&"welded_parts", [])
	parts.append({"body": body, "shapes": copies})
	host_body.set_meta(&"welded_parts", parts)
	body.tree_exiting.connect(_release_weld.bind(copies))

	# A frozen RigidBody2D does NOT follow its parent by itself (the physics server keeps writing its own transform back
	# to the node), so every physics frame the object is put back where it belongs relative to the host's body.
	_weld_body = body
	_weld_host_body = host_body
	_weld_offset = host_body.global_transform.affine_inverse() * body.global_transform
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_weld_body) or not is_instance_valid(_weld_host_body):
		set_physics_process(false)
		return
	_weld_body.global_transform = _weld_host_body.global_transform * _weld_offset


func _release_weld(copies: Array[CollisionShape2D]) -> void:
	for copy in copies:
		if is_instance_valid(copy):
			copy.queue_free()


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
