@tool
class_name PhysicsTileBody
extends RigidBody2D
## Shared base for the grid-sized physics objects: PushableBlock (2x2) and PhysicsPlatform (any tile multiple).
##
## They are RigidBody2Ds on layer 1 like everything else, so:
##   - arrows reparent onto them when they stick (Arrow only needs a Node2D collider), and carry along;
##   - pressure plates count them (PressurePlate presses for any CharacterBody2D / RigidBody2D);
##   - the player pushes them by walking into them (player.gd calls push() on whatever it slides into).
##
## The object's origin is the centre of its footprint, so an odd number of tiles across puts it on a tile centre and an
## even number on a tile corner (see GridSnap). Subclasses say how big they are in `_footprint_tiles()`.

## How far above its editor position the object starts when the game runs (px); see _ready(). Deliberately not a round
## number: the problem is EXACT contact, so a lift of 1.0 would just move it to objects placed exactly 1 px inside.
const START_LIFT := 0.37

enum Substance { STONE, WOOD }   # (not "Material": that is a built-in Godot class, and CanvasItem already has `material`)

## What it is made of: changes the art, the weight, the friction and how fast the player can push it.
@export var substance: Substance = Substance.STONE:
	set(value):
		substance = value
		_refresh()

@export_group("Physics")
## Whether walking into it moves it.
@export var pushable := true
## Whether it presses pressure plates. Switch off for a purely visual block (e.g. one attached to a moving platform):
## plates ignore its hitbox, even when it has been welded onto another body by Attach.
@export var presses_plates := true
## Mass of one tile (a 2x2 block is 4 tiles). Applied when the game starts.
@export var stone_mass_per_tile := 3.0
@export var wood_mass_per_tile := 1.0
## Friction against floors and other objects. Applied when the game starts.
@export_range(0.0, 1.0, 0.05) var stone_friction := 1.0
@export_range(0.0, 1.0, 0.05) var wood_friction := 0.8
## How fast the player can shove it (px/s). The player walks at 300.
@export var stone_push_speed := 90.0
@export var wood_push_speed := 150.0
## How quickly the push gets it up to speed (px/s^2).
@export var push_acceleration := 1500.0

@export_group("Editor")
## Editor only: dragging the node snaps it to the tile grid. Switch off to place it anywhere.
@export var snap_to_grid := true:
	set(value):
		snap_to_grid = value
		_snap()
@export var grid_size := 32.0:
	set(value):
		grid_size = maxf(value, 1.0)
		_refresh()


# How many tiles the object covers (width, height). Subclasses override this.
func _footprint_tiles() -> Vector2i:
	return Vector2i(2, 2)


# Called whenever something that changes the size or the look changed. Subclasses extend it.
func _refresh() -> void:
	if not is_node_ready():
		return
	_update_shape()
	_snap()
	queue_redraw()


func _ready() -> void:
	_update_shape()
	queue_redraw()
	if Engine.is_editor_hint():
		set_notify_transform(true)
		_snap()
		return
	_apply_physics()
	# Grid snapping puts the object exactly flush on whatever it was placed on, with zero overlap. Godot's one-way
	# collision doesn't catch a body that STARTS in exact contact with a one-way surface (it falls straight through),
	# while any gap or overlap works. So the object starts a hair above, falls that distance and lands normally.
	global_position.y -= START_LIFT


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and Engine.is_editor_hint():
		_snap()


func _snap() -> void:
	if Engine.is_editor_hint() and snap_to_grid and is_inside_tree():
		GridSnap.apply(self, _footprint_tiles(), grid_size)


# The collision shape is exactly the footprint. It is a new shape every time, so instances never share one.
# (It lives in a child of the instance, which scenes do not save, so nothing stale ends up in a level.)
func _update_shape() -> void:
	var col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col == null:
		return
	var shape := RectangleShape2D.new()
	shape.size = Vector2(_footprint_tiles()) * grid_size
	col.shape = shape
	col.position = Vector2.ZERO


# Mass and friction come from the substance. Set when the game starts only, so they are never saved into a level.
func _apply_physics() -> void:
	var stone := substance == Substance.STONE
	var tiles := _footprint_tiles()
	mass = maxf(float(tiles.x * tiles.y) * (stone_mass_per_tile if stone else wood_mass_per_tile), 0.01)
	var phys := PhysicsMaterial.new()
	phys.friction = stone_friction if stone else wood_friction
	phys.bounce = 0.0
	physics_material_override = phys


# Arrow.gd calls this on whatever it sticks into. Normally nothing happens, but if other physics objects have been
# welded onto this one (see Attach.weld), their hitboxes are part of this body, so the hit is passed on to whichever
# welded object the arrow's tip is actually inside (e.g. an explosive barrel bolted to a platform).
func hit_by_projectile(arrow) -> void:
	var parts: Array = get_meta(&"welded_parts", [])
	if parts.is_empty() or not is_inside_tree():
		return
	var query := PhysicsPointQueryParameters2D.new()
	query.position = arrow.global_position
	query.collision_mask = collision_layer
	for hit in get_world_2d().direct_space_state.intersect_point(query, 16):
		if hit.collider != self:
			continue
		var shape_node := shape_owner_get_owner(shape_find_owner(hit.shape))
		for part in parts:
			if is_instance_valid(part.body) and part.shapes.has(shape_node) and part.body.has_method(&"hit_by_projectile"):
				part.body.hit_by_projectile(arrow)
				return


# The player calls this every physics frame while it is walking into the object. `direction` is the way it walks (-1 / +1).
# The object accelerates to its push speed, never faster, and is never slowed down by the push.
func push(direction: float, delta: float) -> void:
	if not pushable or is_zero_approx(direction):
		return
	var sign_dir := signf(direction)
	var speed := stone_push_speed if substance == Substance.STONE else wood_push_speed
	var step := push_acceleration * delta
	var dv := clampf(sign_dir * speed - linear_velocity.x, -step, step)
	if dv * sign_dir <= 0.0:
		return   # already moving at least that fast in that direction
	apply_central_impulse(Vector2(dv * mass, 0.0))
