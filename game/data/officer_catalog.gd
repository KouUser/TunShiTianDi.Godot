class_name OfficerCatalog
extends Resource

## 按编号匹配，编辑器中移动条目不会改变战役、招募或存档里的身份。
@export var profiles: Array[OfficerProfile] = []


## 先验证整表，再替换数据库，避免缺项时混用两套数值。
func instantiate_profiles(reference: Array[OfficerProfile]) -> Array[OfficerProfile]:
	if profiles.size() != reference.size():
		return []
	var by_id := {}
	for profile in profiles:
		if profile == null or by_id.has(profile.id):
			return []
		by_id[profile.id] = profile
	var result: Array[OfficerProfile] = []
	for source in reference:
		if not by_id.has(source.id):
			return []
		var profile := by_id[source.id].duplicate(true) as OfficerProfile
		profile.original_name = source.original_name
		profile.offset = source.offset
		profile.raw = source.raw.duplicate()
		result.append(profile)
	return result
