## 协调三个存档槽的进度文件、元数据和事务恢复。具体的存档读写由 SaveStore 负责。
class_name RecordStore
extends RefCounted

const MARKER_FORMAT := "TSTD.RecordSlot"
const TRANSACTION_FOLDER := ".record-transactions"
const MAX_DOT_NET_TICKS: int = 3155378975999999999
## 为兼容历史存档，时间戳沿用从公元元年起每秒一千万个刻度的计数方式。
const UNIX_EPOCH_TICKS: int = 621355968000000000
const TICKS_PER_SECOND: int = 10000000


class Marker extends RefCounted:
	var schema_version: int = 0
	var format: String = ""
	var slot: int = 0
	var established_unstarted: bool = false
	var logic_rom_sha256: String = ""
	var record_id: String = ""
	var created_utc: String = ""

	func to_dict() -> Dictionary:
		return {"schemaVersion": schema_version, "format": format, "slot": slot,
			"establishedUnstarted": established_unstarted, "logicRomSha256": logic_rom_sha256,
			"recordId": record_id, "createdUtc": created_utc}

	static func from_dict(d: Dictionary) -> Marker:
		if not JsonFields.is_integer(d.get("schemaVersion")) or not JsonFields.is_integer(d.get("slot")) \
				or not d.get("establishedUnstarted") is bool or not d.get("format") is String \
				or not d.get("logicRomSha256") is String or not d.get("recordId") is String \
				or not d.get("createdUtc", "") is String:
			return null
		var v := Marker.new()
		v.schema_version = int(d.get("schemaVersion", 0))
		v.format = String(d.get("format", ""))
		v.slot = int(d.get("slot", 0))
		v.established_unstarted = bool(d.get("establishedUnstarted", false))
		v.logic_rom_sha256 = String(d.get("logicRomSha256", ""))
		v.record_id = String(d.get("recordId", ""))
		v.created_utc = String(d.get("createdUtc", ""))
		return v


class Snapshot extends RefCounted:
	var file_name: String = ""
	var existed: bool = false
	var write_utc_ticks: int = 0
	var sha256: String = ""

	func to_dict() -> Dictionary:
		return {"fileName": file_name, "existed": existed,
			"writeUtcTicks": write_utc_ticks, "sha256": sha256}

	static func from_dict(d: Dictionary) -> Snapshot:
		# 缺少 existed 不能按 false 处理，否则回滚会把现有存档移走。
		if not d.get("fileName") is String or not d.get("existed") is bool \
				or not JsonFields.is_integer(d.get("writeUtcTicks", 0)) \
				or (d.get("sha256") != null and not d["sha256"] is String):
			return null
		var v := Snapshot.new()
		v.file_name = String(d.get("fileName", ""))
		v.existed = bool(d.get("existed", false))
		v.write_utc_ticks = int(d.get("writeUtcTicks", 0))
		var hash_value: Variant = d.get("sha256", null)
		v.sha256 = String(hash_value) if hash_value != null else ""
		return v


class Journal extends RefCounted:
	var source_text: String = ""
	var schema_version: int = 0
	var id: String = ""
	var operation: String = ""
	var status: String = ""
	var created_utc: String = ""
	var error: String = ""
	var slots = null
	var snapshots = null

	func is_closed() -> bool:
		return status == "Committed" or status == "RolledBack"

	func to_dict() -> Dictionary:
		var entries: Array = []
		if snapshots != null:
			for snapshot in snapshots:
				entries.append(snapshot.to_dict() if snapshot != null else {})
		return {"schemaVersion": schema_version, "id": id, "operation": operation,
			"status": status, "createdUtc": created_utc, "error": error,
			"slots": slots if slots != null else [], "snapshots": entries}

	static func from_dict(d: Dictionary) -> Journal:
		if not JsonFields.is_integer(d.get("schemaVersion")) or not d.get("id") is String \
				or not d.get("status") is String or not d.get("operation", "") is String \
				or not d.get("createdUtc", "") is String or (d.get("error") != null and not d["error"] is String):
			return null
		var v := Journal.new()
		v.schema_version = int(d.get("schemaVersion", 0))
		v.id = String(d.get("id", ""))
		v.operation = String(d.get("operation", ""))
		v.status = String(d.get("status", ""))
		v.created_utc = String(d.get("createdUtc", ""))
		var error_value: Variant = d.get("error", null)
		v.error = String(error_value) if error_value != null else ""
		var raw_slots: Variant = d.get("slots", null)
		if raw_slots is Array:
			var numbers: Array = []
			for e in raw_slots:
				if not JsonFields.is_integer(e):
					return null
				numbers.append(int(e))
			v.slots = numbers
		var raw_shots: Variant = d.get("snapshots", null)
		if raw_shots is Array:
			var shots: Array = []
			for e in raw_shots:
				shots.append(Snapshot.from_dict(e) if e is Dictionary else null)
			v.snapshots = shots
		return v


