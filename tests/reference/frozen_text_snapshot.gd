extends RefCounted
class_name FrozenTextSnapshot

var labels: Array = []
var owners: Array = []
var canvas_width: int = PixelScreen.WIDTH

func _init(labels: Array, owners: Array) -> void:
	self.labels = labels
	self.owners = owners
	canvas_width = owners.size() / PixelScreen.HEIGHT
