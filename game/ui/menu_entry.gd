extends RefCounted
class_name MenuEntry

var menu_label: String = ""
var selected: Callable = Callable()

func _init(label: String, selected: Callable = Callable()) -> void:
	menu_label = label
	self.selected = selected
