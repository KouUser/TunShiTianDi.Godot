extends RefCounted
class_name FieldOrderState

enum FieldOrderPhase { CHOOSING, AWAITING_ACKNOWLEDGEMENT, CLOSED_UNCHANGED, CLOSED_CHANGED }

var _remaining: Array = []
var _selected: Array = []
var _removed_indices: Array = []

var phase: int = FieldOrderPhase.CHOOSING
var cursor: int = 0

var remaining: Array:
	get:
		return _remaining
var selected: Array:
	get:
		return _selected

func _init(original_order: Array) -> void:
	if original_order == null or original_order.size() < 1 or original_order.size() > 7:
		push_error("ArgumentException: Order must contain one to seven entries.")
		return
	for entry in original_order:
		if entry < 0 or entry > 6 or _remaining.has(entry):
			push_error("ArgumentException: Order entries must be unique physical slots 0..6.")
			_remaining.clear()
			return
		_remaining.append(entry)
	phase = FieldOrderPhase.CHOOSING

func move(vertical: int) -> void:
	if phase != FieldOrderPhase.CHOOSING or vertical == 0:
		return
	cursor = (cursor + (1 if vertical > 0 else -1) + _remaining.size()) % _remaining.size()

func confirm() -> void:
	if phase == FieldOrderPhase.AWAITING_ACKNOWLEDGEMENT:
		phase = FieldOrderPhase.CLOSED_CHANGED
		return
	if phase != FieldOrderPhase.CHOOSING:
		return
	_selected.append(_remaining[cursor])
	_removed_indices.append(cursor)
	_remaining.remove_at(cursor)
	cursor = 0
	if _remaining.size() == 0:
		phase = FieldOrderPhase.AWAITING_ACKNOWLEDGEMENT

func back() -> void:
	if phase == FieldOrderPhase.AWAITING_ACKNOWLEDGEMENT:
		phase = FieldOrderPhase.CLOSED_CHANGED
		return
	if phase != FieldOrderPhase.CHOOSING:
		return
	if _selected.size() == 0:
		phase = FieldOrderPhase.CLOSED_UNCHANGED
		return
	var last: int = _selected.size() - 1
	_remaining.insert(_removed_indices[last], _selected[last])
	_selected.remove_at(last)
	_removed_indices.remove_at(last)
	cursor = 0
