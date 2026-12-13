## 0D:88D0 + 固定EF38 标题光栅算术的端口：唯一输入是原96字节89C3 程序参数表，
## 5 次竖屏计数器复位与名表切换换算成静态美术 UV 条带；运行时不跑 CPU/PPU/逐帧图像。
##
##       merged = segments[last]; merged.Height++; segments[last] = merged;
##   那是"取副本→改副本→写回"，等价于引用语义下的 segments[last].Height += 1
##   （最终字段值完全一致），故本端口直接原地自增。
##     SourceCountdown 的 ArgumentOutOfRangeException → push_error + 返回 -1；
##     Build 的 ArgumentException（packed 长度非96）→ push_error + 返回 []。
##     packed == null 在 GDScript 里类型层面不可能（参数是 PackedByteArray），
## - Array.Sort(events, CompareEvents) → events.sort_custom(...)。这里 20 个事件的
##   Time 天然严格递增（delay ≥ 28 ⇒ highWrite > time，lowWrite = highWrite+33，
##   restore = lowWrite+21，下一段 time = restore + 881*3），排序是恒等操作，
##   两者"都不稳定"也无影响。
##   用 `/` + `@warning_ignore("integer_division")`（time 恒非负，向零截断一致）。
## - byte[] → PackedByteArray；`packed[i] >> 4`、`packed[i] & 15` 逐字节照抄。

class_name TitleRasterRules
extends RefCounted

const STAGE_COUNT: int = 32
const TICKS_PER_STAGE: int = 4
const WIDTH: int = 256
const HEIGHT: int = 240
const REQUIRED_PARAMETER_BYTES: int = STAGE_COUNT * 3
# EF53 的首个源写入发生在可见扫描线40 的 dot95..105，取决于被打断的6502 指令；
# dot100 在全部32 个已验证源关卡里都给出同一张整数源画面。
const FIRST_WRITE_SCANLINE: int = 40
const FIRST_WRITE_DOT: int = 100
const DOTS_PER_SCANLINE: int = 341
# 源标题属性：所有非黑 BG palette0 美术都在80 以上；A5=FE 在本特效期间压制
# BG palette1（TM/START/版权行）。
const LOGO_PALETTE_BOTTOM: int = 80


## 坐标是 original256x240 左上角像素，不含 Unity / 录像帧类型。
class TitleRasterSegment extends RefCounted:
	var source_x: int = 0
	var source_y: int = 0
	var x: int = 0
	var y: int = 0
	var width: int = 0
	var height: int = 0

	func clone() -> TitleRasterSegment:
		var copy := TitleRasterSegment.new()
		copy.source_x = source_x
		copy.source_y = source_y
		copy.x = x
		copy.y = y
		copy.width = width
		copy.height = height
		return copy

	func _to_string() -> String:
		return "Segment(src=%d,%d dst=%d,%d %dx%d)" % [source_x, source_y, x, y, width, height]


## 成员与之同名：「The member "Time" shadows a native class」）；其余字段名逐字保留。
class RasterEvent extends RefCounted:
	var line: int = 0
	var raster_time: int = 0
	var kind: int = 0
	var value: int = 0
	var invalidate: bool = false


## 源: public static int SourceCountdown(int stage)。
static func source_countdown(stage: int) -> int:
	if stage < 0 or stage >= STAGE_COUNT:
		push_error("ArgumentOutOfRangeException: stage")
		return -1
	return STAGE_COUNT - 1 - stage


## 源: public static TitleRasterSegment[] Build(byte[] packed, int stage)。
## stage0 对应源倒计时31；stage31 对应倒计时0。在4-tick 关卡切换时调用一次，
## 之后复用这些矩形。
static func build(packed: PackedByteArray, stage: int) -> Array:
	if packed.size() != REQUIRED_PARAMETER_BYTES:
		push_error("ArgumentException: Original89C3 raster parameters must contain96 bytes. (packed)")
		return []
	var countdown := source_countdown(stage)
	if countdown < 0:
		return [] # SourceCountdown 已报错
	var offset: int = countdown * 3
	var events: Array = []
	var time: int = FIRST_WRITE_SCANLINE * DOTS_PER_SCANLINE + FIRST_WRITE_DOT
	for strip in range(5):
		var parameter: int = 0
		if strip == 0:
			parameter = packed[offset] >> 4
		elif strip == 1:
			parameter = packed[offset] & 15
		elif strip == 2:
			parameter = packed[offset + 1] >> 4
		elif strip == 3:
			parameter = packed[offset + 1] & 15
		else:
			parameter = packed[offset + 2] >> 4
		# 计算EF53,EF6F,EF77,EF7C 之间的真实6502 周期数。
		var delay: int = 28 + 5 * parameter if countdown == 0 else 86 * countdown + 26 + 5 * parameter
		var high_write: int = time + delay * 3
		var low_write: int = high_write + 11 * 3
		var restore: int = low_write + 7 * 3
		events.append(event(time, 0, 1, true))
		# 首次2006 改写页锁存；当前8px 预取行存活到 fineY 回绕或地址写完成。
		events.append(event(high_write, 0, 0, false))
		# 20A0/20C0/20E0/2100/2120 含 fineY2，故 42+8i。
		events.append(event(low_write, 1, 42 + strip * 8, true))
		events.append(event(restore, 0, 0, true))
		time = restore + 881 * 3
	events.sort_custom(func(left, right): return left.raster_time < right.raster_time)
	var segments: Array = []
	var event_index := 0
	var source_y := 0
	var page := 0
	var fetched_page := 0
	var invalidate := true
	for y in range(HEIGHT):
		while event_index < events.size() and events[event_index].line == y:
			var value = events[event_index]
			event_index += 1
			invalidate = invalidate or value.invalidate
			if value.kind == 0:
				page = value.value
			else:
				source_y = value.value
				page = 0
		if invalidate or (source_y & 7) == 0:
			fetched_page = page
			invalidate = false
		if fetched_page == 0 and source_y >= 0 and source_y < LOGO_PALETTE_BOTTOM:
			var last: int = segments.size() - 1
			if last >= 0 and segments[last].y + segments[last].height == y \
					and segments[last].source_y + segments[last].height == source_y:
				segments[last].height += 1
			else:
				var segment := TitleRasterSegment.new()
				segment.source_x = 0
				segment.source_y = source_y
				segment.x = 0
				segment.y = y
				segment.width = WIDTH
				segment.height = 1
				segments.append(segment)
		source_y += 1
	return segments


## 源: static RasterEvent Event(int time, int kind, int value, bool invalidate)。
static func event(time: int, kind: int, value: int, invalidate: bool) -> RasterEvent:
	var event := RasterEvent.new()
	event.raster_time = time
	# GDScript 无整除运算符：用 `/` + 显式忽略整数除法告警（time 恒非负，
	@warning_ignore("integer_division")
	event.line = time / DOTS_PER_SCANLINE + 1
	event.kind = kind
	event.value = value
	event.invalidate = invalidate
	return event
