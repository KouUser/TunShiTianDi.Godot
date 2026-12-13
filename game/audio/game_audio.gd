## 播放 ROM APU 序列的离线捕获产物（WAV/MP3），不是实时 NES 模拟器。
##
## - MonoBehaviour → class_name + extends Node；Awake() 的三个 AddComponent<AudioSource>()
##   → _ready() 创建子 AudioStreamPlayer：introduction + looping（音乐双轨，intro/主循环
##   语义必需）+ 音效池 8 个（Unity 单一 effects 源用 PlayOneShot 叠加发声，Godot 单节点
#    不可叠加 → 池化：优先取空闲节点，池满按轮转覆盖最旧）。
## - Unity AudioSource.volume 为线性（音乐 0.45 / 音效 0.55），Godot 为 volume_db →
##   线性→dB 换算 _linearVolumeToDb()；线性常量原名照抄（MusicVolumeLinear/EffectsVolumeLinear）。
##   4.7 实测：AudioServer.linear_to_db 已从方法表移除（--check-only 报 Static function
##   not found）→ 按 Godot 该函数的原实现 log(v)*20 直算，数值逐位一致。volume_db 属性
##   float32 存储（与 double 直算差 ~1e-7，selfcheck 容差 1e-5）。
##   looping.PlayScheduled(start + intro.length)。切换判定点 = intro 轨道播完其 length。
##   Godot 无采样级调度 → 等价照抄：先播 intro，introduction.finished（intro 按其 length
##   自然耗尽的事件）回调中启动主循环；0.05s 预滚仅为调度安全边距、无玩法语义，去除。
##   introPending/playToken 世代号保证 StopMusic/换曲后迟到的 finished 回调被忽略。
##   Godot 循环标志在流上，且实测 .import 默认 loop_mode=0 / MP3 loop=false，不能依赖
##   资源自带 → streamForLoop() 复制流后 set loop（WAV: loop_mode=LOOP_FORWARD +
##   loop_end=round(length*mix_rate)；MP3/OGG: loop=true）。音乐为 Ogg Vorbis（2026-12-06 由 wav 转换，体积 1/10），按路径缓存副本。intro/音效/计策
##   Jingle 的 heldUntil 因而可在 Play 提前 return 时仍用旧 clip 长度 —— 照抄）。
##   get_ticks_msec 已移除，ticks 时钟迁至 Time 单例）。
##   ResourceLoader.exists，缺失路径 push_error 一次（进 failedStreams）后静默跳过，
##   以 failedStreams 达到同效。audio_catalog.json 明示 introResource="" 的轨（全部 sfx、
##   tracks[].resource/introResource（"Rom/Audio/music_xx[_intro]" → res://assets/resources/
##   目录 aliasOf/resource 与折叠结果在 selfcheck 中断言一致）。
## - internal PlayTactic(SequelTacticCue) → GDScript 无 internal，名称保留；cue 为 int 标量。
## - headless（--headless，Dummy 驱动）：play() 允许 no-op、finished 不触发 → intro 后

class_name GameAudio
extends Node

const SequelTacticAudioScript := preload("res://game/audio/sequel_tactic_audio.gd")

const MUSIC_VOLUME_LINEAR: float = 0.45
const EFFECTS_VOLUME_LINEAR: float = 0.55
const EFFECT_SLOTS: int = 8
const EFFECT_CLIP_COUNT: int = 0x15
const MUSIC_TRACK_COUNT: int = 0x33

const AUDIO_ROOT: String = "res://assets/resources/Rom/Audio/"
const CATALOG_PATH: String = AUDIO_ROOT + "audio_catalog.json"

var introduction: AudioStreamPlayer
var looping: AudioStreamPlayer
var effects: Array[AudioStreamPlayer] = []
var current: int = -1
var held_until: float = 0.0
var effect_clips: Array = []
var tactic_clips: Dictionary = {}
var music_clips: Dictionary = {}
var effect_counts: Array[int] = []
var music_start_counts: Array[int] = []
var looping_clip: AudioStream = null

var _catalog: Dictionary = {}       # id → CatalogTrack
var _catalog_loaded: bool = false
var _failed_streams: Dictionary = {} # path → true：缺失文件只 push_error 一次
var _loop_streams: Dictionary = {}   # path → 已置循环标志的流副本
var _play_token: int = 0             # 每次起播/停曲递增，作废迟到 finished 回调
var _intro_pending: int = -1         # 等待 intro.finished 切换主循环的 token
var _effect_turn: int = 0

