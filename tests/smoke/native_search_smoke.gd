# tests/smoke/native_search_smoke.gd
# 运行：Godot --headless --path <proj> -s res://tests/smoke/native_search_smoke.gd
#       （可选 `-- --native-output <dir>`，缺省 user://SearchVerification）
#
# 起手式：scripts/runtime/shop_selfcheck.gd（SceneTree + 真实 app add_child）。
# 真实 GameApplication 上树跑真实 60Hz 回路；被测搜索流=scripts/runtime/
# game_search.gd 真身，金样例=assets/resources/Verification/
# search_flow_fixtures.json（14 例，源 CPU 采样）。**不写用户存档**：存档往返
#
# 1. MonoBehaviour+IEnumerator → SceneTree：`Start`→`_initialize`，
#    `yield return null`→`await process_frame`，`Application.Quit`→`quit`；
#    每例 try/catch（`name+" exception"`）→ 本驱动 `_Throw()`（push_error +
# 2. `Resources.Load<TextAsset>("Verification/search_flow_fixtures")` +
#    `JsonUtility.FromJson<Source>` → `res://assets/resources/Verification/
#    search_flow_fixtures.json` + JSON.parse_string + 逐字段 int() 收口
# 3. `Pack(int[])` 的 `unchecked((int)(uint)…<<24)` → 32 位有符号回绕
#    （GDScript int 为 64 位，须手工 & 0xFFFFFFFF 后判符号扩展）。
#    GameApplication.gd 尚无该转发，装配轮统一）。
#    IsWorld/DialogueCurrent/Confirm/Select/UseFixtureState/
#    ValidationPressMappedButton）属主=总冒烟驱动批（runtime/native_smoke_driver.gd
#    PressMappedButton/UseFixtureState/Select 改直调 NativeSmokeDriver 同名面**
#    本地。
#    app.validationDialogueButtons 未声明、game_luo_gate.SampleFieldButtons 每帧
#    软错截断，直写 heldDialogueButtons/freshDialogueButtons 是唯一生效面（假绿）。
#    字段声明后 SampleFieldButtons 完整执行，两字段每帧在 Update L288（所有消费
#    点之前）由采样重算 → 驱动直写被清零 → 全例卡死对话002（04:40 实测 49 红，
#    game_luo_gate.gd L111-112）写 validationDialogueButtons 覆盖位，由本体
#    NativeSmokeDriver 模块态驱动，game_luo_gate L61-63 钩子在常规 Update 内消费。
#    原名直调 + PixelScreen.CopyTopLeftPixels 像素面兜底落盘（像素唯一真源）。
# 9. `string.Join(",",…)` → 手工拼接；`ToString("X3")` → `"%03X" % id`。
extends SceneTree

const GameStateScript := preload("res://game/state/game_state.gd")
const CHEST := preload("res://game/world/chest_map_rules.gd")
const SAVE := preload("res://game/state/save_store.gd")
const SEARCH := preload("res://game/world/game_search.gd")

const FIELD_TALK_PHASE_CLOSING: int = 4               # game_field_talk.gd enum（源序）
const FIELD_TALK_PHASE_NONE: int = 0
const WATCHDOG_SECONDS: float = 900.0

const SCOPE: String = "Actual Windows Player Search via contextual J on actionable tiles and direct transaction entry for unchanged source no-result cases. Dialogue/yes-no/owner/item callbacks are compared with 14 unchanged source CPU flows. Fixtures inject currency RNG at D6C2. PNGs are software-reference frames."

const FIXTURE_PATH: String = "res://assets/resources/Verification/search_flow_fixtures.json"

var app: Node = null
var output: String = ""
var report: Dictionary = {"passed": false, "scope": SCOPE, "checks": []}
var _finished: bool = false
var _case_name: String = ""
var _case_aborted: bool = false