class Transaction extends RefCounted:
	var folder: String = ""
	var journal: Journal


## 一次打开菜单使用同一份档位信息，写入前仍会在锁内重新检查。
class SlotList extends RefCounted:
	var slots: Array[RecordRules.RecordSlotInfo] = []
	var valid_mask := 0
	var occupied_mask := 0

	func add(info: RecordRules.RecordSlotInfo) -> void:
		slots.append(info)
		var bit := 1 << (info.slot - 1)
		if info.can_start:
			valid_mask |= bit
		if info.is_occupied:
			occupied_mask |= bit

	func free_slots() -> Array:
		return RecordRules.ui_slots(RecordRules.ALL_SLOTS ^ occupied_mask)


class RecoveryScan extends RefCounted:
	var folders := PackedStringArray()
	var pending_mask := 0
	var error := ""

	func slot_error(slot: int) -> String:
		if pending_mask & (1 << (slot - 1)):
			return "存档事务尚未恢复，原数据与恢复副本已保留。"
		if not error.is_empty():
			return "存档恢复日志无法读取，原数据已保留。"
		return ""


var _legacy: SaveStore
var _directory: String = ""
# 已校验的结案日志只复用解析结果。每次仍读原文，能发现同一秒内的改动。
const CLOSED_CACHE_LIMIT := 256
var _closed_journals: Dictionary[String, Journal] = {}


var directory_path: String:
	get:
		return _directory


func _init(legacy_store) -> void:
	if legacy_store == null:
		push_error("ArgumentNullException: legacyStore")
		return
	_directory = _full_path(legacy_store.path_for(1)).get_base_dir()
	_legacy = SaveStore.new(_directory) # Freeze a relative caller path once.


func metadata_path_for(slot: int) -> String:
	if not _require_legacy_slot(slot):
		return ""
	return _directory.path_join("journey-" + str(slot) + ".record-meta.json")


func get_slot(slot: int) -> RecordRules.RecordSlotInfo:
	if not _require_legacy_slot(slot):
		return _bad(slot, "存档位置无效。")
	return _checked_slot(slot, _scan_journals())


func _checked_slot(slot: int, scan: RecoveryScan) -> RecordRules.RecordSlotInfo:
	var error := scan.slot_error(slot)
	return read_slot(slot) if error.is_empty() else _bad(slot, error)


func list_slots() -> SlotList:
	var scan := _scan_journals()
	var result := SlotList.new()
	for slot in range(1, RecordRules.UI_SLOT_COUNT + 1):
		result.add(_checked_slot(slot, scan))
	return result


var valid_mask: int:
	get:
		return list_slots().valid_mask


var occupied_mask: int:
	get:
		return list_slots().occupied_mask


func try_load(slot: int) -> Array:
	var info = get_slot(slot)
	if info.kind == RecordRules.RecordSlotKind.STARTED:
		return [true, info.state, ""]
	var error: String = info.error
	if error.is_empty():
		if info.kind == RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED:
			error = "该存档尚未开始游戏。"
		else:
			error = "没有找到记录。"
	return [false, null, error]


func try_create(slot: int) -> Array:
	if not RecordRules.is_ui_slot(slot):
		return [false, "存档位置无效。"]
	var check := func() -> String:
		if get_slot(slot).kind == RecordRules.RecordSlotKind.EMPTY:
			return ""
		return "目标存档不是空位，原数据已保留。"
	var action := func(tx) -> bool:
		return _write_marker(slot, tx)
	var verify := func() -> bool:
		return read_slot(slot).kind == RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED
	return mutate("create", [slot], check, action, verify)


func try_delete_confirmed(slot: int) -> Array:
	if not RecordRules.is_ui_slot(slot):
		return [false, "存档位置无效。"]
	var check := func() -> String:
		var error := _scan_journals().slot_error(slot)
		if not error.is_empty():
			return error
		return "目标存档是空位。" if read_slot(slot).kind == RecordRules.RecordSlotKind.EMPTY else ""
	var action := func(tx) -> bool:
		for path in slot_paths(slot):
			if FileAccess.file_exists(str(path)):
				if not _archive(str(path), tx, "removed"):
					return false
		return true
	var verify := func() -> bool:
		return read_slot(slot).kind == RecordRules.RecordSlotKind.EMPTY
	return mutate("delete-confirmed", [slot], check, action, verify)