var current_music: int:
	get:
		return current


## 仅取映射所需字段，recordedSamples 等取证字段不复制）。
class CatalogTrack:
	extends RefCounted
	var id: int = 0
	var hex: String = ""
	var kind: String = ""
	var label: String = ""
	var resource: String = ""
	var intro_resource: String = ""
	var loop: bool = false
	var alias_of: int = 0

	static func from_dict(d: Dictionary) -> CatalogTrack:
		var t := CatalogTrack.new()
		t.id = int(d.get("id", 0))
		t.hex = String(d.get("hex", ""))
		t.kind = String(d.get("kind", ""))
		t.label = String(d.get("label", ""))
		t.resource = String(d.get("resource", ""))
		t.intro_resource = String(d.get("introResource", ""))
		t.loop = bool(d.get("loop", false))
		t.alias_of = int(d.get("aliasOf", 0))
		return t


func _init() -> void:
	effect_clips.resize(EFFECT_CLIP_COUNT)
	effect_counts.resize(EFFECT_CLIP_COUNT)
	music_start_counts.resize(MUSIC_TRACK_COUNT)


# 时序）可能先触 Effect/StopMusic → 池空致 `% 0` 与 null.stop。_ensurePlayers
var _players_ready: bool = false

func _ready() -> void:
	_ensure_players()

func _ensure_players() -> void:
	if _players_ready:
		return
	_players_ready = true
	introduction = _make_player("introduction", MUSIC_VOLUME_LINEAR)
	looping = _make_player("looping", MUSIC_VOLUME_LINEAR)
	introduction.finished.connect(_on_introduction_finished)
	for i in EFFECT_SLOTS:
		var p := _make_player("Effect%d" % i, EFFECTS_VOLUME_LINEAR)
		effects.append(p)


