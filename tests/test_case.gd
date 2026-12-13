extends RefCounted
## Base class for Tethershot's in-editor test suites.
##
## A suite is a script in res://tests/cases/ named test_*.gd that extends this file. Every method whose name
## starts with "test_" is one test case. Tests may `await` (e.g. wait_physics) so that real physics, signals and
## timers can be exercised. The suites are discovered and executed by res://tests/test_runner.gd.
##
## Assertions never abort a test: a failed check is recorded and the test carries on, so one run reports every
## problem. A test that finishes without running a single check is reported as a failure (it was probably cut
## short by a script error).

## Node the test may add children to. Set by the runner before each test.
var root: Node

## Number of checks executed by the current test, and the messages of the ones that failed.
var checks := 0
var failures: Array[String] = []

var _spawned: Array[Node] = []


## Human-readable name of the suite (shown in the results).
func suite_name() -> String:
	return "Unnamed suite"


## Called once before the first test of the suite. May await.
func suite_setup() -> void:
	pass


## Called once after the last test of the suite. May await.
func suite_teardown() -> void:
	pass


## Called before / after every single test. May await.
func setup() -> void:
	pass


func teardown() -> void:
	pass


# --- Assertions -------------------------------------------------------------------------

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String) -> void:
	checks += 1
	if actual != expected:
		failures.append("%s (expected %s, got %s)" % [message, str(expected), str(actual)])


func check_near(actual: float, expected: float, tolerance: float, message: String) -> void:
	checks += 1
	if absf(actual - expected) > tolerance:
		failures.append("%s (expected %s +/- %s, got %s)" % [message, str(expected), str(tolerance), str(actual)])


# --- Helpers ------------------------------------------------------------------------------

## Registers a node that the test created and added to the scene itself (for example through Rope.create), so that it is
## removed after the test like everything made with spawn().
func track(node: Node) -> Node:
	_spawned.append(node)
	return node


## Adds `node` to the test scene. It is removed again after the test.
func spawn(node: Node) -> Node:
	root.add_child(node)
	_spawned.append(node)
	return node


## Instantiates a PackedScene from `path` WITHOUT adding it to the tree, so properties can be set before _ready runs.
## Hand the result to spawn() afterwards.
func instance(path: String) -> Node:
	var scene := load(path) as PackedScene
	assert(scene != null, "could not load %s" % path)
	return scene.instantiate()


## Instantiates a PackedScene from `path`, adds it to the test scene (see spawn) and returns it.
func spawn_scene(path: String) -> Node:
	var scene := load(path) as PackedScene
	assert(scene != null, "could not load %s" % path)
	return spawn(scene.instantiate())


## Waits for `count` physics frames.
func wait_physics(count := 1) -> void:
	for i in count:
		await root.get_tree().physics_frame


## Waits for `count` rendered frames.
func wait_frames(count := 1) -> void:
	for i in count:
		await root.get_tree().process_frame


## Waits for `seconds` of game time.
func wait_seconds(seconds: float) -> void:
	await root.get_tree().create_timer(seconds).timeout


## Frees everything created with spawn() / spawn_scene(). Called by the runner after every test.
func free_spawned() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			if node.get_parent() != null:
				node.get_parent().remove_child(node)
			node.free()
	_spawned.clear()


## A static floor (a wide box whose top edge is at `top_y`), added to the test scene.
func make_floor(top_y := 0.0, width := 4000.0) -> StaticBody2D:
	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(width, 40.0)
	shape.shape = rect
	body.add_child(shape)
	body.position = Vector2(0.0, top_y + 20.0)
	spawn(body)
	return body


# --- Test doubles ---------------------------------------------------------------------------

## Anything that can sit in a `triggers` list: a signal and an `active` property (like a Lever or PressurePlate).
class StubTrigger extends Node:
	signal trigger_changed(active: bool)
	var active := false

	func set_active(value: bool) -> void:
		active = value
		trigger_changed.emit(value)


## Something an arrow can "hit": it only needs a `velocity` property (see Lever.hit_by_projectile).
class StubProjectile extends Node2D:
	var velocity := Vector2.ZERO

	func _init(v := Vector2.ZERO) -> void:
		velocity = v
