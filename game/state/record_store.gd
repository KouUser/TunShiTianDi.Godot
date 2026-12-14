## 三档存档层：叠在三档原生 JSON SaveStore 之上的

class_name RecordStore
extends RefCounted

const SaveStoreScript := preload("res://game/state/save_store.gd")
const RulesScript := preload("res://game/state/record_rules.gd")

const MARKER_FORMAT := "TSTD.RecordSlot"
const TRANSACTION_FOLDER := ".record-transactions"
const MAX_DOT_NET_TICKS: int = 3155378975999999999
## unix 秒 → .NET ticks：(秒 × 1e7) + 621355968000000000（0001-01-01→1970-01-01）。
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
		var v := Snapshot.new()
		v.file_name = String(d.get("fileName", ""))
		v.existed = bool(d.get("existed", false))
		v.write_utc_ticks = int(d.get("writeUtcTicks", 0))
		var hash_value: Variant = d.get("sha256", null)
		v.sha256 = String(hash_value) if hash_value != null else ""
		return v


class Journal extends RefCounted:
	var schema_version: int = 0
	var id: String = ""
	var operation: String = ""
	var status: String = ""
	var created_utc: String = ""
	var error: String = ""
	var slots = null
	var snapshots = null

	func to_dict() -> Dictionary:
		var entries: Array = []
		if snapshots != null:
			for snapshot in snapshots:
				entries.append(snapshot.to_dict() if snapshot != null else {})
		return {"schemaVersion": schema_version, "id": id, "operation": operation,
			"status": status, "createdUtc": created_utc, "error": error,
			"slots": slots if slots != null else [], "snapshots": entries}

	static func from_dict(d: Dictionary) -> Journal:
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
	var journal = null


var _legacy = null
var _directory: String = ""

static var _crypto = null


var directory_path: String:
	get:
		return _directory


## 源: public RecordStore(SaveStore legacyStore)。
func _init(legacy_store) -> void:
	if legacy_store == null:
		push_error("ArgumentNullException: legacyStore")
		return
	_directory = _dir_name(_full_path(legacy_store.path_for(1)))
	_legacy = SaveStoreScript.new(_directory) # Freeze a relative caller path once.


## 源: public string MetadataPathFor(int slot)。
func metadata_path_for(slot: int) -> String:
	if not _require_legacy_slot(slot):
		return ""
	return _combine(_directory, "journey-" + str(slot) + ".record-meta.json")


## 源: public RecordSlotInfo GetSlot(int slot)。
func get_slot(slot: int):
	if not _require_legacy_slot(slot):
		return _bad(slot, "存档位置无效。")
	var pending := pending_recovery(slot)
	if pending[0]:
		return _bad(slot, str(pending[1]))
	return read_slot(slot)


## 源: public int ValidMask { get; }（实例属性 → 只读 getter 属性）。
var valid_mask: int:
	get:
		var mask := 0
		for slot in range(1, RulesScript.UI_SLOT_COUNT + 1):
			if get_slot(slot).can_start:
				mask |= 1 << (slot - 1)
		return mask


## 源: public int OccupiedMask { get; }。
var occupied_mask: int:
	get:
		var mask := 0
		for slot in range(1, RulesScript.UI_SLOT_COUNT + 1):
			if get_slot(slot).is_occupied:
				mask |= 1 << (slot - 1)
		return mask


## 源: public bool TryLoad(int slot, out GameState state, out string error)
## → [ok, state, error]。
func try_load(slot: int) -> Array:
	var info = get_slot(slot)
	if info.kind == RulesScript.RecordSlotKind.STARTED:
		return [true, info.state, ""]
	var error: String = info.error
	if error.is_empty():
		if info.kind == RulesScript.RecordSlotKind.ESTABLISHED_UNSTARTED:
			error = "该存档尚未开始游戏。"
		else:
			error = "没有找到记录。"
	return [false, null, error]


