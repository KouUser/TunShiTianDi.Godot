extends SceneTree

var failures := 0

func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)


func _initialize() -> void:
	print("== TX: ROM 文本排版 + 宋体位图字体冒烟 ==")
	var t0 := Time.get_ticks_msec()
	var db = RomDatabase.load_data()
	_check(db != null, "RomDatabase.Load()")
	if db == null:
		print("SMOKE TX FAILED failures=1 (数据库加载失败)")
		quit(1)
		return
	SongUiFont.database = db
	var fmt := RomTextFormatter.new(db)

	_check(RomTextFormatter.is_formatting_helper(0x8262) and RomTextFormatter.is_formatting_helper(0x9000)
			and RomTextFormatter.is_formatting_helper(0xA1D0) and RomTextFormatter.is_formatting_helper(0xA1D4)
			and RomTextFormatter.is_formatting_helper(0x91B1) and RomTextFormatter.is_formatting_helper(0x9F24)
			and RomTextFormatter.is_formatting_helper(0xB445) and RomTextFormatter.is_formatting_helper(0xB45D),
		"IsFormattingHelper 白名单命中")
	_check(not RomTextFormatter.is_formatting_helper(0x8263) and not RomTextFormatter.is_formatting_helper(0xB446)
			and not RomTextFormatter.is_formatting_helper(0x0000),
		"IsFormattingHelper 白名单外拒绝")

	# ---- 2. 真实 dialogue #0（汉化后纯文本 "那里没有人"）：格式化为恒等 ----
	var d0 = db.dialogue(0)
	var f0: String = fmt.format(d0, null)
	print("   d0=[", d0.text.replace("\n", "<LF>"), "] → [", f0.replace("\n", "<LF>"), "]")
	_check(f0 == "那里没有人" and fmt.diagnostics.size() == 0, "Format(d0)==那里没有人，0 诊断")

	_check(fmt.measure(f0) == 80, "Measure(d0)==80（5 字×16）")
	var p0: Array = fmt.paginate_portrait(f0, false)
	_check(p0.size() == 1, "Paginate(d0)==1 页")
	_check(String(p0[0]).replace("\n", "").substr(0, 12) == "那里没有人", "首页前 12 字（d0 仅 5 字）")
	var wrapped: Array = fmt.wrap_text(f0, 32)
	_check(wrapped.size() == 3 and String(wrapped[0]) == "那里" and String(wrapped[1]) == "没有"
			and String(wrapped[2]) == "人", "Wrap(宽32)==[那里,没有,人]（32px=2 字/行 手推）")

	# ---- 4. 真实 dialogue #6 "得到了<F8:6282>"：$8262 拾取道具 helper ----
	var d6 = db.dialogue(6)
	var f6: String = fmt.format(d6, null)  # 默认上下文：acquired=-1 → Unknown 保留 token
	_check(f6 == "得到了<F8:6282>" and fmt.diagnostics.size() == 1
			and String(fmt.diagnostics[0].token) == "<F8:6282>",
		"Format(d6) 默认上下文 → 保留 token + 1 诊断")
	var ctx6 := RomTextContext.new()
	ctx6.item_id = 5
	ctx6.acquired_amount = 100
	var f6b: String = fmt.format(d6, null, ctx6)
	print("   d6(拾取金100)=[", f6b, "] diag=", fmt.diagnostics.size())
	_check(f6b == "得到了金100" and fmt.diagnostics.size() == 0,
		"Format(d6,itemId=5,amount=100)==得到了金100（道具表查询+十进制入账）")

	# ---- 5. 真实 dialogue #9 "<F5>没有道具\n"：$4A 角色名注入 ----
	var d9 = db.dialogue(9)
	var f9: String = fmt.format(d9, null)
	_check(f9 == "<F5>没有道具\n" and fmt.diagnostics.size() == 1,
		"Format(d9) 无 actorId → 保留 <F5> + 1 诊断")
	var ctx9 := RomTextContext.new()
	ctx9.actor_id = 1
	var f9b: String = fmt.format(d9, null, ctx9)
	print("   d9(actor1=海贼)=[", f9b.replace("\n", "<LF>"), "]")
	_check(f9b == "海贼没有道具\n" and fmt.diagnostics.size() == 0 and not f9b.contains("<F5>"),
		"Format(d9,actorId=1)==海贼+正文（F5→$4A 角色名，行尾\\n 保留）")

	# ---- 6. 真实 dialogue #129（陶谦长白，5 次 \f 换页）：分页行数/首页前 12 字 ----
	# 5 个正文段（各 3 行 ≤4 行/页）+ 尾随 \f → 第 6 页空串 = 6 页。
	var d129 = db.dialogue(129)
	var f129: String = fmt.format(d129, null)
	var want129 := "玄德啊，听著！\n当今黄巾作乱\n民不聊生\f既然你身上\n流著皇室的血\n就应当平定乱世" + \
		"\f由此向西不远处\n有座陶谦大人的\n城池\f听说那里正在招募\n讨伐黄巾贼的\n义军" + \
		"\f你们也加入义军\n和陶谦大人\n并肩作战吧\f"
	_check(f129 == want129 and fmt.diagnostics.size() == 0, "Format(d129) 恒等投影（FC→\\f、删「）")
	var pages: Array = fmt.paginate_portrait(f129, false)
	print("   d129 页数=", pages.size(), " 首页行数=", String(pages[0]).count("\n") + 1)
	_check(pages.size() == 6, "Paginate(d129)==6 页（5 正文段 + 尾随\\f 空页）")
	_check(String(pages[0]).count("\n") == 2, "首页 3 行（3 行 ≤ linesPerPage=4）")
	_check(String(pages[0]) == "玄德啊，听著！\n当今黄巾作乱\n民不聊生", "首页全文逐字一致")
	_check(String(pages[0]).replace("\n", "").substr(0, 12) == "玄德啊，听著！当今黄巾作", "首页前 12 字手推一致")
	_check(String(pages[4]) == "你们也加入义军\n和陶谦大人\n并肩作战吧" and String(pages[5]) == "",
		"末正文页/尾随空页一致")

	# ---- 7. 度量：位图推进量（源 Advance L209-216）----
	_check(fmt.advance(32) == 8 and fmt.advance(0x3000) == 16 and fmt.advance(49) == 8
			and fmt.advance(23376) == 16 and fmt.measure("123") == 24 and fmt.measure("字\n字") == 16,
		"Advance/Measure：空格8 全角空格16 数字8 CJK16 行取最宽")

	# ---- 8. SongUiFont：双图集字模测量（host 32 列 / reference 64 列）----
	var atlas := SongUiFont.ensure_atlas()
	_check(atlas != null and atlas.width == 512 and atlas.height == 800, "font.png 解码 512×800")
	var ref_img := SongUiFont.ensure_reference_image()
	_check(ref_img != null and ref_img.get_width() == 1024 and ref_img.get_height() == 1936,
		"reference_font.png 直解 1024×1936")
	_check(SongUiFont.glyph_atlas_kind(23376) == 1 and SongUiFont.glyph_atlas_kind(49) == 0
			and SongUiFont.glyph_atlas_kind(32) == 0 and SongUiFont.glyph_atlas_kind(12288) == -1,
		"图集路由：字=reference(1)、'1'/空格=host(0)、全角空格无字模行=-1（advance 特判 16）")
	var adv: int = SongUiFont.glyph_advance(23376)  # "字"
	var ext: Vector2i = SongUiFont.glyph_pixel_extents(23376)
	var ext1: Vector2i = SongUiFont.glyph_pixel_extents(49)
	print("   字(U+5B57) adv=", adv, " 墨迹=", ext, " cell=", SongUiFont.glyph_cell(23376),
		" | '1' 墨迹=", ext1, " cell=", SongUiFont.glyph_cell(49))
	_check(adv > 0 and adv == 16, "字模 advance 表值 >0（==16）")
	_check(ext.x > 0 and ext.y > 0, "reference 图集 64 列公式量得墨迹宽/高 >0（字）")
	_check(ext1.x > 0 and ext1.y > 0 and SongUiFont.glyph_cell(49) == Vector2i(16, 768),
		"host font.png 量得墨迹 >0（'1' 32 列 cell=(16,768)）")

	# ---- 9. SongUiFont：DrawText → BlendTextPixel 光栅进 oracle 缓冲 ----
	var scr := PixelScreen.new()
	scr.clear(Color8(0, 0, 0, 255))
	scr.draw_text("字", 10, 20, 16, 16, SongUiFont.BODY_SIZE, SongUiFont.white)
	_check(scr.commands.size() == 1, "DrawText 命令入列")
	var ink := _ink_count(scr, 10, 20, 26, 36)
	scr.draw_text("1", 100, 20, 8, 16, SongUiFont.BODY_SIZE, SongUiFont.white)
	var ink_host := _ink_count(scr, 100, 20, 108, 36)
	print("   光栅墨点：reference 字=", ink, " host 数字'1'=", ink_host)
	_check(ink > 0, "位图字模经 BlendTextPixel 写入像素（墨点>0）")
	_check(ink_host > 0, "host 数字字模（font.png 32 列）光栅墨点>0")

	# ---- 10. FrozenTextFrame：快照→Append→owner 掩码→裁剪光栅 ----
	var cap := PixelScreen.new()
	cap.capture_frozen_text = true
	cap.clear(Color8(0, 0, 0, 255))
	cap.draw_text("字", 10, 20, 16, 16, SongUiFont.BODY_SIZE, SongUiFont.white)
	var snap: FrozenTextSnapshot = cap.copy_frozen_text()
	_check(snap != null and snap.labels.size() == 1 and snap.canvas_width == 256, "CopyFrozenText 快照")
	var frame := FrozenTextFrame.new()
	_check(frame.append(snap) == 0 and frame.labels.size() == 1, "Append 前计数/入列")
	_check(frame.labels[0].frozen_text_owner == 1 and frame.labels[0].x == 10
			and not frame.labels[0] == snap.labels[0], "owner=id+1 / clone 副本")
	frame.copy_owner(snap, 0, 12, 22)
	_check(frame.has_visible_cells and frame.owns_pixel(1, 12, 22) and not frame.owns_pixel(0, 12, 22)
			and not frame.owns_pixel(1, 0, 0), "CopyOwner/OwnsPixel（含 MaskIndex 底向上映射）")
	for yy in range(20, 36):
		for xx in range(10, 26):
			frame.copy_owner(snap, 0, xx, yy)
	var cap2 := PixelScreen.new()
	cap2.clear(Color8(0, 0, 0, 255))
	frame.rasterize_for_capture(cap2)
	var ink2 := _ink_count(cap2, 10, 20, 26, 36)
	print("   冻结帧光栅墨点=", ink2)
	_check(ink2 > 0 and ink2 == ink, "RasterizeForCapture 裁剪光栅 == 直接光栅（同可见像素）")
	frame.clear(300)
	_check(frame.canvas_width == 300 and frame.append(snap) == 0
			and frame.labels[0].x == 32 and not frame.owns_pixel(1, 12, 22),
		"Clear(300)+Append：padding=(300-256)/2=22 → X=32，掩码已清")

	# ---- 11. FrozenTextMesh（uGUI→UIVertex 数组纯几何）----
	var mesh := FrozenTextFrame.FrozenTextMesh.new()
	mesh.owner_id = 5
	_check(mesh.owner_id == 5 and mesh.vertices_dirty, "OwnerId setter（SetVerticesDirty 标志）")
	var mverts: Array = [UIVertex.new()]
	mverts[0].uv1 = Vector2(9, 9)
	mesh.modify_mesh(mverts)
	_check(mverts[0].uv1.x == 5.0 and mverts[0].uv1.y == 9.0, "ModifyMesh：uv1.x=ownerId、y 不动")

	# ---- 12. PixelTextOutline 描边几何（steps=2 → 9 块×4 顶点，手推坐标）----
	var outline := PixelTextOutline.new()
	outline.effect_color = Color8(0, 0, 0, 255)
	outline.set_scale(1.0, 2.0)
	_check(outline.steps == 2 and outline.effect_distance == Vector2.ONE, "SetScale：ceil(2)=2 步")
	var verts: Array = []
	for p in [Vector2(0, 0), Vector2(8, 0), Vector2(8, 16), Vector2(0, 16)]:
		var u := UIVertex.new()
		u.position = p
		u.color = Color8(255, 255, 255, 255)
		verts.append(u)
	outline.modify_mesh(verts)
	var black := Color8(0, 0, 0, 255)
	var white := Color8(255, 255, 255, 255)
	_check(verts.size() == 36, "顶点流 4 → 4×(4向×2步+1)=36")
	_check(verts[0].position == Vector2(-0.5, 0) and verts[0].color.is_equal_approx(black), "步1 左半像素")
	_check(verts[4].position == Vector2(0.5, 0) and verts[8].position == Vector2(0, 0.5)
			and verts[12].position == Vector2(0, -0.5), "步1 右/上/下半像素（叠加块）")
	_check(verts[16].position == Vector2(-1, 0) and verts[20].position == Vector2(1, 0)
			and verts[24].position == Vector2(0, 1) and verts[28].position == Vector2(0, -1),
		"步2 四向外缘整像素")
	_check(verts[32].position == Vector2(0, 0) and verts[32].color.is_equal_approx(white),
		"末块=原形原色（后画盖顶，源 ApplyShadowZeroAlloc 语义）")

	# ---- 13. CompactLabels ----
	var lab := PixelScreen.new()
	lab.clear(Color8(0, 0, 0, 255))
	CompactLabels.draw_sp(lab, 0, 0)
	CompactLabels.draw_msp(lab, 0, 0)
	CompactLabels.draw_soldier(lab, 0, 0)
	var texts := ""
	for c in lab.commands:
		texts += c.text + ","
	_check(texts == "S,P,M,S,P,兵," and lab.commands[0].font_size == SongUiFont.COMPACT_SIZE,
		"DrawSp/Msp/Soldier 命令流 S,P | M,S,P | 兵（CompactSize=9）")
	var pat := CompactLabels.chr_pattern(0xF5)
	_check(pat.size() == 16 and pat[1] == 0x42 and pat[7] == 0x42 and pat[8] == 0,
		"ChrPattern(M) 16B：前 8 行点阵 + 后 8B 0 填充")
	_check(CompactLabels.chr_pattern(0x7F)[2] == 0x7E, "ChrPattern(兵) 第三行 0x7E")
	var art = RomArt.new(db)
	var sp := PixelScreen.new()
	sp.clear(Color8(0, 0, 0, 255))
	CompactLabels.draw_sp_in_border(sp, art, 80, 112, 96, 123)
	print("   DrawSpInBorder 命令数=", sp.commands.size(), " 首个=", sp.commands[0].x, "/", sp.commands[0].width)
	_check(art.measure("123") == 24, "RomArt.Measure(123)==24（数字 8px）")
	_check(sp.commands.size() == 6 and sp.commands[0].x == 100 and sp.commands[0].width == 56,
		"SP 边框行：黑底(100,56)+SP 2+数字 3 = 6 命令（labelX=80+(96-48)/2=104）")

	print("耗时 ", Time.get_ticks_msec() - t0, " ms")
	print("SMOKE TX " + ("OK" if failures == 0 else "FAILED failures=" + str(failures)))
	quit(0 if failures == 0 else 1)


## 统计 [x0,x1)×[y0,y1) 内非全黑像素数。
func _ink_count(screen: PixelScreen, x0: int, y0: int, x1: int, y1: int) -> int:
	var count := 0
	for yy in range(y0, y1):
		for xx in range(x0, x1):
			var c: Color = screen.pixels[yy * screen.canvas_width + xx]
			if c.r8 > 0 or c.g8 > 0 or c.b8 > 0:
				count += 1
	return count