func _initialize() -> void:
	_start_watchdog()
	var args: Array = OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var at: int = args.find("--native-output")
	output = String(args[at + 1]) if at >= 0 and at + 1 < args.size() \
		else "user://SearchVerification"
	DirAccess.make_dir_recursive_absolute(output)
	app = load("res://game/main/main.tscn").instantiate()
	root.add_child(app)
	for frame in 30:
		await process_frame
	var source: Dictionary = _load_source()
	check_result(app.is_ready and String(app.database.translation_sha256)
			== String(source.get("sourceSha256", "")), "Search uses the requested Chinese ROM",
		"runtime " + str(app.database.translation_sha256) + " fixture " \
				+ str(source.get("sourceSha256", "")))
	for raw_case in (source.get("cases", []) as Array):
		await _run_case(raw_case)
	report.passed = (report.checks as Array).size() > 0 and _all_checks_passed()
	_write_text(_join(output, "search-smoke.json"), JSON.stringify(report, "\t"))
	print("Native Search fixtures finished: " + str(report.passed))
	_finish()


func _start_watchdog() -> void:
	await create_timer(WATCHDOG_SECONDS).timeout
	if not _finished:
		check_result(false, _case_name + " exception",
			"driver terminated mid-fixture (watchdog after %ds)" % int(WATCHDOG_SECONDS))
		report.passed = false
		_write_text(_join(output, "search-smoke.json"), JSON.stringify(report, "\t"))
		_finish()


func _finish() -> void:
	_finished = true
	var fails := 0
	for check in (report.checks as Array):
		if not check.passed:
			fails += 1
	print("── native_search_smoke: checks=", (report.checks as Array).size(),
			" fails=", fails, " ──")
	if fails == 0:
		print("SMOKE SD-B OK")
	else:
		print("SMOKE SD-B PARTIAL ", fails)
	quit(0 if report.passed else 1)


func _all_checks_passed() -> bool:
	for check in (report.checks as Array):
		if not check.passed:
			return false
	return true


func check_result(passed: bool, check_name: String, detail: String = "") -> bool:
	(report.checks as Array).append({"name": check_name, "detail": detail, "passed": passed})
	if not passed:
		printerr("Native Search failed: " + check_name + " " + detail)
	return passed


func _throw(message: String) -> void:
	push_error(message)
	if not _case_aborted:
		check_result(false, _case_name + " exception", message)
		_case_aborted = true



func validation_is_world() -> bool:
	return app.mode == ScreenMode.WORLD


func validation_is_menu() -> bool:
	return app.mode == ScreenMode.MENU or (app.mode == ScreenMode.BATTLE \
		and app.battle_controller != null and app.battle_controller.is_command)


func validation_is_dialogue() -> bool:
	return app.mode == ScreenMode.DIALOGUE \
		or (app.mode == ScreenMode.WAITING and app.field_talk_phase != FIELD_TALK_PHASE_NONE) \
		or (app.mode == ScreenMode.TRANSITION and app.field_talk_phase == FIELD_TALK_PHASE_CLOSING) \
		or (app.mode == ScreenMode.BATTLE and app.battle_controller != null \
			and app.battle_controller.is_message)


func validation_dialogue_current() -> String:
	return "" if app.dialogue == null else String(app.dialogue.current)


func validation_use_fixture_state(fixture) -> bool:
	if not NativeSmokeDriver.validation_use_fixture_state(app, fixture):
		_throw("Fixture replacement requires a settled field.")
		return false
	return true


## NativeSmokeDriver 模块 static 态（按 app 实例分桶），经 game_luo_gate.gd
func validation_confirm() -> void:
	NativeSmokeDriver.validation_confirm(app)


func validation_select(index: int) -> bool:
	if not NativeSmokeDriver.validation_select(app, index):
		_throw("No selectable native menu entry " + str(index))
		return false
	return true


## 覆盖位，held/fresh 由 game_luo_gate.SampleFieldButtons 本体复算；驱动不再
func validation_press_mapped_button(button: int) -> void:
	await NativeSmokeDriver.validation_press_mapped_button(app, button)


# ─── 产物/工具 ───

func _join(base: String, leaf: String) -> String:
	return base + "/" + leaf


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("写入失败: " + path)
		return
	file.store_string(text)
	file.close()


