# SoundRules/SequelTacticAudio 编号抽核、GameAudio 状态机（Track/Jingle/
# heldUntil/循环标志/intro 切换 token/Effect 折叠计数）。headless（Dummy 驱动）下
# play() 允许 no-op、finished 不触发，故只断言与设备无关的状态量。
# 运行：Godot --headless --path <proj> -s res://tests/unit/audio/audio_selfcheck.gd
# 注：日志中的两条 "Missing decoded ROM audio resource"/"ArgumentNullException" ERROR
# 为缺失文件路径与 null state 的刻意负例（各应只出现一次）。
extends SceneTree

const GameAudioScript := preload("res://game/audio/game_audio.gd")
const RulesScript := preload("res://game/audio/sound_rules.gd")
const TacticAudioScript := preload("res://game/audio/sequel_tactic_audio.gd")

var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok  ", label)
	else:
		failures += 1
		push_error("FAIL: " + label)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame # 让 add_child 的节点真正进树（play() 要求在树内）

	# ---- GameAudio 实例（_ready：2 音乐播放器 + 8 音效池）----
	GameplaySettings.settings = GameplaySettings.SettingsData.new()
	var audio := GameAudioScript.new()
	get_root().add_child(audio)
	_check(introduction_count(audio) == 10 and is_equal_approx(db_to_linear(audio.introduction.volume_db), 0.72)
		and is_equal_approx(audio.looping.volume_db, audio.introduction.volume_db)
		and audio.effects.all(func(p): return is_equal_approx(db_to_linear(p.volume_db), 0.85)),
		"音乐首遍和循环均为 72%，八个音效声道均为 85%")
	var master := AudioServer.get_bus_index(&"Master")
	_check(AudioServer.get_bus_effect_count(master) > 0 and AudioServer.is_bus_effect_enabled(master, 0)
		and AudioServer.get_bus_effect(master, 0) is AudioEffectHardLimiter
		and AudioServer.get_bus_effect(master, 0).ceiling_db <= -1.0, "混音峰值限制")

	audio._ensure_catalog()
	var catalog: Dictionary = audio._catalog
	_check(catalog.size() == 51, "目录 tracks=51（32 sfx + 19 music）got=%d" % catalog.size())
	var sfx_count := 0
	var music_count := 0
	var all_resolve := true
	var unique_paths := {}
	for id in catalog:
		var track = catalog[id]
		if track.kind == "sfx":
			sfx_count += 1
		elif track.kind == "music":
			music_count += 1
		else:
			all_resolve = false
		var path: String = audio._music_path(id, false) if track.kind == "music" else audio._effect_path(id)
		if not ResourceLoader.exists(path):
			all_resolve = false
			push_error("catalog path missing: " + path)
		unique_paths[path] = true
		if track.kind == "music" and track.intro_resource != "":
			var intro_path: String = audio._music_path(id, true)
			if not ResourceLoader.exists(intro_path):
				all_resolve = false
				push_error("catalog intro missing: " + intro_path)
			unique_paths[intro_path] = true
	_check(sfx_count == 32 and music_count == 19, "kind 计数 sfx=32 music=19")
	_check(all_resolve and unique_paths.size() == 55,
		"id→文件映射 51 条全可解析、去重后 55 个文件（21 sfx+30 曲/前奏+4 单发，=catalog files[] 数）got=%d" % unique_paths.size())
	var samples := {0x00: "Rom/Audio/sfx_00", 0x07: "Rom/Audio/sfx_07", 0x14: "Rom/Audio/sfx_14",
		0x20: "Rom/Audio/music_20", 0x22: "Rom/Audio/music_22", 0x2D: "Rom/Audio/music_2d",
		0x2F: "Rom/Audio/music_2f", 0x32: "Rom/Audio/music_32"}
	var sample_ok := true
	for id in samples:
		var track = catalog[id]
		if track.resource != samples[id] or track.hex != ("%02X" % id):
			sample_ok = false
			push_error("mapping mismatch id=%02x got=%s" % [id, track.resource])
	_check(sample_ok, "id→资源抽样 8 条（hex 字段=大写两位，resource=Rom/Audio/*_xx）")
	_check(catalog[0x22].intro_resource == "Rom/Audio/music_22_intro"
		and catalog[0x2F].intro_resource == "" and audio._music_path(0x2F, true) == "",
		"intro 双轨：0x22 有 *_intro；0x2F introResource=\"\" → 不尝试 load（静默）")
	var alias_ok := true
	for id in range(0x15, 0x20):
		if catalog[id].alias_of != id - 0x10 or catalog[id].resource != catalog[id - 0x10].resource:
			alias_ok = false
	_check(alias_ok, "音效别名 0x15..0x1F ≡ C# 折叠 -0x10（aliasOf/resource 与折叠一致）")
	var loop_ok := true
	for id in range(0x20, 0x33):
		if catalog[id].loop != (id <= 0x2E):
			loop_ok = false
	_check(loop_ok, "目录 loop 标志 == C# 规则 0x20..0x2E 循环、0x2F..0x32 不循环")

	# ---- AudioStream 加载（load 成功 + 时长对 catalog）----
	var m20: AudioStreamOggVorbis = load("res://assets/resources/Rom/Audio/music_20.ogg")
	var m20i: AudioStreamOggVorbis = load("res://assets/resources/Rom/Audio/music_20_intro.ogg")
	var s07: AudioStreamWAV = load("res://assets/resources/Rom/Audio/sfx_07.wav")
	var skill: AudioStreamMP3 = load("res://assets/resources/Rom/Audio/Tactics2/skill.mp3")
	_check(m20 != null and abs(m20.get_length() - 36.208020833333336) < 0.001
		and m20i != null and abs(m20i.get_length() - 36.74135416666667) < 0.001,
		"music_20(_intro).ogg 加载 + 时长=catalog(36.208/36.741s)")
	_check(s07 != null and abs(s07.get_length() - 0.56575) < 0.0001, "sfx_07.wav 0.56575s")
	# 4.8 报告整帧时长。此文件的 Info 标签记录了首尾 576 和 792 个填充采样。
	const SKILL_PADDING_SECONDS := (576.0 + 792.0) / 22050.0
	_check(skill != null and not skill.loop
		and abs(skill.get_length() - SKILL_PADDING_SECONDS - 0.8) < 0.0001,
		"skill.mp3 扣除编码填充后为 0.8 秒，默认不循环")

	_check(RulesScript.TITLE_MUSIC == 0x22 and RulesScript.RECORD_MENU_MUSIC == 0x20
		and RulesScript.VICTORY_MUSIC == 0x2F and RulesScript.DEFEAT_MUSIC == 0x30
		and RulesScript.INN_MUSIC == 0x31 and RulesScript.LEVEL_UP_MUSIC == 0x32
		and RulesScript.ENDING_MUSIC == 0x2D,
		"常量 5+ 抽核：22/20/2F/30/31/32/2D")
	_check(RulesScript.effect(RulesScript.SoundCue.TEXT_GLYPH) == 0x07
		and RulesScript.effect(RulesScript.SoundCue.FIELD_ESCAPE_ANIMATION) == 0x13,
		"Effect(cue)：TextGlyph=07、FieldEscapeAnimation=13（0x12 空洞保留）")
	_check(RulesScript.canonical_effect(0x17) == 0x07 and RulesScript.canonical_effect(0x14) == 0x14
		and RulesScript.canonical_effect(0x20) == -1 and RulesScript.canonical_effect(-1) == -1,
		"CanonicalEffect：折叠 + 越界 -1")
	_check(RulesScript.attack(0, false) == 0 and RulesScript.attack(0, true) == 1
		and RulesScript.attack(1, false) == 2 and RulesScript.attack(1, true) == 3
		and RulesScript.tactic_result(true) == 0x04 and RulesScript.tactic_result(false) == 0x06
		and RulesScript.unit_defeated(0) == 0x05 and RulesScript.unit_defeated(1) == -1,
		"Attack/TacticResult/UnitDefeated 编号表")
	_check(RulesScript.should_play_blocked_movement(32) and not RulesScript.should_play_blocked_movement(33)
		and RulesScript.should_play_text_glyph(2) and not RulesScript.should_play_text_glyph(3),
		"16 帧/2 帧节拍门（&15 / &1）")
	_check(RulesScript.world_music_raw(0x05, 0, 3, true) == 0x21
		and RulesScript.world_music_raw(0x7F, 0, 3, false) == 0x20
		and RulesScript.world_music_raw(0x05, 0, 6, false) == 0x28
		and RulesScript.world_music_raw(0x05, 0, 5, false) == 0x27
		and RulesScript.world_music_raw(0x05, 3, 1, false) == 0x2C
		and RulesScript.world_music_raw(0x05, 9, 1, false) == 0x29
		and RulesScript.world_music_raw(0x05, -2, 1, false) == 0x27,
		"WorldMusicRaw：特殊剧情21/初始城20/后期28/category 表+钳制")
	var st := GameState.new()
	st.place = 0x7F
	_check(RulesScript.world_music(st, 3) == 0x20, "WorldMusic(state)：place=0x7F → 20")
	st.place = 5
	st.story_phase = 1
	_check(RulesScript.world_music(st, 3) == 0x2C, "WorldMusic(state)：cat3 → 2C")
	st.story_phase = 6
	_check(RulesScript.world_music(st, 0) == 0x28, "WorldMusic(state)：cat0+phase6 → 28")
	st.set_flag(CampaignContracts.CampaignFlags.story_bit(0x1D), true)
	_check(RulesScript.world_music(st, 0) == 0x21, "WorldMusic(state)：StoryBit(0x1D) → 21")
	_check(GameAudioScript.world_track(st, 0) == 0x21, "GameAudio.WorldTrack 转发 = 21")
	_check(RulesScript.world_music(null, 0) == -1, "WorldMusic(null) → -1（C# ArgumentNullException→push_error）")

	# ---- SequelTacticAudio 抽核 ----
	var cue := TacticAudioScript.SequelTacticCue
	_check(TacticAudioScript.cast(0) == cue.NONE and TacticAudioScript.cast(0x0B) == cue.NONE
		and TacticAudioScript.cast(SanguowaiTactics.REVIVAL) == cue.NONE
		and TacticAudioScript.cast(0x41) == cue.SKILL, "Cast：治疗/复活/无效→None，其余→Skill")
	_check(TacticAudioScript.target(3) == cue.FIRE and TacticAudioScript.target(6) == cue.WATER
		and TacticAudioScript.target(0x0C) == cue.HEAL and TacticAudioScript.target(0x4B) == cue.STONE
		and TacticAudioScript.target(0x6F) == cue.ATTACK_PLAYER
		and TacticAudioScript.target(0x74) == cue.RESURRECT
		and TacticAudioScript.target(0x55) == cue.NONE, "Target：火/水/治疗/木/玩家受击/复活/None")
	_check(TacticAudioScript.target_frame(6) == 38 and TacticAudioScript.target_frame(8) == 8,
		"TargetFrame：水一/水二 ApproachTicks(8)+30")
	_check(TacticAudioScript.field(0x1D) == cue.SUO_DI and TacticAudioScript.field(0x0B) == cue.HEAL
		and TacticAudioScript.field(SanguowaiTactics.REVIVAL) == cue.HEAL
		and TacticAudioScript.field(SanguowaiTactics.SMOKE) == cue.HEAL
		and TacticAudioScript.field(SanguowaiTactics.DETOX) == cue.HEAL
		and TacticAudioScript.field(0x41) == cue.NONE, "Field：缩地/治疗/复活/烟盾/杀毒")
	_check(TacticAudioScript.SequelTacticCue.keys()[7] == "ATTACK_PLAYER"
		and TacticAudioScript.SequelTacticCue.keys()[8] == "SUO_DI",
		"枚举名=Tactics2 文件名（键序=值序）")
	var tactics_ok := true
	for cue_name in TacticAudioScript.SequelTacticCue.keys():
		if cue_name == "NONE":
			continue
		if not ResourceLoader.exists("res://assets/resources/Rom/Audio/Tactics2/" + cue_name.to_lower() + ".mp3"):
			tactics_ok = false
	_check(tactics_ok, "Tactics2 技能音 8 个 mp3 全存在")

	# ---- GameAudio 状态机（headless：play() no-op 允许，断言状态量）----
	audio.track(0x99) # 未知曲号忽略
	audio.track(0x1F) # <0x20：忽略
	_check(audio.current_music == -1 and audio.music_start_count(0x22) == 0,
		"Track(未知id)：越界一律忽略，无状态变化")
	audio.track(0x22)
	_check(audio.current_music == 0x22 and audio.music_start_count(0x22) == 1
		and audio._intro_pending == audio._play_token,
		"Track(22)：起播计数 1，intro 排定（token 挂起等 finished 切主循环）")
	var main_loop := audio.looping.stream as AudioStreamOggVorbis
	var intro_stream := audio.introduction.stream as AudioStreamOggVorbis
	_check(main_loop != null and main_loop.loop
		and main_loop != load(audio._music_path(0x22, false)) # stream_for_loop 复制副本，不污染共享资源
		and intro_stream != null and not intro_stream.loop
		and abs(intro_stream.get_length() - 37.273833333333336) < 0.001,
		"循环语义：主循环 stream_for_loop 副本 loop=true、intro 不循环")
	audio.track(0x22) # current==id：不重开
	_check(audio.music_start_count(0x22) == 1, "Track(同id)：current==id 直接返回")
	audio.restart_track(0x22)
	_check(audio.music_start_count(0x22) == 2, "RestartTrack：8800 每次 attract 圈后重播 22（计数 2）")
	audio.jingle(0x2F) # 胜利号：无 intro，直接起主播放器且不循环
	var jingle_stream := audio.looping.stream as AudioStreamOggVorbis
	_check(audio.current_music == 0x2F and jingle_stream != null
		and not jingle_stream.loop and audio._intro_pending == -1
		and audio.music_start_count(0x2F) == 1, "Jingle(2F)：单发不循环、无 intro 直接播")
	audio.track(0x22)
	_check(audio.current_music == 0x2F and audio.music_start_count(0x22) == 2,
		"Jingle heldUntil：jingle 未播完前 Track 被挡（C# 同款）")
	audio.stop_music()
	_check(audio.current_music == -1 and audio.looping_clip != null,
		"StopMusic：current=-1；looping.clip 引用保留（C# 不清 clip）")
	audio.jingle(-1)
	_check(audio.current_music == -1 and audio.held_until > Time.get_ticks_msec() / 1000.0,
		"Jingle(-1)：Play 忽略但 heldUntil=now+旧 looping.clip.length（6.6s）")
	audio.track(0x22)
	_check(audio.current_music == -1 and audio.music_start_count(0x22) == 2,
		"Jingle(-1) 的 heldUntil 同样挡住后续 Track")
	audio.held_until = 0.0 # 模拟 jingle 到时
	audio.track(0x20) # 0x20 有 intro（36.74s）→ 走 intro 通道
	_check(audio.current_music == 0x20 and audio.music_start_count(0x20) == 1
		and audio._intro_pending == audio._play_token, "Track(20)：intro 双轨（music_20_intro）")
	# 两套音乐共享曲号和时间线。来回切换不能复用错误的流，也不能打断音效。
	_check("/FC/" in audio.looping_clip.resource_path, "FC 配乐默认生效")
	var fc_intro := audio.introduction.stream
	var fc_loop := audio.looping.stream
	var effect_path := audio._effect_path(7)
	GameplaySettings.settings.fc_bgm = false
	audio.track(0x20)
	_check(audio.current_music == 0x20 and audio.introduction.stream != fc_intro
		and audio.looping.stream != fc_loop and audio._intro_pending == audio._play_token
		and "/FC/" not in audio.looping_clip.resource_path, "前奏切换后同一曲号使用增强版前奏和循环段")
	audio._on_introduction_finished()
	GameplaySettings.settings.fc_bgm = true
	audio.track(0x20)
	_check(audio.looping.stream == fc_loop and audio._intro_pending == -1
		and audio._effect_path(7) == effect_path, "循环中切回 FC 版不重播前奏，不切换音效")
	var pairs := 0
	for id in range(0x20, 0x33):
		for intro in [false, true]:
			var path := audio._music_path(id, intro)
			if path.is_empty():
				continue
			var fc := load(path) as AudioStreamOggVorbis
			var modern := load(path.replace("/FC/", "/")) as AudioStreamOggVorbis
			_check(fc != null and modern != null and modern != fc
					and absf(fc.get_length() - modern.get_length()) < 0.001, "两版配乐段长一致 " + path.get_file())
			_check(fc != null and modern != null and fc.packet_sequence.sampling_rate == 48000
					and modern.packet_sequence.sampling_rate == 48000,
					"FC 版和增强版均为 48 kHz " + path.get_file())
			pairs += 1
	_check(pairs == 34, "两套配乐各 34 段")
	# 时空错乱的三首曲子在同一个文件里保留前奏和原曲的循环点。
	for row in [[SoundRules.RIFT_PATROL_MUSIC, "03", 5.341875],
			[SoundRules.RIFT_STORY_MUSIC, "05", 6.140416667],
			[SoundRules.RIFT_DECISIVE_MUSIC, "06", 7.3385]]:
		var track_id: int = row[0]
		GameplaySettings.settings.fc_bgm = false
		audio.track(track_id)
		var rift := audio.looping.stream as AudioStreamOggVorbis
		_check(rift != null and rift.resource_path.ends_with("/Rift/music_%s.ogg" % row[1])
			and rift.packet_sequence.sampling_rate == 48000 and rift.loop
			and absf(rift.loop_offset - row[2]) < 0.0001 and rift.get_length() > rift.loop_offset
			and audio._intro_pending == -1, "二代增强版和循环点 " + row[1])
		GameplaySettings.settings.fc_bgm = true
		audio.track(track_id)
		var original := audio.looping.stream as AudioStreamOggVorbis
		_check(original != null and original != rift and original.resource_path.ends_with("/FC2/music_%s.ogg" % row[1])
			and original.loop and absf(original.loop_offset - rift.loop_offset) < 0.0001
			and absf(original.get_length() - rift.get_length()) < 0.0001
			and audio._intro_pending == -1 and audio.current_music == track_id, "二代原声与增强版时间线一致 " + row[1])
		audio.track(track_id)
		_check(audio.music_start_count(track_id) == 2 and audio.looping.stream == original,
			"配乐切换后只换流一次 " + row[1])
	audio.track(0x20)
	_check(audio.introduction.stream == fc_intro and audio.looping.stream == fc_loop,
		"离开时空错乱恢复主线配乐")
	# ---- Effect 折叠 + 计数 ----
	audio.effect(0x07)
	audio.effect(0x17) # 折叠 → 0x07
	audio.effect(0x14)
	audio.effect(0x15) # 折叠 → 0x05
	audio.effect(-1)
	audio.effect(0x20) # 越界忽略
	_check(audio.effect_count(0x07) == 2 and audio.effect_count(0x14) == 1
		and audio.effect_count(0x05) == 1 and audio.effect_count(0x15) == 0
		and audio.effect_count(0x99) == 0,
		"Effect：0x17→07 计数 2、0x15→05、越界/负数忽略")
	# ---- 计策音 ----
	audio.play_tactic(cue.NONE) # None：直接返回
	audio.play_tactic(cue.FIRE)
	audio.play_tactic(cue.ATTACK_PLAYER)
	_check(audio.tactic_clips.has(cue.FIRE) and audio.tactic_clips[cue.FIRE] != null
		and audio.tactic_clips[cue.ATTACK_PLAYER] != null and not audio.tactic_clips.has(cue.NONE),
		"PlayTactic：mp3 加载 + 缓存；None 不入表")
	# ---- 缺资源：push_error 一次 + 静默跳过 ----
	var missing_path: String = "res://assets/resources/Rom/Audio/music_ff.ogg"
	var first = audio._load_stream(missing_path) # 预期：ERROR Missing…（仅这一条）
	var second = audio._load_stream(missing_path) # 预期：静默（failedStreams）
	_check(first == null and second == null and audio._failed_streams.has(missing_path),
		"缺失文件：push_error 一次 + 静默跳过（第二次无新错误日志）")

	# 混音线程在下个缓冲区才释放已停止的播放实例。弱引用不会延长它们的寿命。
	var playing: Array[WeakRef] = []
	for player: AudioStreamPlayer in audio.get_children():
		if player.playing:
			playing.append(weakref(player.get_stream_playback()))
	audio.free()
	var deadline := Time.get_ticks_msec() + 1000
	while playing.any(func(ref: WeakRef) -> bool: return ref.get_ref() != null):
		if Time.get_ticks_msec() >= deadline:
			_check(false, "停止播放后混音线程未释放音频流")
			break
		await process_frame
	print("SMOKE AU " + ("OK" if failures == 0 else "FAILED failures=" + str(failures)))
	quit(0 if failures == 0 else 1)


func introduction_count(audio) -> int:
	var n := 0
	for child in audio.get_children():
		if child is AudioStreamPlayer:
			n += 1
	return n
