extends Node

var previous_positions: Dictionary = {}  # Previous positions of arrows for detecting movement
var pending_arrows: Dictionary = {}       # Arrows waiting before they can cut ropes
const ARROW_DELAY := 0.01                 # Delay before a newly shot arrow can cut a rope


func _ready() -> void:
	process_physics_priority = 200  # Run after arrow and rope physics updates


func _physics_process(_delta: float) -> void:
	var arrows: Array[Arrow] = []
	var ropes: Array[Rope] = []

	_find_objects(get_tree().root, arrows, ropes)  # Find all arrows and ropes in the scene

	var active_ids: Dictionary = {}

	for arrow in arrows:
		if not is_instance_valid(arrow) or not arrow.is_physics_processing():
			continue

		var id := arrow.get_instance_id()
		active_ids[id] = true

		# Start tracking new arrows and apply a short cutting delay
		if not previous_positions.has(id):
			previous_positions[id] = arrow.global_position
			pending_arrows[id] = ARROW_DELAY
			continue

		if pending_arrows.has(id):
			pending_arrows[id] -= _delta

			if pending_arrows[id] > 0.0:
				previous_positions[id] = arrow.global_position
				continue

			pending_arrows.erase(id)
			previous_positions[id] = arrow.global_position
			continue

		# Check the arrow's movement between its previous and current positions
		var from: Vector2 = previous_positions[id]
		var to: Vector2 = arrow.global_position

		for rope in ropes:
			if not is_instance_valid(rope):
				continue
			if rope.is_queued_for_deletion():
				continue   # (already cut this frame)

			# A rope trailing a flying arrow can be cut too, but never by the arrow it is tied to
			# (that arrow's tip sweeps across its own rope right behind it)
			if _is_end_of(arrow, rope):
				continue

			var points := rope._visual

			# Use the rope endpoints if its visual points are unavailable
			if points.size() < 2:
				if not is_instance_valid(rope.node_a):
					continue
				if not is_instance_valid(rope.node_b):
					continue

				points = PackedVector2Array([
					rope.node_a.to_global(rope.offset_a),
					rope.node_b.to_global(rope.offset_b)
				])

			var cut := false

			# Check whether the arrow crosses any segment of the rope
			for i in range(points.size() - 1):
				var intersection = Geometry2D.segment_intersects_segment(
					from,
					to,
					points[i],
					points[i + 1]
				)

				if intersection != null:
					rope.snap(intersection)  # Break the rope where the arrow crosses it
					cut = true
					break

			if cut:
				break

		previous_positions[id] = to  # Save the position for the next physics frame

	# Remove tracking data for arrows that are no longer active
	for id in previous_positions.keys():
		if not active_ids.has(id):
			previous_positions.erase(id)
			pending_arrows.erase(id)


# True if one end of the rope is tied to this arrow (the end is the arrow or its rope anchor)
func _is_end_of(arrow: Arrow, rope: Rope) -> bool:
	for end in [rope.node_a, rope.node_b]:
		if not is_instance_valid(end):
			continue
		if end == arrow or end.get_parent() == arrow:
			return true
	return false


func _find_objects(
	node: Node,
	arrows: Array[Arrow],
	ropes: Array[Rope]
) -> void:
	for child in node.get_children():
		if child is Arrow:
			arrows.append(child)
		elif child is Rope:
			ropes.append(child)

		_find_objects(child, arrows, ropes)  # Search nested nodes for arrows and ropes
