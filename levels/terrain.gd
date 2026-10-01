@tool
extends TileMapLayer

enum PatternType { HORIZONTAL, VERTICAL, BOX }

@export var source_id := 0
@export var random_seed := 1337   # Seed for fixed pseudo-randomization of BOX tiles
@export var auto_fix := true     # Fix automatically as you paint

@export_group("Darkness Gradient Settings")
@export var max_depth := 3       # Depth at which tiles reach maximum darkness
@export var darkest := 0.15      # Brightness at max depth (1.0 = no darkening, 0.0 = pitch black)

@export var fix_now := false:
	set(value):
		fix_now = false
		if value and is_inside_tree():
			_fix()
		call_deferred(&"notify_property_list_changed")

var _is_fixing := false
var depth := {}                  # Dictionary[Vector2i, int] storing distance from edge

# Registered tile patterns on your atlas
const PATTERNS = [
	# 4x4 Square Pattern: (2, 1) to (5, 4) — Fixed deterministic random fill
	{ "start": Vector2i(2, 2), "size": Vector2i(4, 4), "type": PatternType.BOX },
	
	# Horizontal Row 0: (2, 0) to (5, 0) — Segment-relative alignment
	{ "start": Vector2i(2, 1), "length": 4, "type": PatternType.HORIZONTAL },
	
	# Horizontal Row 5: (2, 5) to (5, 5) — Segment-relative alignment
	{ "start": Vector2i(2, 6), "length": 4, "type": PatternType.HORIZONTAL },
	
	# Vertical Column 1: (1, 1) to (1, 4) — Segment-relative alignment
	{ "start": Vector2i(1, 2), "length": 4, "type": PatternType.VERTICAL },
	
	# Vertical Column 6: (6, 1) to (6, 4) — Segment-relative alignment
	{ "start": Vector2i(6, 2), "length": 4, "type": PatternType.VERTICAL },
]


func _ready() -> void:
	recompute_depths()


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		var ur = _get_undo_redo()
		if ur and not ur.history_changed.is_connected(_on_history_changed):
			ur.history_changed.connect(_on_history_changed)


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		var ur = _get_undo_redo()
		if ur and ur.history_changed.is_connected(_on_history_changed):
			ur.history_changed.disconnect(_on_history_changed)


func _get_undo_redo() -> Object:
	if Engine.has_singleton(&"EditorInterface"):
		var ei = Engine.get_singleton(&"EditorInterface")
		if ei and ei.has_method(&"get_editor_undo_redo"):
			return ei.get_editor_undo_redo()
	return null


func _on_history_changed() -> void:
	if auto_fix and not _is_fixing:
		call_deferred(&"_fix")


func _belongs_to_pattern(cell: Vector2i, p: Dictionary) -> bool:
	if get_cell_source_id(cell) != source_id:
		return false
	var a = get_cell_atlas_coords(cell)
	
	if p.type == PatternType.BOX:
		return a.x >= p.start.x and a.x < p.start.x + p.size.x and a.y >= p.start.y and a.y < p.start.y + p.size.y
	elif p.type == PatternType.HORIZONTAL:
		return a.y == p.start.y and a.x >= p.start.x and a.x < p.start.x + p.length
	elif p.type == PatternType.VERTICAL:
		return a.x == p.start.x and a.y >= p.start.y and a.y < p.start.y + p.length
	return false


func _get_correct_atlas_coords(cell: Vector2i, atlas_coords: Vector2i) -> Vector2i:
	for p in PATTERNS:
		if not _belongs_to_pattern(cell, p):
			continue

		if p.type == PatternType.BOX:
			# Hashes (cell_x, cell_y, random_seed) so tile selection is random but 100% deterministic
			var total_tiles = p.size.x * p.size.y
			var cell_hash = posmod(hash(Vector3i(cell.x, cell.y, random_seed)), total_tiles)
			var col = cell_hash % p.size.x
			var row = int(cell_hash / p.size.x)
			return Vector2i(p.start.x + col, p.start.y + row)

		elif p.type == PatternType.HORIZONTAL:
			var start_x = cell.x
			while _belongs_to_pattern(Vector2i(start_x - 1, cell.y), p):
				start_x -= 1
			var col = posmod(cell.x - start_x, p.length)
			return Vector2i(p.start.x + col, p.start.y)

		elif p.type == PatternType.VERTICAL:
			var start_y = cell.y
			while _belongs_to_pattern(Vector2i(cell.x, start_y - 1), p):
				start_y -= 1
			var row = posmod(cell.y - start_y, p.length)
			return Vector2i(p.start.x, p.start.y + row)

	return atlas_coords


func _fix() -> void:
	if _is_fixing:
		return
	_is_fixing = true

	var used = get_used_cells()

	for cell in used:
		if get_cell_source_id(cell) != source_id:
			continue

		var current_coords = get_cell_atlas_coords(cell)
		var correct_coords = _get_correct_atlas_coords(cell, current_coords)

		if current_coords != correct_coords:
			set_cell(cell, source_id, correct_coords)

	_is_fixing = false
	
	# Recalculate tile depths and refresh modulations
	recompute_depths()


# --- TILEMAP DATA RUNTIME MODULATION ---

func recompute_depths() -> void:
	depth.clear()
	var queue: Array[Vector2i] = []

	# 1. Edge tiles: solid tiles adjacent to empty air or different tile types get depth 0
	for c in get_used_cells():
		if get_cell_source_id(c) != source_id:
			continue
			
		for n in get_surrounding_cells(c):
			if get_cell_source_id(n) != source_id:
				depth[c] = 0
				queue.append(c)
				break

	# 2. Breadth-First Search (BFS) inward from edges
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		for n in get_surrounding_cells(c):
			if get_cell_source_id(n) == source_id and not depth.has(n):
				depth[n] = depth[c] + 1
				queue.append(n)

	# 3. Notify Godot to execute runtime modulation queries
	notify_runtime_tile_data_update()


func _use_tile_data_runtime_update(coords: Vector2i) -> bool:
	return depth.has(coords)


func _tile_data_runtime_update(coords: Vector2i, tile_data: TileData) -> void:
	var t := clampf(depth[coords] / float(max_depth), 0.0, 1.0)
	var b := lerpf(1.0, darkest, t)
	tile_data.modulate = Color(b, b, b)
