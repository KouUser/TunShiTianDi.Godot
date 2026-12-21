extends SceneTree
## 每个自检脚本独立运行并自行输出结果，断言失败后继续检查剩余用例。

var _fails := 0


func _ok(cond: bool, label: String) -> void:
	if cond:
		print("  ok  ", label)
	else:
		_fails += 1
		printerr("  FAIL ", label)