func try_copy(source_slot: int, destination_slot: int) -> Array:
	if not RecordRules.is_ui_slot(source_slot) or not RecordRules.is_ui_slot(destination_slot) \
			or source_slot == destination_slot:
		return [false, "请选择另一个空位。"]
	var check := func() -> String:
		var scan := _scan_journals()
		var from := _checked_slot(source_slot, scan)
		var to := _checked_slot(destination_slot, scan)
		if not from.can_start:
			var from_error: String = from.error
			return from_error if not from_error.is_empty() else "来源存档不能读取。"
		if to.kind == RecordRules.RecordSlotKind.EMPTY:
			return ""
		return "目标存档不是空位，原数据已保留。"
	var action := func(tx) -> bool:
		var from = read_slot(source_slot)
		if from.kind == RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED:
			return _write_marker(destination_slot, tx)
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(_legacy.path_for(source_slot))
		return _write_live(_legacy.path_for(destination_slot), bytes, tx)
	var verify := func() -> bool:
		return read_slot(destination_slot).can_start
	return mutate("copy", [destination_slot], check, action, verify)


func try_save(state, slot: int, allow_overwrite: bool = true) -> Array:
	if not RecordRules.is_legacy_slot(slot):
		return [false, "存档位置无效。"]
	if state == null:
		return [false, "没有可以保存的游戏。"]
	var check := func() -> String:
		var current = get_slot(slot)
		if current.kind == RecordRules.RecordSlotKind.UNREADABLE:
			return current.error
		if not allow_overwrite and current.kind == RecordRules.RecordSlotKind.STARTED:
			return "该位置已有存档，请重新选择。"
		return ""
	var action := func(tx) -> bool:
		if not _legacy.save(state, slot):
			return false
		if FileAccess.file_exists(metadata_path_for(slot)):
			return _archive(metadata_path_for(slot), tx, "removed")
		return true
	var verify := func() -> bool:
		return read_slot(slot).kind == RecordRules.RecordSlotKind.STARTED
	return mutate("save-started", [slot], check, action, verify)


func _scan_journals() -> RecoveryScan:
	var scan := RecoveryScan.new()
	var home := _directory.path_join(TRANSACTION_FOLDER)
	if not DirAccess.dir_exists_absolute(home):
		return scan
	for folder in DirAccess.get_directories_at(home):
		var directory := home.path_join(folder)
		var path := directory.path_join("journal.json")
		var read := _read_journal(path)
		if not read[0]:
			if not FileAccess.file_exists(path):
				continue # 准备阶段尚未生成日志，也没有修改正式存档。
			scan.error = str(read[2])
			push_warning("Record recovery journal read failed: " + scan.error)
			break
		var journal: Journal = read[1]
		if not journal.is_closed():
			scan.folders.append(directory)
			for slot in journal.slots:
				scan.pending_mask |= 1 << (int(slot) - 1)
	return scan


func try_recover() -> Array:
	var scan := _scan_journals()
	var failure := scan.error
	var gate: FileAccess
	if failure.is_empty() and not scan.folders.is_empty():
		gate = _acquire_lock()
		if gate == null:
			failure = "Could not acquire the record store lock."
	if gate != null:
		for folder in scan.folders:
			# 取得锁之前，另一个写入者可能已经提交或回滚。
			var read := _read_journal(folder.path_join("journal.json"))
			if not read[0]:
				failure = str(read[2])
				break
			var journal: Journal = read[1]
			if journal.is_closed():
				continue
			var tx := Transaction.new()
			tx.folder = folder
			tx.journal = journal
			var rollback := _rollback(tx)
			if not rollback[0]:
				failure = str(rollback[1])
				break
		gate.close()
	if not failure.is_empty():
		push_warning("Record recovery failed: " + failure)
		return [false, "存档恢复未完成，恢复副本已保留。"]
	return [true, ""]


