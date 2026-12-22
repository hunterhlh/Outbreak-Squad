extends Node
## Plays every sound and music track (files made by tools/make_audio.py),
## plus phone vibration. Respects the Sound / Music / Haptics settings.

const VOICES := 20
# don't replay the same sound faster than this (seconds) - keeps a 30-gun squad from turning into noise
const MIN_GAP := {"shot": 0.055, "shot_heavy": 0.08, "hit": 0.05, "zdie": 0.06, "tick": 0.05, "hurt": 0.09, "groan": 1.2}
const VOLUME := {"shot": -13.0, "shot_heavy": -11.0, "hit": -14.0, "zdie": -9.0, "groan": -12.0, "tick": -10.0,
	"hurt": -8.0, "gate_good": -4.0, "gate_bad": -5.0, "click": -6.0, "confirm": -4.0, "coin": -6.0,
	"boss_roar": -1.0, "impact": -2.0, "victory": -2.0, "defeat": -2.0, "whoosh": -8.0}

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _last := {}
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_name := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	add_child(_music_a)
	add_child(_music_b)


func _stream(name: String) -> AudioStream:
	if not _streams.has(name):
		_streams[name] = load("res://assets/audio/%s.ogg" % name)
	return _streams[name]


func _on(key: String) -> bool:
	return bool(Save.data.get("settings", {}).get(key, true))


## Play a sound effect. pitch_var randomizes pitch a little so repeats don't sound robotic.
func play(name: String, pitch_var := 0.08, vol_offset := 0.0) -> void:
	if not _on("sound") or DisplayServer.get_name() == "headless":
		return
	var group := name.rstrip("0123456789")
	var now := Time.get_ticks_msec() / 1000.0
	if MIN_GAP.has(group) and now - float(_last.get(group, -10.0)) < MIN_GAP[group]:
		return
	_last[group] = now
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _stream(name)
	p.volume_db = VOLUME.get(group, -6.0) + vol_offset
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.play()


## Random variant, e.g. pick("zdie", 3) plays zdie0..zdie2
func pick(base: String, variants: int, pitch_var := 0.1) -> void:
	play("%s%d" % [base, randi() % variants], pitch_var)


func music(name: String, fade := 1.2) -> void:
	if name == _music_name:
		return
	_music_name = name
	var old := _music_a
	_music_a = _music_b
	_music_b = old
	var t := create_tween().set_parallel(true)
	if old.playing:
		t.tween_property(old, "volume_db", -40.0, fade)
		t.chain().tween_callback(old.stop)
	if name == "" or not _on("music") or DisplayServer.get_name() == "headless":
		return
	var s: AudioStreamOggVorbis = _stream(name)
	s.loop = true
	_music_a.stream = s
	_music_a.volume_db = -40.0
	_music_a.play()
	create_tween().tween_property(_music_a, "volume_db", -9.0 if name == "music_battle" else -7.0, fade)


func refresh_music() -> void:
	var n := _music_name
	_music_name = ""
	if _on("music"):
		music(n, 0.3)
	else:
		_music_a.stop()
		_music_b.stop()


## Short phone vibration (milliseconds).
func buzz(ms := 20) -> void:
	if _on("haptics"):
		Input.vibrate_handheld(ms)
