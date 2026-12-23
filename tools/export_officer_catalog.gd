extends SceneTree

## 从已校正姓名与基础能力的参考数据导出新表。只写 build，避免覆盖编辑器里的改动。
func _initialize() -> void:
	var db: RomDatabase = RomDatabase.load_data()
	if db == null:
		quit(1)
		return
	var catalog := OfficerCatalog.new()
	for profile in db.data.characters:
		profile.resource_name = "%03d  %s" % [profile.id, profile.name]
		profile.resource_scene_unique_id = "officer_%03d" % profile.id
		catalog.profiles.append(profile)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	var error := ResourceSaver.save(catalog, "res://build/officers.tres")
	print("Officer profiles: ", catalog.profiles.size(), "  ", error_string(error))
	quit(0 if error == OK else 1)