func capture_frame(path: String) -> void:
	var before: int = FileAccess.get_modified_time(path)
	await app.capture_frame_async(path)
	if FileAccess.get_modified_time(path) != before:
		return
	_write_pixels(path)


## 无图形设备的测试只生成参考图。窗口模式的截图由真实视口提供。
func _write_pixels(path: String) -> void:
	var frame := CanvasReference.of(app).render(app)
	var buffer: Array = frame.copy_top_left_pixels()
	var canvas_width: int = frame.canvas_width
	if buffer.size() < canvas_width * PixelScreen.HEIGHT:
		return
	var image := Image.create(canvas_width, PixelScreen.HEIGHT, false, Image.FORMAT_RGBA8)
	for y in PixelScreen.HEIGHT:
		for x in canvas_width:
			var c: Color = buffer[y * canvas_width + x]
			image.set_pixel(x, y, c)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	image.save_png(path)


func _load_source() -> Dictionary:
	if not FileAccess.file_exists(FIXTURE_PATH):
		_throw("Missing fixture asset: " + FIXTURE_PATH)
		return {"sourceSha256": "", "cases": []}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE_PATH))
	if parsed == null or not (parsed is Dictionary):
		_throw("Invalid fixture JSON: " + FIXTURE_PATH)
		return {"sourceSha256": "", "cases": []}
	return parsed as Dictionary


static func _int(value) -> int:
	return 0 if value == null else int(value)


static func _int_array(raw) -> Array:
	var result: Array = []
	if raw == null:
		return result
	for value in (raw as Array):
		result.append(int(value))
	return result


static func pack(bytes: Array) -> int:
	var packed: int = (_int(bytes[0]) & 0xFF) | ((_int(bytes[1]) & 0xFF) << 8) \
			| ((_int(bytes[2]) & 0xFF) << 16) | ((_int(bytes[3]) & 0xFF) << 24)
	packed &= 0xFFFFFFFF
	return packed - 0x100000000 if packed >= 0x80000000 else packed


static func equal(a: Array, b: Array) -> bool:
	if a == null or b == null or a.size() != b.size():
		return false
	for i in a.size():
		if _int(a[i]) != _int(b[i]):
			return false
	return true


static func read_inventory(state) -> Array:
	var bytes: Array = []
	for i in 64:
		bytes.append(0)
	for slot in 7:
		var member = state.member_at_physical_slot(slot)
		var inventory = null
		if member != null:
			inventory = member.inventory
		else:
			for vacant in state.vacant_slots:
				if vacant.physical_slot == slot:
					inventory = vacant.inventory
					break
		if inventory != null:
			for i in inventory.size():
				bytes[slot * 8 + i] = _int(inventory[i])
	for i in 8:
		bytes[56 + i] = _int(state.shared_item_slots[i])
	return bytes


static func _join_ids(values: Array) -> String:
	var parts: Array = []
	for value in values:
		parts.append(str(int(value)))
	return ",".join(parts)