func read_slot(slot: int):
	var path: String = _legacy.path_for(slot)
	var metadata := metadata_path_for(slot)
	# A valid existing GameState is always started, including old
	# JSON without metadata or a stale pre-save unstarted marker.
	if FileAccess.file_exists(path):
		var loaded: Array = _legacy.try_load(slot)
		if loaded[0]:
			var started = RecordRules.RecordSlotInfo.new()
			started.slot = slot
			started.kind = RecordRules.RecordSlotKind.STARTED
			started.state = loaded[1]
			# 旧档没有保存时间，浏览时仅回读文件日期，不改写存档。
			started.saved_at = started.state.saved_at_unix
			if started.saved_at <= 0:
				started.saved_at = FileAccess.get_modified_time(path)
			return started
		var load_error: String = str(loaded[2])
		return _bad(slot, load_error if not load_error.is_empty() else "记录无法读取，原文件已保留。")
	if DirAccess.dir_exists_absolute(path):
		return _bad(slot, "存档路径不是文件，原数据已保留。")
	for artifact in slot_paths(slot):
		var artifact_path := str(artifact)
		if artifact_path != metadata and (FileAccess.file_exists(artifact_path) \
				or DirAccess.dir_exists_absolute(artifact_path)):
			return _bad(slot, "发现存档残留或恢复副本，不能当作空位覆盖。")
	if FileAccess.file_exists(metadata):
		var read := SaveFiles.read_text(metadata)
		if not read[0]:
			push_warning("Record directory read failed: " + str(read[2]))
			return _bad(slot, "存档无法读取，原文件已保留。")
		var marker = _read_marker(str(read[1]))
		if marker == null or marker.schema_version != 1 or marker.format != MARKER_FORMAT \
				or marker.slot != slot or not marker.established_unstarted \
				or marker.logic_rom_sha256 != GameState.ROM_SHA256 \
				or not _is_guid_n(marker.record_id):
			return _bad(slot, "存档目录标记无效，原文件已保留。")
		var unstarted = RecordRules.RecordSlotInfo.new()
		unstarted.slot = slot
		unstarted.kind = RecordRules.RecordSlotKind.ESTABLISHED_UNSTARTED
		return unstarted
	if DirAccess.dir_exists_absolute(metadata):
		return _bad(slot, "存档目录路径异常，原数据已保留。")
	var empty = RecordRules.RecordSlotInfo.new()
	empty.slot = slot
	empty.kind = RecordRules.RecordSlotKind.EMPTY
	return empty


static func _bad(slot: int, message: String):
	var info = RecordRules.RecordSlotInfo.new()
	info.slot = slot
	info.kind = RecordRules.RecordSlotKind.UNREADABLE
	info.error = message
	return info


## 锁内再次检查前置条件，校验新文件无误后才提交事务。
func mutate(operation: String, slots: Array, precondition: Callable, action: Callable,
		verify: Callable) -> Array:
	var error: String = precondition.call()
	if not error.is_empty():
		return [false, error]
	var gate := _acquire_lock()
	if gate == null:
		return _transaction_error("Could not acquire the record store lock.")
	error = precondition.call()
	var result := [false, error]
	if error.is_empty():
		result = _write_transaction(operation, slots, action, verify)
	gate.close()
	return result


func _write_transaction(operation: String, slots: Array, action: Callable, verify: Callable) -> Array:
	var prepared := _prepare(operation, slots)
	if not prepared[0]:
		return _transaction_error(str(prepared[2]))
	var tx: Transaction = prepared[1]
	tx.journal.status = "Mutating"
	if not _write_journal(tx):
		return _transaction_error("Could not write the transaction journal.", tx)
	if not action.call(tx):
		return _transaction_error("The record mutation failed.", tx)
	if not verify.call():
		return _transaction_error("Stored record failed post-write verification.", tx)
	tx.journal.status = "Committed"
	if not _write_journal(tx):
		return _transaction_error("Could not commit the transaction journal.", tx)
	return [true, ""]


func _transaction_error(reason: String, tx: Transaction = null) -> Array:
	if tx != null:
		var rollback := _rollback(tx)
		if not rollback[0]:
			push_warning("Record transaction failed: %s / rollback: %s" % [reason, rollback[1]])
			return [false, "存档操作未完成，恢复副本已保留。"]
	push_warning("Record transaction failed: " + reason)
	return [false, "存档操作未完成，原数据已保留。"]


func _acquire_lock() -> FileAccess:
	var path := _directory.path_join(".record-store.lock")
	if FileAccess.file_exists(path):
		return FileAccess.open(path, FileAccess.READ_WRITE)
	if not SaveFiles.ensure_directory(_directory):
		return null
	return FileAccess.open(path, FileAccess.WRITE_READ)


