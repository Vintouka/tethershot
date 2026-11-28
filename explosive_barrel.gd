@tool
class_name ExplosiveBarrel
extends PhysicsTileBody
## An explosive barrel: a 2x2 tile physics object (it falls, slides, can be pushed, presses plates) that blows up when
## an arrow hits it.
##
## The explosion, in a circle of `blast_radius` around the barrel:
##   - destroys every WOODEN box and platform (any PhysicsTileBody made of wood: PushableBlock and PhysicsPlatform),
##     together with anything stuck in them (arrows ride along as children, so they go too);
##   - cuts every rope that passes through the circle, at the point closest to the barrel;
##   - sets off every other barrel in range, a moment later (`chain_delay`), so barrels go off in a chain;
##   - kills the player if they are in range (`kills_player`);
##   - leaves STONE blocks and platforms alone.
## The range is a plain circle: walls do not shield anything from it.
##
## Art: barrel.png, drawn at exactly 2x2 tiles (64x64 px) around the node's origin, like the blocks. Its hitbox is
## smaller than the art: 1/8 tile short on the left and the top, 1/4 tile short on the right, and flush with the bottom
## (at 32 px tiles: 4 px, 4 px, 8 px, 0 px), so the hitbox is 52x60 px and sits 2 px left of and 2 px below the
## art's centre. (These are fractions of `grid_size`, so they follow it.)
##
## How it is set off:
##   - an arrow: Arrow calls hit_by_projectile() on whatever it sticks into;
##   - another barrel's explosion (above);
##   - a hard impact: the barrel hitting a surface, or something hitting it, hard enough. That is measured as the total
##     contact impulse (mass x speed change) in one physics step, compared with `impact_threshold`. Resting on the
##     floor, or with a block sitting on top, is far below it. For a 4 kg barrel at the default threshold, landing at
##     about 600 px/s (a fall of roughly 6 tiles) sets it off.
## Code can call explode() directly.

const TEXTURE := preload("res://image_assets/barrel.png")
const TILES := Vector2i(2, 2)

# Hitbox insets, in tiles
const INSET_LEFT := 1.0 / 8.0
const INSET_TOP := 1.0 / 8.0
const INSET_RIGHT := 1.0 / 4.0

@export_group("Explosion")
## How far the explosion reaches, from the centre of the barrel (px). 160 px is 5 tiles.
@export_range(32.0, 640.0, 1.0, "suffix:px") var blast_radius := 160.0
## Whether the player dies if they are inside the blast.
@export var kills_player := true
## How long after this barrel goes off the other barrels in range follow (seconds).
@export_range(0.0, 1.0, 0.01, "suffix:s") var chain_delay := 0.12

@export_group("Impact")
## How hard a knock sets it off: the total contact impulse in one physics step (mass x speed change). 0 = impacts never
## set it off. About 65 is what resting on the floor gives, about 260 with a stone block on top.
@export_range(0.0, 10000.0, 10.0) var impact_threshold := 2400.0

# Impacts are ignored for this long after the level starts, so objects that settle into place don't set it off
const ARM_DELAY_MSEC := 300

# A welded barrel compares its speed with the last this-many physics steps (see _physics_process)
const IMPACT_WINDOW := 3

var _exploded := false
var _armed_at_msec := 0
var _welded_host: RigidBody2D = null          # the body this barrel is welded onto, once Attach has done it
var _velocity_history: Array[PackedVector2Array] = []   # that body's recent point velocities (see _host_point_velocities)


func _ready() -> void:
	super()
	if Engine.is_editor_hint():
		return
	# Contact reports are what let it feel impacts (see _integrate_forces)
	contact_monitor = true
	max_contacts_reported = 8
	_armed_at_msec = Time.get_ticks_msec() + ARM_DELAY_MSEC


func _footprint_tiles() -> Vector2i:
	return TILES


# The art is the full 2x2 tiles, centred on the node
func _draw() -> void:
	var size := Vector2(TILES) * grid_size
	draw_texture_rect(TEXTURE, Rect2(-size * 0.5, size), false)


# The hitbox is the footprint minus the insets on the left, top and right (see the header)
func _update_shape() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		return
	var full := Vector2(TILES) * grid_size
	var top_left := -full * 0.5 + Vector2(INSET_LEFT, INSET_TOP) * grid_size
	var bottom_right := full * 0.5 - Vector2(INSET_RIGHT * grid_size, 0.0)
	var shape := RectangleShape2D.new()
	shape.size = bottom_right - top_left
	col.shape = shape
	col.position = (top_left + bottom_right) * 0.5