func _run_case(test: Dictionary) -> void:
	_case_name = String(test.get("name", ""))
	_case_aborted = false
	var case_name: String = _case_name
	var x: int = _int(test.get("x", 0))
	var y: int = _int(test.get("y", 0))
	var place: int = _int(test.get("place", 0))
	var hidden_slot: int = _int(test.get("hiddenSlot", -1))
	var choice: String = String(test.get("choice", ""))
	var before_gold: int = _int(test.get("beforeGold", 0))
	var before_food: int = _int(test.get("beforeFood", 0))
	var before_inventory: Array = _int_array(test.get("beforeInventory", []))
	var before_random: Array = _int_array(test.get("beforeRandom", []))
	var award_random: Array = _int_array(test.get("awardRandom", []))
	var before_box_flags: int = _int(test.get("beforeBoxFlags", 0))
	var before_hidden_flag: int = _int(test.get("beforeHiddenFlag", 0))
	var expected_gold: int = _int(test.get("expectedGold", 0))
	var expected_food: int = _int(test.get("expectedFood", 0))
	var expected_box_flags: int = _int(test.get("expectedBoxFlags", 0))
	var expected_hidden_flag: int = _int(test.get("expectedHiddenFlag", 0))
	var expected_story6551: int = _int(test.get("expectedStory6551", 0))
	var expected_inventory: Array = _int_array(test.get("expectedInventory", []))
	var expected_dialogues: Array = _int_array(test.get("expectedDialogues", []))

	# 原版用重复武器填满行囊。装备独立后，改用八种道具和同图的金仙丹箱，保留原对话与回滚断言。
	if case_name.begins_with("full-"):
		var chest = CHEST.data().places[place].slots[1]
		x = chest.x
		y = chest.y
		check_result(chest.item_id == 0x34, "满包验证使用金仙丹箱")
		var protected_item := choice == "protected"
		var bag := [0x21 if protected_item else 0x28, 0x2A, 0x2B, 0x2C, 0x30, 0x31, 0x32, 0x33]
		for slot in 3:
			for i in 8:
				before_inventory[slot * 8 + i] = bag[i]
		expected_inventory = before_inventory.duplicate()
		if choice == "swap" or protected_item:
			bag.remove_at(1 if protected_item else 0)
			bag.append(0x34)
			for i in 8:
				expected_inventory[16 + i] = bag[i]
			expected_box_flags = chest.mask

	var fixture = GameStateScript.new_game()
	fixture.x = x
	fixture.y = y
	fixture.place = place
	fixture.gold = before_gold
	fixture.food = before_food
	fixture.random_seed = pack(before_random)
	fixture.legacy_search_migrated = true
	fixture.equipment_bag.clear()
	for member in fixture.party:
		member.inventory.clear()
		member.weapon = 0
		member.armor = 0
		member.helmet = 0
		for item in 8:
			member.inventory.append(_int(before_inventory[member.physical_slot * 8 + item]))
		while member.inventory.size() > 0 and member.inventory[member.inventory.size() - 1] == 0:
			member.inventory.pop_back()
	for i in 8:
		fixture.shared_item_slots[i] = _int(before_inventory[56 + i])
	for slot in 8:
		if (before_box_flags & (0x80 >> slot)) != 0:
			fixture.set_flag(CHEST.flag_key(place, slot), true)
	if hidden_slot >= 0 and before_hidden_flag != 0:
		fixture.set_flag(CHEST.hidden_flag_key(hidden_slot), true)
	if not validation_use_fixture_state(fixture):
		return
	var no_result: bool = expected_dialogues.size() == 2 and expected_dialogues[1] == 3
	if no_result:
		SEARCH.search(app)
	else:
		await validation_press_mapped_button(0x80)
	check_result(validation_is_dialogue() and SEARCH.validation_search_dialogue_id(app) == 2,
		case_name + (" starts original002 through the source transaction fixture" if no_result \
			else " starts original002 by pressing J on the actual tile"))
	var captures := {}
	var owner_visits := 0
	var item_visits := 0
	var frames := 0
	var seeded := false
	var duplicate_checked := false
	var opening_map_checked := false
	while SEARCH.validation_has_search_transaction(app) and frames < 900:
		frames += 1
		if _case_aborted:
			return
		var dialogue: int = SEARCH.validation_search_dialogue_id(app)
		if SEARCH.validation_search_delay_frames(app) > 0:
			await process_frame
			continue
		if validation_is_dialogue():
			if not captures.has(dialogue):
				captures[dialogue] = true
				SEARCH.validation_search_finish_typing_only(app)
				await capture_frame(_join(output, case_name + "-" + ("%03X" % dialogue) + ".png"))
			if dialogue == 4 and not opening_map_checked:
				var chest = CHEST.find_at(place, x, y)
				check_result(chest != null and fixture.flag(CHEST.flag_key(place, chest.slot)),
					case_name + " marks opened chest before004")
				opening_map_checked = true
			if dialogue == 4 and not seeded and award_random.size() == 4:
				fixture.random_seed = pack(award_random)
				seeded = true
			if (dialogue == 6 or dialogue == 7) and award_random.size() == 4 and not duplicate_checked:
				var gold: int = fixture.gold
				var food: int = fixture.food
				var seed: int = fixture.random_seed
				await capture_frame(_join(output, case_name + "-repeat-render.png"))
				await capture_frame(_join(output, case_name + "-repeat-render2.png"))
				check_result(gold == fixture.gold and food == fixture.food \
						and seed == fixture.random_seed,
					case_name + " rendering never re-awards currency or advances RNG")
				var delta: int = expected_gold - before_gold + expected_food - before_food
				check_result(validation_dialogue_current().contains(str(delta)),
					case_name + "006/007 prints committed currency amount",
					"delta " + str(delta) + " text " + validation_dialogue_current())
				duplicate_checked = true
			if dialogue == 8 or dialogue == 0x1E or dialogue == 0x1F or dialogue == 0x12:
				SEARCH.validation_search_finish_typing_only(app)
			else:
				validation_confirm()
		elif validation_is_menu():
			if dialogue == 8:
				if not validation_select(1 if choice == "decline" else 0):
					return
			elif dialogue == 0x1E:
				owner_visits += 1
				if choice == "owner-cancel" or (choice == "item-cancel" and owner_visits > 1):
					SEARCH.validation_search_menu_back(app)
				elif not validation_select(0):
					return
			elif dialogue == 0x1F:
				item_visits += 1
				if choice == "item-cancel":
					SEARCH.validation_search_menu_back(app)
				elif not validation_select(1 if (choice == "protected" and item_visits > 1) else 0):
					return
		await process_frame
	check_result(not SEARCH.validation_has_search_transaction(app) and validation_is_world(),
		case_name + " returns to field", "frames " + str(frames))
	check_result(equal(SEARCH.validation_search_dialogue_ids(app), expected_dialogues),
		case_name + " dialogue sequence matches source CPU",
		"actual " + _join_ids(SEARCH.validation_search_dialogue_ids(app)) \
				+ " expected " + _join_ids(expected_dialogues))
	check_result(fixture.gold == expected_gold and fixture.food == expected_food,
		case_name + " gold/food matches source CPU", str(fixture.gold) + "/" + str(fixture.food))
	check_result(CHEST.opened_mask(fixture, place) == expected_box_flags,
		case_name + " per-place6600 bits match expected chest",
		"actual " + str(CHEST.opened_mask(fixture, place)))
	if hidden_slot >= 0:
		check_result(fixture.flag(CHEST.hidden_flag_key(hidden_slot)) == (expected_hidden_flag != 0),
			case_name + "6680 marker matches source CPU")
	# 旧版寻宝记录将装备写进受领者的八格里，现按实物数量对比全队装备。
	var gear := []
	for at in 56:
		var id := _int(expected_inventory[at])
		if FieldInventoryRules.equipment_group(id) >= 0:
			gear.append(id)
			expected_inventory[at] = 0
	check_result(fixture.equipment_bag == gear, case_name + " team equipment matches", str(fixture.equipment_bag))
	check_result(equal(read_inventory(fixture), expected_inventory),
		case_name + " awarded items and remaining inventory match",
		str(read_inventory(fixture)))
	check_result(fixture.flag(CampaignContracts.CampaignFlags.story_bit(0x0C)) \
			== ((expected_story6551 & 8) != 0), case_name + " keyhole story bit matches source CPU")
	var store = SAVE.new(_join(_join(output, "test-records"), case_name))
	store.save(fixture, 1)
	var loaded: Array = store.try_load(1)
	var saved_ok: bool = loaded[0]
	var loaded_state = loaded[1]
	check_result(saved_ok and loaded_state.equipment_bag == fixture.equipment_bag and equal(read_inventory(loaded_state), read_inventory(fixture)) \
			and CHEST.opened_mask(loaded_state, place) == expected_box_flags,
		case_name + " save roundtrip preserves exact discovery and inventory",
		String(loaded[2]) if loaded.size() > 2 else "")