func _prepare(operation: String, slots: Array) -> Array:
	var id := SaveFiles.new_id()
	var folder := _directory.path_join(TRANSACTION_FOLDER).path_join(id)
	if not SaveFiles.ensure_directory(folder.path_join("before")):
		return [false, null, "Could not create the transaction folder."]
	var snapshots: Array = []
	for slot in slots:
		for path in slot_paths(int(slot)):
			var source := str(path)
			if DirAccess.dir_exists_absolute(source):
				return [false, null, "Record artifact is a directory: " + source.get_file()]
			var snapshot := Snapshot.new()
			snapshot.file_name = source.get_file()
			snapshot.existed = FileAccess.file_exists(source)
			if snapshot.existed:
				snapshot.write_utc_ticks = _last_write_ticks(source)
				snapshot.sha256 = FileAccess.get_sha256(source)
				if snapshot.sha256.is_empty():
					return [false, null, "Could not hash the record artifact: " + snapshot.file_name]
				var before := folder.path_join("before").path_join(snapshot.file_name)
				if not _copy_new(source, before):
					return [false, null, "Could not copy the recovery snapshot: " + snapshot.file_name]
			snapshots.append(snapshot)
	var journal = Journal.new()
	journal.schema_version = 1
	journal.id = id
	journal.operation = operation
	journal.status = "Prepared"
	journal.created_utc = _now_round_trip()
	journal.slots = slots.duplicate()
	journal.snapshots = snapshots
	var tx = Transaction.new()
	tx.folder = folder
	tx.journal = journal
	if not _write_journal(tx):
		return [false, null, "Could not write the transaction journal."]
	return [true, tx, ""]


func _write_marker(slot: int, tx: Transaction) -> bool:
	var marker = Marker.new()
	marker.schema_version = 1
	marker.format = MARKER_FORMAT
	marker.slot = slot
	marker.established_unstarted = true
	marker.logic_rom_sha256 = GameState.ROM_SHA256
	marker.record_id = SaveFiles.new_id()
	marker.created_utc = _now_round_trip()
	return _write_live(metadata_path_for(slot), _json_bytes(marker.to_dict()), tx)


func _write_live(path: String, bytes: PackedByteArray, tx: Transaction) -> bool:
	var staged := tx.folder.path_join("staged")
	if not SaveFiles.ensure_directory(staged):
		return false
	var temporary := staged.path_join(path.get_file())
	return SaveFiles.write_bytes(temporary, bytes) and SaveFiles.replace(temporary, path)


func _archive(path: String, tx: Transaction, name: String) -> bool:
	var folder := tx.folder.path_join(name)
	if not SaveFiles.ensure_directory(folder):
		return false
	var destination := folder.path_join(path.get_file())
	if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
		destination += "." + SaveFiles.new_id()
	return DirAccess.rename_absolute(path, destination) == OK


func _write_journal(tx: Transaction) -> bool:
	var target := tx.folder.path_join("journal.json")
	var temporary := target + ".writing"
	return SaveFiles.write_bytes(temporary, _json_bytes(tx.journal.to_dict())) \
		and SaveFiles.replace(temporary, target)