## 源: public bool TryCreate(int slot, out string error) → [ok, error]。
func try_create(slot: int) -> Array:
	if not RulesScript.is_ui_slot(slot):
		return [false, "存档位置无效。"]
	var check := func() -> String:
		if get_slot(slot).kind == RulesScript.RecordSlotKind.EMPTY:
			return ""
		return "目标存档不是空位，原数据已保留。"
	var action := func(tx) -> bool:
		return _write_marker(slot, tx)
	var verify := func() -> bool:
		return read_slot(slot).kind == RulesScript.RecordSlotKind.ESTABLISHED_UNSTARTED
	return mutate("create", [slot], check, action, verify)


## 源: public bool TryDeleteConfirmed(int slot, out string error) → [ok, error]。
func try_delete_confirmed(slot: int) -> Array:
	if not RulesScript.is_ui_slot(slot):
		return [false, "存档位置无效。"]
	var check := func() -> String:
		if get_slot(slot).kind == RulesScript.RecordSlotKind.EMPTY:
			return "目标存档是空位。"
		return pending_error(slot)
	var action := func(tx) -> bool:
		for path in slot_paths(slot):
			if FileAccess.file_exists(str(path)):
				if not _archive(str(path), tx, "removed"):
					return false
		return true
	var verify := func() -> bool:
		return read_slot(slot).kind == RulesScript.RecordSlotKind.EMPTY
	return mutate("delete-confirmed", [slot], check, action, verify)


## 源: public bool TryCopy(int sourceSlot, int destinationSlot, out string error)
## → [ok, error]。
func try_copy(source_slot: int, destination_slot: int) -> Array:
	if not RulesScript.is_ui_slot(source_slot) or not RulesScript.is_ui_slot(destination_slot) \
			or source_slot == destination_slot:
		return [false, "请选择另一个空位。"]
	var check := func() -> String:
		var from = get_slot(source_slot)
		var to = get_slot(destination_slot)
		if not from.can_start:
			var from_error: String = from.error
			return from_error if not from_error.is_empty() else "来源存档不能读取。"
		if to.kind == RulesScript.RecordSlotKind.EMPTY:
			return ""
		return "目标存档不是空位，原数据已保留。"
	var action := func(tx) -> bool:
		var from = read_slot(source_slot)
		if from.kind == RulesScript.RecordSlotKind.ESTABLISHED_UNSTARTED:
			return _write_marker(destination_slot, tx)
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(_legacy.path_for(source_slot))
		return _write_live(_legacy.path_for(destination_slot), bytes, tx)
	var verify := func() -> bool:
		return read_slot(destination_slot).can_start
	return mutate("copy", [destination_slot], check, action, verify)


## 源: public bool TrySave(GameState state, int slot, out string error) → [ok, error]。
func try_save(state, slot: int, allow_overwrite: bool = true) -> Array:
	if not RulesScript.is_legacy_slot(slot):
		return [false, "存档位置无效。"]
	if state == null:
		return [false, "没有可以保存的游戏。"]
	var check := func() -> String:
		var current = get_slot(slot)
		if current.kind == RulesScript.RecordSlotKind.UNREADABLE:
			return current.error
		if not allow_overwrite and current.kind == RulesScript.RecordSlotKind.STARTED:
			return "该位置已有存档，请重新选择。"
		return ""
	var action := func(tx) -> bool:
		if not _legacy.save(state, slot):
			return false
		if FileAccess.file_exists(metadata_path_for(slot)):
			return _archive(metadata_path_for(slot), tx, "removed")
		return true
	var verify := func() -> bool:
		return read_slot(slot).kind == RulesScript.RecordSlotKind.STARTED
	return mutate("save-started", [slot], check, action, verify)


