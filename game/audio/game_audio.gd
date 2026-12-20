## FC 原声与增强版共用曲号、首遍和循环点。音效及计策音独立播放。
class_name GameAudio
extends Node

const SequelTacticAudioScript := preload("res://game/audio/sequel_tactic_audio.gd")

const MUSIC_VOLUME_LINEAR: float = 0.72
const EFFECTS_VOLUME_LINEAR: float = 0.85
const EFFECT_SLOTS: int = 8
const EFFECT_CLIP_COUNT: int = 0x15
const MUSIC_TRACK_COUNT: int = SoundRules.RIFT_DECISIVE_MUSIC + 1

const AUDIO_ROOT: String = "res://assets/resources/Rom/Audio/"
const CATALOG_PATH: String = AUDIO_ROOT + "audio_catalog.json"
# 时空错乱的两版音频各自包含前奏和循环段，导入时使用同一循环点。
const RIFT_TRACKS := {
	SoundRules.RIFT_PATROL_MUSIC: "music_03.ogg",
	SoundRules.RIFT_STORY_MUSIC: "music_05.ogg",
	SoundRules.RIFT_DECISIVE_MUSIC: "music_06.ogg",
}

var introduction: AudioStreamPlayer
var looping: AudioStreamPlayer
var effects: Array[AudioStreamPlayer] = []
var current: int = -1
var _playing_fc := true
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
	p.volume_db = linear_to_db(volume_linear)
	p.bus = "SFX" if player_name.begins_with("Effect") else "Music"
	add_child(p)
	return p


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
	if _now() < held_until:
		return
	if current != id:
		play(id)
	elif _playing_fc != GameplaySettings.fc_bgm() and (id <= 0x2E or RIFT_TRACKS.has(id)):
		# 同一首曲子的两版采样数一致，在原来所在的首遍或循环段内继续。
		var intro := _intro_pending >= 0
		var player := introduction if intro else looping
		play(id, player.get_playback_position(), not intro)


func jingle(id: int) -> void:
	held_until = 0.0
	play(id)
	var clip: AudioStream = looping_clip
	if clip != null:
		held_until = _now() + clip.get_length()


func play(id: int, position: float = 0.0, in_loop: bool = false) -> void:
	_ensure_players()
	if id < 0x20 or id >= MUSIC_TRACK_COUNT:
		return
	var path := _music_path(id, false)
	if not music_clips.has(path):
		music_clips[path] = [_load_stream(path), _load_stream(_music_path(id, true))]
	var clips: Array = music_clips[path]
	var loop_stream: AudioStream = clips[0]
	if loop_stream == null:
		return
	music_start_counts[id] += 1
	current = id
	_playing_fc = GameplaySettings.fc_bgm()
	_play_token += 1
	introduction.stop()
	looping.stop()
	looping_clip = loop_stream
	# Godot 循环标志在流上（见文件头 streamForLoop 决策）。
	looping.stream = loop_stream if id > 0x2E else stream_for_loop(loop_stream)
	var intro: AudioStream = clips[1]
	if intro != null and not in_loop:
		# → Godot：先播 intro，finished（按其 length 耗尽）后起主循环。
		introduction.stream = intro
		_intro_pending = _play_token
		introduction.play(position)
	else:
		_intro_pending = -1
		looping.play(position)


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
	if RIFT_TRACKS.has(id):
		var folder := "FC2/" if GameplaySettings.fc_bgm() else "Rift/"
		return "" if intro else AUDIO_ROOT + folder + RIFT_TRACKS[id]
	_ensure_catalog()
	var track: CatalogTrack = _catalog.get(id)
	var root := AUDIO_ROOT + ("FC/" if GameplaySettings.fc_bgm() else "")
	if track != null and track.kind == "music":
		var mapped: String = track.intro_resource if intro else track.resource
		return "" if mapped == "" else root + mapped.get_file() + ".ogg"
	return root + "music_" + ("%02x" % id) + ("_intro" if intro else "") + ".ogg"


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
