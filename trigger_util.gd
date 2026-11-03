class_name TriggerUtil
extends RefCounted
## Shared helpers for anything that listens to triggers (ArrowShooter, Door, LogicTrigger).
##
## A trigger is any node with a `trigger_changed(active: bool)` signal and an `active` property:
## ArrowTarget, Lever, PressurePlate and LogicTrigger all qualify. (LevelGoal does the same job with its own copy.)


static func is_trigger(t: Node) -> bool:
	return t != null and is_instance_valid(t) and t.has_signal(&"trigger_changed") and "active" in t


# Connects `callback` (taking one bool) to the trigger's trigger_changed signal. Warns about nodes that aren't triggers.
static func watch(t: Node, callback: Callable, owner_node: Node) -> void:
	if not is_trigger(t):
		push_warning("%s: %s is not a trigger (needs a 'trigger_changed' signal and an 'active' property)." % [owner_node.name, t])
		return
	if not t.is_connected(&"trigger_changed", callback):
		t.connect(&"trigger_changed", callback)


# True only if every trigger in the list is active. An empty slot or a freed trigger can never be satisfied.
# An empty list is NOT active (so a shooter or door with no triggers just sits in its start state).
static func all_active(list: Array) -> bool:
	if list.is_empty():
		return false
	for t in list:
		if not is_instance_valid(t) or not t.get(&"active"):
			return false
	return true