# --- Setting it off ----------------------------------------------------------------

# Arrow.gd calls this on whatever it hits
func hit_by_projectile(_arrow) -> void:
	explode()


# Impacts: add up the impulse of every contact this step (a box landing flat touches in two places)
func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _exploded or Engine.is_editor_hint() or impact_threshold <= 0.0:
		return
	if Time.get_ticks_msec() < _armed_at_msec:
		return
	var total := 0.0
	for i in state.get_contact_count():
		total += state.get_contact_impulse(i).length()
	if total >= impact_threshold:
		explode.call_deferred()   # (not now: this runs inside the physics step, where the world can't be queried)


# A barrel welded onto a platform (see Attach) is frozen with no collision of its own, so _integrate_forces above never
# sees anything. The hits happen to the host body that carries its hitbox instead, so the impact is measured there.
#
# It is NOT just the host's linear speed change: the barrel is the lower half of the assembly, so when it hits something
# first, much of the impulse goes into spinning the whole thing and the centre of mass barely slows down (that is how a
# hard hit on the barrel used to go unnoticed while the same hit on the platform set it off). So the speed change is
# measured at three points that move differently when the assembly spins: the body's centre of mass, its origin, and the
# barrel's own hitbox. The biggest change counts, times the barrel's mass: the same "mass x speed change" the free
# barrel uses, so `impact_threshold` means the same thing in both cases.
#
# It is compared against the last few physics steps rather than just the previous one, because a hit that the solver
# spreads over two or three steps would otherwise never look hard enough in any single one.
func _physics_process(_delta: float) -> void:
	if _exploded or Engine.is_editor_hint() or impact_threshold <= 0.0 or not freeze:
		_welded_host = null
		return
	var host := get_parent() as RigidBody2D
	if host == null:
		_welded_host = null
		return
	if host != _welded_host:
		# First frame with this host: start listening to its contacts
		_welded_host = host
		host.contact_monitor = true
		host.max_contacts_reported = maxi(host.max_contacts_reported, 8)
		_velocity_history.clear()
	var now := _host_point_velocities(host)
	var impact := 0.0
	for old: PackedVector2Array in _velocity_history:
		for i in now.size():
			impact = maxf(impact, (now[i] - old[i]).length())
	_velocity_history.append(now)
	if _velocity_history.size() > IMPACT_WINDOW:
		_velocity_history.pop_front()
	if Time.get_ticks_msec() < _armed_at_msec:
		return
	if host.get_colliding_bodies().is_empty():
		return   # speed changes in mid-air (gravity, rope tension) are not impacts
	if impact * mass >= impact_threshold:
		explode.call_deferred()


# Velocity of the host's centre of mass, of its origin, and of the barrel's hitbox (these differ when it spins)
func _host_point_velocities(host: RigidBody2D) -> PackedVector2Array:
	var out := PackedVector2Array([host.linear_velocity])
	var state := PhysicsServer2D.body_get_direct_state(host.get_rid())
	for point in [host.global_position, _blast_center()]:
		var rel: Vector2 = point - host.global_position
		if state != null:
			out.append(state.get_velocity_at_local_position(rel))
		else:
			out.append(host.linear_velocity + host.angular_velocity * Vector2(-rel.y, rel.x))
	return out


func explode() -> void:
	if _exploded or Engine.is_editor_hint():
		return
	_exploded = true

	var center := _blast_center()
	Sfx.play(&"barrel_explode", center)   # plays from the manager, so it isn't cut off when this barrel is freed below
	var victim := _destroy_wood(center)
	_cut_ropes(center)
	_spawn_flash(center)
	hide()
	queue_free()

	# The player dies LAST: die() reloads the scene, which takes this barrel out of the tree, and the steps above
	# need get_tree() (ropes, chain reactions, the flash)
	if victim != null and is_instance_valid(victim):
		victim.die()


# The middle of the hitbox, which is where the barrel really is
func _blast_center() -> Vector2:
	var col := get_node_or_null("CollisionShape2D") as Node2D
	return col.global_position if col != null else global_position


# --- Wood ----------------------------------------------------------------------------

