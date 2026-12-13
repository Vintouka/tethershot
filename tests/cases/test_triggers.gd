extends "res://tests/test_case.gd"
## Unit tests for the trigger system: TriggerUtil and LogicTrigger (the AND / OR / XOR gates that puzzle
## mechanisms are wired through).


func suite_name() -> String:
	return "Trigger logic (TriggerUtil, LogicTrigger)"


# Builds `count` stub triggers, all inactive, and adds them to the test scene
func _stubs(count: int) -> Array[Node]:
	var list: Array[Node] = []
	for i in count:
		list.append(spawn(StubTrigger.new()))
	return list


func _gate(mode: LogicTrigger.GateMode, watched: Array[Node], invert := false) -> LogicTrigger:
	var gate := LogicTrigger.new()
	gate.mode = mode
	gate.invert = invert
	gate.triggers = watched
	spawn(gate)
	return gate


# --- TriggerUtil ----------------------------------------------------------------------------

func test_all_active_with_no_triggers_is_false() -> void:
	var empty: Array = []
	check(not TriggerUtil.all_active(empty), "an empty trigger list must not count as active")


func test_all_active_needs_every_trigger() -> void:
	var list := _stubs(3)
	check(not TriggerUtil.all_active(list), "nothing active yet")
	list[0].set_active(true)
	list[1].set_active(true)
	check(not TriggerUtil.all_active(list), "2 of 3 active is not enough")
	list[2].set_active(true)
	check(TriggerUtil.all_active(list), "3 of 3 active is enough")


func test_all_active_treats_a_freed_trigger_as_inactive() -> void:
	var list := _stubs(2)
	list[0].set_active(true)
	list[1].set_active(true)
	var doomed: Node = list[1]
	doomed.free()
	check(not TriggerUtil.all_active(list), "a freed trigger can never be satisfied")


func test_is_trigger_requires_signal_and_active_property() -> void:
	var good := StubTrigger.new()
	var plain := Node.new()
	track_for_free([good, plain])
	check(TriggerUtil.is_trigger(good), "a node with trigger_changed and active is a trigger")
	check(not TriggerUtil.is_trigger(plain), "a bare node is not a trigger")
	check(not TriggerUtil.is_trigger(null), "null is not a trigger")


func track_for_free(nodes: Array) -> void:
	for n in nodes:
		spawn(n)


# --- LogicTrigger gates -----------------------------------------------------------------------

func test_and_gate_needs_all_inputs() -> void:
	var inputs := _stubs(2)
	var gate := _gate(LogicTrigger.GateMode.AND, inputs)
	check(not gate.active, "AND with 0/2 active is off")
	inputs[0].set_active(true)
	check(not gate.active, "AND with 1/2 active is off")
	inputs[1].set_active(true)
	check(gate.active, "AND with 2/2 active is on")
	inputs[0].set_active(false)
	check(not gate.active, "AND turns off again when an input turns off")


func test_or_gate_needs_one_input() -> void:
	var inputs := _stubs(2)
	var gate := _gate(LogicTrigger.GateMode.OR, inputs)
	check(not gate.active, "OR with nothing active is off")
	inputs[1].set_active(true)
	check(gate.active, "OR with one input active is on")
	inputs[0].set_active(true)
	check(gate.active, "OR with both inputs active is still on")


func test_xor_gate_needs_exactly_one_input() -> void:
	var inputs := _stubs(2)
	var gate := _gate(LogicTrigger.GateMode.XOR, inputs)
	check(not gate.active, "XOR with 0 active is off")
	inputs[0].set_active(true)
	check(gate.active, "XOR with exactly 1 active is on")
	inputs[1].set_active(true)
	check(not gate.active, "XOR with 2 active is off")


func test_invert_turns_and_into_nand() -> void:
	var inputs := _stubs(2)
	var gate := _gate(LogicTrigger.GateMode.AND, inputs, true)
	check(gate.active, "NAND with nothing active is on")
	inputs[0].set_active(true)
	inputs[1].set_active(true)
	check(not gate.active, "NAND with everything active is off")


func test_gate_without_inputs_is_inactive_unless_inverted() -> void:
	var plain := _gate(LogicTrigger.GateMode.AND, [] as Array[Node])
	var inverted := _gate(LogicTrigger.GateMode.OR, [] as Array[Node], true)
	check(not plain.active, "a gate watching nothing is off")
	check(inverted.active, "an inverted gate watching nothing is on")


func test_gate_emits_trigger_changed_only_when_its_result_changes() -> void:
	var inputs := _stubs(2)
	var gate := _gate(LogicTrigger.GateMode.AND, inputs)
	var events: Array = []
	gate.trigger_changed.connect(func(value: bool) -> void: events.append(value))
	inputs[0].set_active(true)      # AND stays false: no event
	inputs[1].set_active(true)      # AND becomes true: one event
	inputs[1].set_active(false)     # AND becomes false: one event
	check_eq(events, [true, false], "the gate announces each change of its result, and nothing else")


func test_gates_can_be_nested() -> void:
	# (A AND B) OR C
	var inputs := _stubs(3)
	var both: Array[Node] = [inputs[0], inputs[1]]
	var inner := _gate(LogicTrigger.GateMode.AND, both)
	var outer_inputs: Array[Node] = [inner, inputs[2]]
	var outer := _gate(LogicTrigger.GateMode.OR, outer_inputs)
	check(not outer.active, "nothing active: off")
	inputs[0].set_active(true)
	check(not outer.active, "only A active: off")
	inputs[1].set_active(true)
	check(outer.active, "A and B active: on")
	inputs[0].set_active(false)
	inputs[2].set_active(true)
	check(outer.active, "C alone is enough: on")
