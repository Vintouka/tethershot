class_name LevelStatsView
extends VBoxContainer
## A level's stats: how long it took, arrows shot, rope arrows shot and ropes cut.
## Shared by the level end menu (COLUMN: a list on the side of the menu) and level select (ROW: a strip under the
## title). The heading says which level the numbers belong to.
##
## show_stats(heading, stats) takes the dictionary LevelStats.get_stats() / SaveData.get_stats() produce:
##   {"time": seconds, "arrows": n, "rope_arrows": n, "ropes_cut": n}
## show_message(heading, message) is for when there is nothing to show (not completed yet, ...).
## Everything is built in code from FIELDS, so a stat is added or renamed in one place.

enum Layout { COLUMN, ROW }

const HEADING_COLOR := Color(0.96, 0.72, 0.25)   # the gold of the menu titles
const DIM_COLOR := Color(0.62, 0.65, 0.75)

## [key in the stats dictionary, label shown to the player]
const FIELDS := [
	["time", "Time"],
	["arrows", "Arrows Shot"],
	["rope_arrows", "Rope Arrows Shot"],
	["ropes_cut", "Ropes Cut"],
]

@export var layout := Layout.COLUMN
@export var heading_font_size := 32
## Font size of the stat names (the small text above each number in the ROW layout)
@export var label_font_size := 24
## Font size of the numbers
@export var value_font_size := 24

var _heading: Label
var _message: Label
var _fields: Control             # the names and numbers (hidden while a message is showing)
var _value_labels := {}          # key in FIELDS -> the Label that shows its number


func _ready() -> void:
	_build()


## "1:05.37" - minutes, seconds and hundredths.
static func format_time(seconds: float) -> String:
	var hundredths := int(round(maxf(seconds, 0.0) * 100.0))
	@warning_ignore("integer_division")
	return "%d:%02d.%02d" % [hundredths / 6000, (hundredths / 100) % 60, hundredths % 100]


## `highlight` is the key of one stat to show in gold (level select: the category the record is for); "" = none.
func show_stats(heading: String, stats: Dictionary, highlight := "") -> void:
	_build()
	_heading.text = heading
	_heading.visible = heading != ""   # an empty heading hides the line (the end menu's title already names the level)
	_message.hide()
	_fields.show()
	for field in FIELDS:
		var key: String = field[0]
		var value: Variant = stats.get(key, 0)
		# (a saved game hands numbers back as floats, hence the int())
		_value_labels[key].text = format_time(float(value)) if key == "time" else str(int(value))
		if key == highlight:
			_value_labels[key].add_theme_color_override(&"font_color", HEADING_COLOR)
		else:
			_value_labels[key].remove_theme_color_override(&"font_color")


## Puts `node` directly under the heading, above the numbers (or the message). Level select uses it for its category buttons.
func insert_below_heading(node: Control) -> void:
	_build()
	add_child(node)
	move_child(node, _heading.get_index() + 1)


func show_message(heading: String, message: String) -> void:
	_build()
	_heading.text = heading
	_heading.show()
	_message.text = message
	_message.show()
	_fields.hide()


func _build() -> void:
	if _heading != null:
		return
	var row_layout := layout == Layout.ROW
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 4 if row_layout else 14)

	_heading = _make_label("", heading_font_size, HEADING_COLOR)
	add_child(_heading)
	_message = _make_label("", label_font_size, DIM_COLOR)
	_message.hide()
	add_child(_message)

	if row_layout:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override(&"separation", 48)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for field in FIELDS:
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override(&"separation", 0)
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(_make_label(field[1], label_font_size, DIM_COLOR))
			var value := _make_label("-", value_font_size)
			cell.add_child(value)
			_value_labels[field[0]] = value
			row.add_child(cell)
		_fields = row
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override(&"h_separation", 28)
		grid.add_theme_constant_override(&"v_separation", 10)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for field in FIELDS:
			var name_label := _make_label(field[1], label_font_size, DIM_COLOR, HORIZONTAL_ALIGNMENT_LEFT)
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(name_label)
			var value := _make_label("-", value_font_size, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
			grid.add_child(value)
			_value_labels[field[0]] = value
		_fields = grid
	add_child(_fields)


func _make_label(text: String, font_size: int, color := Color.WHITE,
		alignment := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = alignment
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", font_size)
	if color != Color.WHITE:   # white = leave it to the theme's label colour
		label.add_theme_color_override(&"font_color", color)
	return label
