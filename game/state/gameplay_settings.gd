## 野外设置写入 user://GameplaySettings.json，所有存档共用。
class_name GameplaySettings
extends RefCounted


const REWARD_MULTIPLIERS: Array = [1, 0, 2, 4, 8]


class SettingsData extends RefCounted:
	var instant_dialogue: bool = false
	var skip_random_encounters: bool = false
	var no_food_consumption: bool = false
	var walk_through_walls: bool = false
	var pixel_font: bool = true
	var actor_outline: bool = true
	var fc_bgm: bool = true
	var experience_multiplier: int = 1
	var gold_multiplier: int = 1

	## JsonUtility.ToJson(data) 的字段顺序。
	func to_dict() -> Dictionary:
		return {"instantDialogue": instant_dialogue,
			"skipRandomEncounters": skip_random_encounters,
			"noFoodConsumption": no_food_consumption,
			"walkThroughWalls": walk_through_walls,
			"pixelFont": pixel_font,
			"actorOutline": actor_outline,
			"fcBgm": fc_bgm,
			"experienceMultiplier": experience_multiplier,
			"goldMultiplier": gold_multiplier}

	## JsonUtility.FromJsonOverwrite(text, data)：只覆盖出现的 key。
	## （内部类看不到外部类的静态函数，跨类调用用全局 class_name 限定。）
	func overwrite(d: Dictionary) -> void:
		if d.has("instantDialogue"):
			instant_dialogue = GameplaySettings._flag(d["instantDialogue"])
		if d.has("skipRandomEncounters"):
			skip_random_encounters = GameplaySettings._flag(d["skipRandomEncounters"])
		if d.has("noFoodConsumption"):
			no_food_consumption = GameplaySettings._flag(d["noFoodConsumption"])
		if d.has("walkThroughWalls"):
			walk_through_walls = GameplaySettings._flag(d["walkThroughWalls"])
		if d.has("pixelFont"):
			pixel_font = GameplaySettings._flag(d["pixelFont"])
		if d.has("actorOutline"):
			actor_outline = GameplaySettings._flag(d["actorOutline"])
		if d.has("fcBgm"):
			fc_bgm = GameplaySettings._flag(d["fcBgm"])
		if d.has("experienceMultiplier"):
			experience_multiplier = int(d["experienceMultiplier"])
		if d.has("goldMultiplier"):
			gold_multiplier = int(d["goldMultiplier"])


static var settings = null


## 测试用独立文件，避免切换开关时覆盖玩家设置。
static var settings_path := "user://GameplaySettings.json"


## 源: static SettingsData Current => settings ??= Load()。
static func _current():
	if settings == null:
		settings = _load()
	return settings


## 源: internal static bool SkipRandomEncounters { get; }（#else 分支）。
static func skip_random_encounters() -> bool:
	return bool(_current().skip_random_encounters)


static func no_food_consumption() -> bool:
	return _current().no_food_consumption


static func walk_through_walls() -> bool:
	return _current().walk_through_walls


static func instant_dialogue() -> bool:
	return _current().instant_dialogue


static func pixel_font() -> bool:
	return _current().pixel_font


static func actor_outline() -> bool:
	return _current().actor_outline


static func fc_bgm() -> bool:
	return _current().fc_bgm


## 源: internal static int ExperienceMultiplier { get; }（#else 分支）。
static func experience_multiplier() -> int:
	return int(_current().experience_multiplier)


## 源: internal static int GoldMultiplier { get; }。
static func gold_multiplier() -> int:
	return int(_current().gold_multiplier)


## 源: internal static void SetSkipRandomEncounters(bool skip)。
static func set_skip_random_encounters(skip: bool) -> void:
	_update_settings(func(data): data.skip_random_encounters = skip)


static func set_no_food_consumption(enabled: bool) -> void:
	_update_settings(func(data): data.no_food_consumption = enabled)


static func set_walk_through_walls(enabled: bool) -> void:
	_update_settings(func(data): data.walk_through_walls = enabled)