func _make_player(player_name: String, volume_linear: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = player_name
	p.volume_db = _linear_volume_to_db(volume_linear) # Unity 线性 → Godot dB（见文件头决策）
	p.bus = "SFX" if player_name.begins_with("Effect") else "Music"
	add_child(p)
	return p


## 4.7 无 AudioServer.linear_to_db 绑定（实测），按 Godot 原实现直算。
static func _linear_volume_to_db(v: float) -> float:
	return log(maxf(v, 1e-9)) * 20.0


func effect_count(id: int) -> int:
	return effect_counts[id] if id >= 0 and id < effect_counts.size() else 0


func music_start_count(id: int) -> int:
	return music_start_counts[id] if id >= 0 and id < music_start_counts.size() else 0


func stop_music() -> void:
	_ensure_players()
	held_until = 0.0
	current = -1
	_play_token += 1
	_intro_pending = -1
	introduction.stop()
	looping.stop()


#8800 intentionally requests22 again after every complete attract
#loop, even when it is already the current track.
func restart_track(id: int) -> void:
	held_until = 0.0
	play(id)


func track(id: int) -> void:
	if current == id or _now() < held_until:
		return
	play(id)


func jingle(id: int) -> void:
	held_until = 0.0
	play(id)
	var clip: AudioStream = looping_clip
	if clip != null:
		held_until = _now() + clip.get_length()


func play(id: int) -> void:
	_ensure_players()
	if id < 0x20 or id >= MUSIC_TRACK_COUNT:
		return
	if not music_clips.has(id):
		music_clips[id] = [_load_stream(_music_path(id, false)), _load_stream(_music_path(id, true))]
	var clips: Array = music_clips[id]
	var loop_stream: AudioStream = clips[0]
	if loop_stream == null:
		return
	music_start_counts[id] += 1
	current = id
	_play_token += 1
	introduction.stop()
	looping.stop()
	looping_clip = loop_stream
	# Godot 循环标志在流上（见文件头 streamForLoop 决策）。
	looping.stream = loop_stream if id > 0x2E else stream_for_loop(loop_stream)
	var intro: AudioStream = clips[1]
	if intro != null:
		# → Godot：先播 intro，finished（按其 length 耗尽）后起主循环。
		introduction.stream = intro
		_intro_pending = _play_token
		introduction.play()
	else:
		_intro_pending = -1
		looping.play()


func _on_introduction_finished() -> void:
	if _intro_pending != _play_token:
		return
	_intro_pending = -1
	looping.play()


func effect(id: int) -> void:
	if id >= 0x15 and id <= 0x1F:
		id -= 0x10
	if id < 0 or id >= EFFECT_CLIP_COUNT:
		return
	var clip: AudioStream = effect_clips[id]
	if clip == null:
		clip = _load_stream(_effect_path(id))
		effect_clips[id] = clip
	if clip != null:
		effect_counts[id] += 1
		_play_one_shot(clip)


func play_tactic(cue: int) -> void:
	if cue == SequelTacticAudioScript.SequelTacticCue.NONE:
		return
	if not tactic_clips.has(cue):
		var names: PackedStringArray = SequelTacticAudioScript.SequelTacticCue.keys()
		var cue_name: String = names[cue].to_lower() if cue >= 0 and cue < names.size() else ""
		tactic_clips[cue] = _load_stream(AUDIO_ROOT + "Tactics2/" + cue_name + ".mp3") if cue_name != "" else null
	var clip: AudioStream = tactic_clips[cue]
	if clip != null:
		_play_one_shot(clip)


static func world_track(state: GameState, category: int) -> int:
	return SoundRules.world_music(state, category)


# ---------------------------------------------------------------- Godot 适配

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _play_one_shot(clip: AudioStream) -> void:
	_ensure_players()
	for p in effects:
		if not p.playing:
			p.stream = clip
			p.play()
			return
	var oldest: AudioStreamPlayer = effects[_effect_turn % effects.size()]
	_effect_turn += 1
	oldest.stream = clip
	oldest.play()


func _ensure_catalog() -> void:
	if _catalog_loaded:
		return
	_catalog_loaded = true
	if not FileAccess.file_exists(CATALOG_PATH):
		push_error("Missing decoded ROM audio catalog: " + CATALOG_PATH)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if parsed == null or not (parsed is Dictionary):
		push_error("Failed to parse decoded ROM audio catalog.")
		return
	for entry in parsed.get("tracks", []):
		var track := CatalogTrack.from_dict(entry)
		_catalog[track.id] = track


func _music_path(id: int, intro: bool) -> String:
	_ensure_catalog()
	var track: CatalogTrack = _catalog.get(id)
	if track != null and track.kind == "music":
		var mapped: String = track.intro_resource if intro else track.resource
		return "" if mapped == "" else "res://assets/resources/" + mapped + ".ogg"
	return AUDIO_ROOT + "music_" + ("%02x" % id) + ("_intro" if intro else "") + ".ogg"


func _effect_path(id: int) -> String:
	_ensure_catalog()
	var track: CatalogTrack = _catalog.get(id)
	if track != null and track.kind == "sfx" and track.resource != "":
		return "res://assets/resources/" + track.resource + ".wav"
	return AUDIO_ROOT + "sfx_" + ("%02x" % id) + ".wav"


func _load_stream(path: String) -> AudioStream:
	if path == "":
		return null
	if _failed_streams.has(path):
		return null
	if not ResourceLoader.exists(path):
		push_error("Missing decoded ROM audio resource: " + path)
		_failed_streams[path] = true
		return null
	var res = load(path)
	if not (res is AudioStream):
		push_error("Resource is not an AudioStream: " + path)
		_failed_streams[path] = true
		return null
	return res


func stream_for_loop(stream: AudioStream) -> AudioStream:
	if stream == null:
		return null
	var path: String = stream.resource_path
	if _loop_streams.has(path):
		return _loop_streams[path]
	if stream is AudioStreamWAV:
		if stream.loop_mode == AudioStreamWAV.LOOP_FORWARD:
			return stream # 资源已带循环标志则不复制
		var wav: AudioStreamWAV = stream.duplicate()
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = max(1, int(round(wav.get_length() * float(wav.mix_rate))))
		_loop_streams[path] = wav
		return wav
	if stream is AudioStreamMP3:
		if stream.loop:
			return stream
		var mp3: AudioStreamMP3 = stream.duplicate()
		mp3.loop = true
		_loop_streams[path] = mp3
		return mp3
	if stream is AudioStreamOggVorbis:
		if stream.loop:
			return stream
		var ogg: AudioStreamOggVorbis = stream.duplicate()
		ogg.loop = true
		_loop_streams[path] = ogg
		return ogg
	push_error("Unsupported looping stream type: " + stream.get_class())
	_failed_streams[path] = true
	return stream