## 源: public bool TryRecover(out string error) → [ok, error]。
func try_recover() -> Array:
	var home := _combine(_directory, TRANSACTION_FOLDER)
	if not DirAccess.dir_exists_absolute(home):
		return [true, ""]
	var pending: Array = []
	var gate = null
	var thrown := ""
	for folder in _directories(home):
		var first_path := _combine(_combine(home, str(folder)), "journal.json")
		if not FileAccess.file_exists(first_path):
			continue # preparation never reached a live write
		var first_read := _read_journal(first_path)
		if not first_read[0]:
			thrown = str(first_read[2])
			break
		var first_journal = first_read[1]
		if first_journal.status != "Committed" and first_journal.status != "RolledBack":
			pending.append([folder, first_journal])
	if thrown.is_empty() and pending.is_empty():
		return [true, ""]
	if thrown.is_empty():
		var lock := _acquire_lock()
		if lock[0]:
			gate = lock[1]
		else:
			thrown = "Could not acquire the record store lock."
	if thrown.is_empty():
		for entry in pending:
			# A different writer may have committed after the scan.
			# Never undo a closed transaction observed under this lock.
			var journal_path := _combine(_combine(home, str(entry[0])), "journal.json")
			var read := _read_journal(journal_path)
			if not read[0]:
				thrown = str(read[2])
				break
			var journal = read[1]
			if journal.status == "Committed" or journal.status == "RolledBack":
				continue
			var tx = Transaction.new()
			tx.folder = _combine(home, str(entry[0]))
			tx.journal = journal
			var rollback := _rollback(tx)
			if not rollback[0]:
				thrown = str(rollback[1])
				break
	gate = null # finally: gate.Dispose()
	if not thrown.is_empty():
		push_warning("Record recovery failed: " + thrown)
		return [false, "存档恢复未完成，恢复副本已保留。"]
	return [true, ""]


## 源: RecordSlotInfo ReadSlot(int slot)。
func read_slot(slot: int):
	var path: String = _legacy.path_for(slot)
	var metadata := metadata_path_for(slot)
	# A valid existing GameState is always started, including old
	# JSON without metadata or a stale pre-save unstarted marker.
	if FileAccess.file_exists(path):
		var loaded: Array = _legacy.try_load(slot)
		if loaded[0]:
			var started = RulesScript.RecordSlotInfo.new()
			started.slot = slot
			started.kind = RulesScript.RecordSlotKind.STARTED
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
		var read := _read_all_text(metadata)
		if not read[0]:
			push_warning("Record directory read failed: " + str(read[2]))
			return _bad(slot, "存档无法读取，原文件已保留。")
		var marker = _read_marker(str(read[1]))
		if marker == null or marker.schema_version != 1 or marker.format != MARKER_FORMAT \
				or marker.slot != slot or not marker.established_unstarted \
				or marker.logic_rom_sha256 != GameState.new_game().rom_sha256 \
				or not _is_guid_n(marker.record_id):
			return _bad(slot, "存档目录标记无效，原文件已保留。")
		var unstarted = RulesScript.RecordSlotInfo.new()
		unstarted.slot = slot
		unstarted.kind = RulesScript.RecordSlotKind.ESTABLISHED_UNSTARTED
		return unstarted
	if DirAccess.dir_exists_absolute(metadata):
		return _bad(slot, "存档目录路径异常，原数据已保留。")
	var empty = RulesScript.RecordSlotInfo.new()
	empty.slot = slot
	empty.kind = RulesScript.RecordSlotKind.EMPTY
	return empty


## 源: static RecordSlotInfo Bad(int slot, string error)。
static func _bad(slot: int, message: String):
	var info = RulesScript.RecordSlotInfo.new()
	info.slot = slot
	info.kind = RulesScript.RecordSlotKind.UNREADABLE
	info.error = message
	return info


## 源: string PendingError(int slot)（out error → 见 PendingRecovery）。
func pending_error(slot: int) -> String:
	var pending := pending_recovery(slot)
	return "" if not pending[0] else str(pending[1])