static func set_instant_dialogue(enabled: bool) -> void:
	_update_settings(func(data): data.instant_dialogue = enabled)


static func set_pixel_font(enabled: bool) -> void:
	_update_settings(func(data): data.pixel_font = enabled)


static func set_actor_outline(enabled: bool) -> void:
	_update_settings(func(data): data.actor_outline = enabled)


static func set_fc_bgm(enabled: bool) -> void:
	_update_settings(func(data): data.fc_bgm = enabled)


## 源: internal static void SetExperienceMultiplier(int multiplier)。
static func set_experience_multiplier(multiplier: int) -> void:
	_update_settings(func(data): data.experience_multiplier = _valid_multiplier(multiplier))


## 源: internal static void SetGoldMultiplier(int multiplier)。
static func set_gold_multiplier(multiplier: int) -> void:
	_update_settings(func(data): data.gold_multiplier = _valid_multiplier(multiplier))


## 源: static int ValidMultiplier(int multiplier)。
static func _valid_multiplier(multiplier: int) -> int:
	return multiplier if REWARD_MULTIPLIERS.find(multiplier) >= 0 else 1


## 源: static SettingsData Load()。
static func _load():
	var data := SettingsData.new()
	var path := settings_path
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_warning("Could not read gameplay settings: "
				+ error_string(FileAccess.get_open_error()))
			return SettingsData.new()
		var text := file.get_as_text()
		var failed := file.get_error()
		file = null
		if failed != OK:
			push_warning("Could not read gameplay settings: " + error_string(failed))
			return SettingsData.new()
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			data.overwrite(parsed)
	data.experience_multiplier = _valid_multiplier(data.experience_multiplier)
	data.gold_multiplier = _valid_multiplier(data.gold_multiplier)
	return data


## 源: static void UpdateSettings(Action<SettingsData> update)。
static func _update_settings(update: Callable) -> void:
	var data = _load()
	update.call(data)
	settings = data
	var path := settings_path
	var temporary := path + "." + _new_guid_n() + ".tmp"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var reason := ""
	if not _write_all_text(temporary, JSON.stringify(data.to_dict())):
		reason = "Could not write " + temporary
	elif FileAccess.file_exists(path):
		if not _replace(temporary, path, ""):
			reason = "Could not replace " + path
	elif not _move(temporary, path):
		reason = "Could not move " + temporary
	if not reason.is_empty():
		push_warning("Could not save gameplay settings: " + reason)
		_remove(temporary)


## 源: internal static int BoostedReward(int baseReward, int multiplier, int current, int cap)。
## 配置好的奖励按游戏24-bit 上限实际上账的数额报告。
static func boosted_reward(base_reward: int, multiplier: int, current: int, cap: int) -> int:
	var remaining: int = maxi(0, cap - maxi(0, current))
	return mini(remaining, maxi(0, base_reward) * multiplier)



static func _write_all_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text) # UTF-8 无 BOM == JsonUtility 写出的字节流
	var failed := file.get_error() != OK
	file = null
	return not failed


static func _move(source: String, destination: String) -> bool:
	return DirAccess.rename_absolute(source, destination) == OK


static func _remove(path: String) -> bool:
	return DirAccess.remove_absolute(path) == OK


static func _replace(temporary: String, path: String, backup: String) -> bool:
	if not FileAccess.file_exists(path):
		return _move(temporary, path)
	if not backup.is_empty() and FileAccess.file_exists(backup) and not _remove(backup):
		return false
	if backup.is_empty():
		if not _remove(path):
			return false
	elif not _move(path, backup):
		return false
	return _move(temporary, path)


static func _new_guid_n() -> String:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(16).hex_encode()


static func _flag(value) -> bool:
	if value is bool:
		return value
	if value is String:
		return value.to_lower() == "true" or value.to_lower() == "yes"
	if value == null:
		return false
	return int(value) != 0