# Anything solid that the circle touches and that is a wooden box or platform is removed. (Stone, barrels, the
# player and the level's terrain are not PhysicsTileBodies of wood, so they are left alone.)
func _destroy_wood(center: Vector2) -> Node:
	var victim: Node = null   # the player, if the blast caught them (killed by explode() once everything else is done)
	var circle := CircleShape2D.new()
	circle.radius = blast_radius
	var exclude: Array[RID] = [get_rid()]
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, center)
	query.collision_mask = 0xFFFFFFFF
	query.exclude = exclude

	var seen := {}
	for hit in get_world_2d().direct_space_state.intersect_shape(query, 64):
		var body := hit.collider as Node
		if body == null or seen.has(body):
			continue
		seen[body] = true
		if body is ExplosiveBarrel:
			_set_off_later(body as ExplosiveBarrel)
		elif body.is_in_group(&"player"):
			if kills_player and body.has_method(&"die"):
				victim = body
		elif _is_breakable(body):
			body.queue_free()
	return victim


# Another barrel in range goes off after a short delay (the connection goes away by itself if it is freed first)
func _set_off_later(other: ExplosiveBarrel) -> void:
	if other._exploded:
		return
	get_tree().create_timer(chain_delay).timeout.connect(other.explode)


func _is_breakable(body: Node) -> bool:
	if not (body is PhysicsTileBody) or body is ExplosiveBarrel:
		return false
	return (body as PhysicsTileBody).substance == Substance.WOOD


# --- Ropes -----------------------------------------------------------------------------

# Every rope with any part of its drawn path inside the circle is cut at the point of it that is closest to the barrel
func _cut_ropes(center: Vector2) -> void:
	for node in get_tree().get_nodes_in_group(&"ropes"):
		var rope := node as Rope
		if rope == null or rope.is_queued_for_deletion():
			continue

		# The rope as drawn, same as Torch and RopeCutter use (or just a line between its ends if it hasn't started yet)
		var points: PackedVector2Array = rope._visual
		if points.size() < 2:
			if not is_instance_valid(rope.node_a) or not is_instance_valid(rope.node_b):
				continue
			points = PackedVector2Array([rope.node_a.to_global(rope.offset_a), rope.node_b.to_global(rope.offset_b)])

		var cut_at: Variant = _closest_point_within(points, center, blast_radius)
		if cut_at != null:
			rope.snap(cut_at)


# The point of the polyline that is closest to `center`, if it is within `radius`; otherwise null
static func _closest_point_within(points: PackedVector2Array, center: Vector2, radius: float) -> Variant:
	var best: Variant = null
	var best_dist := radius
	for i in points.size() - 1:
		var p := Geometry2D.get_closest_point_to_segment(center, points[i], points[i + 1])
		var d := p.distance_to(center)
		if d <= best_dist:
			best_dist = d
			best = p
	return best


# --- Look ----------------------------------------------------------------------------------

# The barrel is about to be freed, so the flash is put in the level next to it
func _spawn_flash(center: Vector2) -> void:
	# A barrel welded onto a platform (see Attach) rides as a child of it, and the blast usually destroys that platform
	# (taking its children along). So the flash goes under the first ancestor that is not a physics body, and is
	# top_level so that body's movement/rotation doesn't affect where it is drawn.
	var host: Node = get_parent()
	while host is PhysicsBody2D and host.get_parent() != null:
		host = host.get_parent()
	if host == null:
		return
	var flash := BlastFlash.new()
	flash.radius = blast_radius
	flash.z_index = 20
	flash.top_level = true
	host.add_child(flash)
	flash.global_position = center


# A quick expanding ball of fire that shows how far the explosion reaches, then removes itself
class BlastFlash extends Node2D:
	var radius := 160.0
	var duration := 0.35
	var _age := 0.0

	func _process(delta: float) -> void:
		_age += delta
		if _age >= duration:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		var t := clampf(_age / duration, 0.0, 1.0)
		var r := radius * (1.0 - pow(1.0 - t, 3.0))   # fast at first, then slows down
		var fade := 1.0 - t
		draw_circle(Vector2.ZERO, r, Color(1.0, 0.5, 0.12, 0.55 * fade))
		draw_circle(Vector2.ZERO, r * 0.6, Color(1.0, 0.9, 0.5, 0.7 * fade))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(1.0, 0.8, 0.3, fade), 3.0, true)