## 源: bool PendingRecovery(int slot, out string error) → [pending, error]。
func pending_recovery(slot: int) -> Array:
	var home := _combine(_directory, TRANSACTION_FOLDER)
	if not DirAccess.dir_exists_absolute(home):
		return [false, ""]
	for folder in _directories(home):
		var journal_path := _combine(_combine(home, str(folder)), "journal.json")
		if not FileAccess.file_exists(journal_path):
			continue
		var read := _read_journal(journal_path)
		if not read[0]:
			push_warning("Record recovery journal read failed: " + str(read[2]))
			return [true, "存档恢复日志无法读取，原数据已保留。"]
		var journal = read[1]
		if journal.status == "Committed" or journal.status == "RolledBack":
			continue
		for affected in journal.slots:
			if int(affected) == slot:
				return [true, "存档事务尚未恢复，原数据与恢复副本已保留。"]
	return [false, ""]


## 源: bool Mutate(string operation, int[] slots, Func<string> precondition,
##      Action<Transaction> action, Func<bool> verify, out string error) → [ok, error]。
func mutate(operation: String, slots: Array, precondition: Callable, action: Callable,
		verify: Callable) -> Array:
	var error: String = precondition.call()
	if not error.is_empty():
		return [false, error]
	var tx = null
	var gate = null
	var thrown := ""
	var result: Array = []
	if thrown.is_empty():
		if not _create_directory(_directory):
			thrown = "Could not create the record directory."
	if thrown.is_empty():
		var lock := _acquire_lock()
		if lock[0]:
			gate = lock[1]
		else:
			thrown = "Could not acquire the record store lock."
	if thrown.is_empty():
		error = precondition.call()
		if not error.is_empty():
			result = [false, error]
	if thrown.is_empty() and result.is_empty():
		var prepared := _prepare(operation, slots)
		if prepared[0]:
			tx = prepared[1]
		else:
			thrown = str(prepared[2])
	if thrown.is_empty() and result.is_empty():
		tx.journal.status = "Mutating"
		if not _write_journal(tx):
			thrown = "Could not write the transaction journal."
		elif not action.call(tx):
			thrown = "The record mutation failed."
		elif not verify.call():
			thrown = "Stored record failed post-write verification."
		else:
			tx.journal.status = "Committed"
			if _write_journal(tx):
				result = [true, ""]
			else:
				thrown = "Could not commit the transaction journal."
	if thrown.is_empty() and result.is_empty():
		# 走到这里说明前置检查通过但既未成功也未抛出？（防御分支，正常不可达）
		result = [false, "存档操作未完成，原数据已保留。"]
	if not thrown.is_empty():
		# catch (Exception exception)
		var recovery := ""
		if tx != null:
			var rollback := _rollback(tx)
			if not rollback[0]:
				recovery = str(rollback[1])
		push_warning("Record transaction failed: " + thrown
			+ ("" if recovery.is_empty() else " / rollback: " + recovery))
		result = [false, "存档操作未完成，原数据已保留。"]
		if not recovery.is_empty():
			result = [false, "存档操作未完成，恢复副本已保留。"]
	gate = null # finally: gate.Dispose()
	return result


func _acquire_lock() -> Array:
	var path := _combine(_directory, ".record-store.lock")
	if not FileAccess.file_exists(path):
		if not _create_directory(_directory):
			return [false, null]
		var creator := FileAccess.open(path, FileAccess.WRITE)
		if creator == null:
			return [false, null]
		creator = null
	var handle := FileAccess.open(path, FileAccess.READ_WRITE)
	if handle == null:
		return [false, null]
	return [true, handle]