func _read_journal(path: String) -> Array:
	var read := SaveFiles.read_text(path)
	if not read[0]:
		return [false, null, str(read[2])]
	var text: String = read[1]
	var cached := _closed_journals.get(path) as Journal
	if cached != null:
		if cached.source_text == text:
			return [true, cached, ""]
		_closed_journals.erase(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return [false, null, "Invalid record transaction journal."]
	var journal = Journal.from_dict(parsed)
	if journal == null or journal.schema_version != 1 or journal.slots == null or journal.snapshots == null \
			or journal.id.is_empty() or path.get_base_dir().get_file() != journal.id:
		return [false, null, "Invalid record transaction journal."]
	if not _is_guid_n(journal.id) or journal.slots.size() == 0 or journal.slots.size() > 3 \
			or (journal.status != "Prepared" and journal.status != "Mutating"
				and journal.status != "Committed" and journal.status != "RolledBack"):
		return [false, null, "Invalid record transaction state."]
	var allowed := {}
	var slot_set := {}
	for slot in journal.slots:
		if not RecordRules.is_legacy_slot(int(slot)):
			return [false, null, "ArgumentOutOfRangeException: slot"]
		if slot_set.has(int(slot)):
			return [false, null, "Duplicate recovery slot."]
		slot_set[int(slot)] = true
		for candidate in slot_paths(int(slot)):
			allowed[str(candidate).get_file()] = true
	if journal.snapshots.size() != allowed.size():
		return [false, null, "Incomplete recovery snapshot set."]
	var seen := {}
	for snapshot in journal.snapshots:
		if snapshot == null or not allowed.has(snapshot.file_name) \
				or snapshot.file_name != snapshot.file_name.get_file() or seen.has(snapshot.file_name) \
				or (not snapshot.existed and not snapshot.sha256.is_empty()) \
				or (snapshot.existed and (snapshot.sha256.length() != 64 or not snapshot.sha256.is_valid_hex_number(false)
					or snapshot.write_utc_ticks < 0 or snapshot.write_utc_ticks > MAX_DOT_NET_TICKS)):
			return [false, null, "Transaction paths or snapshots are invalid."]
		seen[snapshot.file_name] = true
	if journal.is_closed() and _closed_journals.size() < CLOSED_CACHE_LIMIT and text.length() <= 8192:
		journal.source_text = text
		_closed_journals[path] = journal
	return [true, journal, ""]


func _rollback(tx: Transaction) -> Array:
	# Validate persisted paths even when restoring an interrupted run.
	var read := _read_journal(tx.folder.path_join("journal.json"))
	if not read[0]:
		return [false, str(read[2])]
	tx.journal = read[1]
	# 先核对全部快照再更改任何一个文件，避免最后一份备份损坏时只恢复半套。
	for snapshot in tx.journal.snapshots:
		var path := _directory.path_join(snapshot.file_name)
		if DirAccess.dir_exists_absolute(path):
			return [false, "Record path is a directory during recovery: " + snapshot.file_name]
		var original := tx.folder.path_join("before").path_join(snapshot.file_name)
		if FileAccess.file_exists(original) != snapshot.existed \
				or (snapshot.existed and FileAccess.get_sha256(original) != snapshot.sha256):
			return [false, "Recovery snapshot differs: " + snapshot.file_name]
	for snapshot in tx.journal.snapshots:
		var path := _directory.path_join(snapshot.file_name)
		if snapshot.existed:
			var original := tx.folder.path_join("before").path_join(snapshot.file_name)
			if FileAccess.file_exists(path) and FileAccess.get_sha256(path) == snapshot.sha256:
				continue
			if FileAccess.file_exists(path) and not _archive(path, tx, "rolled-back-output"):
				return [false, "Could not archive the divergent record: " + snapshot.file_name]
			if not _copy_new(original, path):
				return [false, "Could not restore the recovery snapshot: " + snapshot.file_name]
		elif FileAccess.file_exists(path):
			if not _archive(path, tx, "rolled-back-output"):
				return [false, "Could not archive the divergent record: " + snapshot.file_name]
	tx.journal.status = "RolledBack"
	tx.journal.error = ""
	if not _write_journal(tx):
		return [false, "Could not write the transaction journal."]
	return [true, ""]


func slot_paths(slot: int) -> Array:
	var path: String = _legacy.path_for(slot)
	var metadata := metadata_path_for(slot)
	return [path, path + ".writing", path + ".backup",
		metadata, metadata + ".writing", metadata + ".backup"]


static func _require_legacy_slot(slot: int) -> bool:
	if RecordRules.is_legacy_slot(slot):
		return true
	push_error("ArgumentOutOfRangeException: slot")
	return false


static func _full_path(path: String) -> String:
	return path if path.contains("://") else ProjectSettings.globalize_path(path)


static func _copy_new(source: String, destination: String) -> bool:
	if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
		push_warning("Copy target already exists: " + destination)
		return false
	return DirAccess.copy_absolute(source, destination) == OK


static func _last_write_ticks(path: String) -> int:
	var seconds := FileAccess.get_modified_time(path)
	if seconds <= 0:
		return 0
	return seconds * TICKS_PER_SECOND + UNIX_EPOCH_TICKS


static func _is_guid_n(value: String) -> bool:
	return value.length() == 32 and value.is_valid_hex_number(false)


## 沿用旧档七位小数的 UTC 时间格式。
static func _now_round_trip() -> String:
	var now: Variant = Time.get_datetime_dict_from_system(true)
	return "%04d-%02d-%02dT%02d:%02d:%02d.%07dZ" % [int(now.year), int(now.month), int(now.day),
		int(now.hour), int(now.minute), int(now.second), (Time.get_ticks_usec() % 1000000) * 10]


static func _json_bytes(data: Dictionary) -> PackedByteArray:
	return JSON.stringify(data, "    ").to_utf8_buffer()


static func _read_marker(text: String):
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return Marker.from_dict(parsed)
