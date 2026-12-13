extends RefCounted
class_name RomTextDiagnostic

var dialogue_id: int = 0
var token: String = ""
var reason: String = ""

func to_text() -> String:
	return "Dialogue " + ("%03X" % dialogue_id) + " " + token + ": " + reason

func _to_string() -> String:
	return to_text()