## 源: Transaction Prepare(string operation, int[] slots) → [ok, tx, 异常文本]。
func _prepare(operation: String, slots: Array) -> Array:
	var id := _new_guid_n()
	var folder := _combine(_combine(_directory, TRANSACTION_FOLDER), id)
	if not _create_directory(_combine(folder, "before")):
		return [false, null, "Could not create the transaction folder."]
	var snapshots: Array = []
	for slot in slots:
		for path in slot_paths(int(slot)):
			var source := str(path)
			if DirAccess.dir_exists_absolute(source):
				return [false, null, "Record artifact is a directory: " + _file_name(source)]
			var snapshot = Snapshot.new()
			snapshot.file_name = _file_name(source)
			snapshot.existed = FileAccess.file_exists(source)
			if snapshot.existed:
				snapshot.write_utc_ticks = _last_write_ticks(source)
				snapshot.sha256 = _hash(source)
				if snapshot.sha256.is_empty():
					return [false, null, "Could not hash the record artifact: " + snapshot.file_name]
				var before := _combine(_combine(folder, "before"), snapshot.file_name)
				if not _copy(source, before, false):
					return [false, null, "Could not copy the recovery snapshot: " + snapshot.file_name]
				_set_last_write_ticks(before, snapshot.write_utc_ticks)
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


## 源: void WriteMarker(int slot, Transaction tx) → bool。
func _write_marker(slot: int, tx) -> bool:
	var marker = Marker.new()
	marker.schema_version = 1
	marker.format = MARKER_FORMAT
	marker.slot = slot
	marker.established_unstarted = true
	marker.logic_rom_sha256 = GameState.new_game().rom_sha256
	marker.record_id = _new_guid_n()
	marker.created_utc = _now_round_trip()
	return _write_live(metadata_path_for(slot), _json_bytes(marker.to_dict()), tx)


## 源: void WriteLive(string path, byte[] bytes, Transaction tx) → bool。
func _write_live(path: String, bytes: PackedByteArray, tx) -> bool:
	var staged := _combine(tx.folder, "staged")
	if not _create_directory(staged):
		return false
	var temporary := _combine(staged, _file_name(path))
	if not _write_all_bytes(temporary, bytes):
		return false
	if FileAccess.file_exists(path):
		return _replace(temporary, path, "")
	return _move(temporary, path)


## 源: void Archive(string path, Transaction tx, string name) → bool。
func _archive(path: String, tx, name: String) -> bool:
	var folder := _combine(tx.folder, name)
	if not _create_directory(folder):
		return false
	var destination := _combine(folder, _file_name(path))
	if FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination):
		destination += "." + _new_guid_n()
	return _move(path, destination)


## 源: void WriteJournal(Transaction tx) → bool。
func _write_journal(tx) -> bool:
	var target := _combine(tx.folder, "journal.json")
	var temporary := target + ".writing"
	if not _write_all_text(temporary, JSON.stringify(tx.journal.to_dict(), "    ")):
		return false
	if FileAccess.file_exists(target):
		return _replace(temporary, target, "")
	return _move(temporary, target)


## 源: Journal ReadJournal(string path) → [ok, journal, 异常文本]。
func _read_journal(path: String) -> Array:
	var read := _read_all_text(path)
	if not read[0]:
		return [false, null, str(read[2])]
	var parsed: Variant = JSON.parse_string(str(read[1]))
	if not (parsed is Dictionary):
		return [false, null, "Invalid record transaction journal."]
	var journal = Journal.from_dict(parsed)
	if journal.schema_version != 1 or journal.slots == null or journal.snapshots == null \
			or journal.id.is_empty() or _dir_file_name(path) != journal.id:
		return [false, null, "Invalid record transaction journal."]
	if not _is_guid_n(journal.id) or journal.slots.size() == 0 or journal.slots.size() > 3 \
			or (journal.status != "Prepared" and journal.status != "Mutating"
				and journal.status != "Committed" and journal.status != "RolledBack"):
		return [false, null, "Invalid record transaction state."]
	var allowed := {}
	var slot_set := {}
	for slot in journal.slots:
		if not RulesScript.is_legacy_slot(int(slot)):
			return [false, null, "ArgumentOutOfRangeException: slot"]
		if slot_set.has(int(slot)):
			return [false, null, "Duplicate recovery slot."]
		slot_set[int(slot)] = true
		for candidate in slot_paths(int(slot)):
			allowed[_file_name(str(candidate))] = true
	if journal.snapshots.size() != allowed.size():
		return [false, null, "Incomplete recovery snapshot set."]
	var seen := {}
	for snapshot in journal.snapshots:
		if snapshot == null or not allowed.has(snapshot.file_name) \
				or snapshot.file_name != _file_name(snapshot.file_name) or seen.has(snapshot.file_name) \
				or (snapshot.existed and (snapshot.sha256.length() != 64
					or snapshot.write_utc_ticks < 0 or snapshot.write_utc_ticks > MAX_DOT_NET_TICKS)):
			return [false, null, "Transaction paths or snapshots are invalid."]
		seen[snapshot.file_name] = true
	return [true, journal, ""]


## 源: void Rollback(Transaction tx) → [ok, 异常文本]。
func _rollback(tx) -> Array:
	# Validate persisted paths even when restoring an interrupted run.
	var read := _read_journal(_combine(tx.folder, "journal.json"))
	if not read[0]:
		return [false, str(read[2])]
	tx.journal = read[1]
	for snapshot in tx.journal.snapshots:
		var path := _combine(_directory, snapshot.file_name)
		if DirAccess.dir_exists_absolute(path):
			return [false, "Record path is a directory during recovery: " + snapshot.file_name]
		if snapshot.existed:
			var original := _combine(_combine(tx.folder, "before"), snapshot.file_name)
			if not FileAccess.file_exists(original):
				return [false, "Recovery snapshot differs: " + snapshot.file_name]
			if _hash(original) != snapshot.sha256:
				return [false, "Recovery snapshot differs: " + snapshot.file_name]
			if FileAccess.file_exists(path) and _hash(path) == snapshot.sha256:
				continue
			if FileAccess.file_exists(path) and not _archive(path, tx, "rolled-back-output"):
				return [false, "Could not archive the divergent record: " + snapshot.file_name]
			if not _copy(original, path, false):
				return [false, "Could not restore the recovery snapshot: " + snapshot.file_name]
			_set_last_write_ticks(path, snapshot.write_utc_ticks)
		elif FileAccess.file_exists(path):
			if not _archive(path, tx, "rolled-back-output"):
				return [false, "Could not archive the divergent record: " + snapshot.file_name]
	tx.journal.status = "RolledBack"
	tx.journal.error = ""
	if not _write_journal(tx):
		return [false, "Could not write the transaction journal."]
	return [true, ""]


## 源: IEnumerable<string> SlotPaths(int slot)（6 个存档产物，顺序照抄）。
func slot_paths(slot: int) -> Array:
	var path: String = _legacy.path_for(slot)
	var metadata := metadata_path_for(slot)
	return [path, path + ".writing", path + ".backup",
		metadata, metadata + ".writing", metadata + ".backup"]


## 源: static string Hash(string path)（sha256 小写十六进制；读失败返回 ""）。
static func _hash(path: String) -> String:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		return ""
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK:
		return ""
	context.update(bytes)
	return context.finish().hex_encode()


## 源: static void RequireLegacySlot(int slot)（原为 throw）。
static func _require_legacy_slot(slot: int) -> bool:
	if RulesScript.is_legacy_slot(slot):
		return true
	push_error("ArgumentOutOfRangeException: slot")
	return false



static func _combine(a: String, b: String) -> String:
	if a.is_empty():
		return b
	return a + b if a.ends_with("/") else a + "/" + b


static func _file_name(path: String) -> String:
	return path.get_file()


static func _dir_name(path: String) -> String:
	return path.get_base_dir()


static func _dir_file_name(path: String) -> String:
	return path.get_base_dir().get_file()


## Path.GetFullPath：res:///user:// 已是引擎级绝对路径；其它（相对路径）冻结为 OS 绝对路径。
static func _full_path(path: String) -> String:
	return path if path.contains("://") else ProjectSettings.globalize_path(path)


static func _create_directory(path: String) -> bool:
	if path.is_empty():
		return false
	return DirAccess.make_dir_recursive_absolute(path) == OK


static func _copy(source: String, destination: String, overwrite: bool) -> bool:
	if not overwrite and (FileAccess.file_exists(destination) or DirAccess.dir_exists_absolute(destination)):
		push_warning("Copy target already exists: " + destination)
		return false
	return DirAccess.copy_absolute(source, destination) == OK


static func _move(source: String, destination: String) -> bool:
	return DirAccess.rename_absolute(source, destination) == OK


static func _remove(path: String) -> bool:
	return DirAccess.remove_absolute(path) == OK


static func _write_all_bytes(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write " + path + ": " + error_string(FileAccess.get_open_error()))
		return false
	file.store_buffer(bytes)
	var failed := file.get_error() != OK
	file = null
	return not failed


static func _write_all_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not write " + path + ": " + error_string(FileAccess.get_open_error()))
		return false
	file.store_string(text) # UTF-8 无 BOM == new UTF8Encoding(false)
	var failed := file.get_error() != OK
	file = null
	return not failed


static func _read_all_text(path: String) -> Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return [false, "", "Could not read " + path + ": " + error_string(FileAccess.get_open_error())]
	var text := file.get_as_text()
	var failed := file.get_error()
	file = null
	if failed != OK:
		return [false, "", "Could not read " + path + ": " + error_string(failed)]
	return [true, text, ""]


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


static func _directories(dir: String) -> Array:
	var result: Array = []
	var access := DirAccess.open(dir)
	if access == null:
		return result
	access.list_dir_begin()
	var entry: String = access.get_next()
	while entry != "":
		if access.current_is_dir():
			result.append(entry)
		entry = access.get_next()
	access.list_dir_end()
	result.sort()
	return result


static func _last_write_ticks(path: String) -> int:
	var seconds := FileAccess.get_modified_time(path)
	if seconds <= 0:
		return 0
	return seconds * TICKS_PER_SECOND + UNIX_EPOCH_TICKS


static func _set_last_write_ticks(_path: String, _ticks: int) -> void:
	pass


## Guid.NewGuid().ToString("N")（32 位小写十六进制）。
static func _new_guid_n() -> String:
	if _crypto == null:
		_crypto = Crypto.new()
	var bytes: PackedByteArray = _crypto.generate_random_bytes(16)
	if bytes.size() != 16:
		var fallback := PackedByteArray()
		fallback.resize(16)
		for i in range(16):
			fallback[i] = randi() & 255
		bytes = fallback
	return bytes.hex_encode()


## Guid.TryParseExact(s, "N", out _)：恰 32 个十六进制字符（大小写均可）。
static func _is_guid_n(value: String) -> bool:
	return value.length() == 32 and value.is_valid_hex_number(false)


## DateTime.UtcNow.ToString("o")（往返式 UTC 时间戳；7 位小数由微秒×10 得到）。
static func _now_round_trip() -> String:
	var now: Variant = Time.get_datetime_dict_from_system(true)
	return "%04d-%02d-%02dT%02d:%02d:%02d.%07dZ" % [int(now.year), int(now.month), int(now.day),
		int(now.hour), int(now.minute), int(now.second), (Time.get_ticks_usec() % 1000000) * 10]


## new UTF8Encoding(false).GetBytes(JsonUtility.ToJson(x, true))
static func _json_bytes(data: Dictionary) -> PackedByteArray:
	return JSON.stringify(data, "    ").to_utf8_buffer()


static func _read_marker(text: String):
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return null
	return Marker.from_dict(parsed)
