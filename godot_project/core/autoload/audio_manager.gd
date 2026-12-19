extends Node

## WebGL 2 Sample-safe AudioManager handling looping BGM crossfades and pooled SFX playback.
## Gracefully no-ops if a requested audio resource is missing on disk and obeys GameState.is_muted.

const AUDIO_DIR := "res://assets/audio/"
const SFX_POOL_SIZE: int = 6
const BGM_VOLUME_DB: float = -8.0
const BGM_SILENT_DB: float = -48.0
const CROSSFADE_SEC: float = 0.45

var _bgm_a: AudioStreamPlayer
var _bgm_b: AudioStreamPlayer
var _bgm_using_a: bool = true
var _current_bgm: String = ""
var _bgm_tween: Tween
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _stream_cache: Dictionary = {}


func _ready() -> void:
	_bgm_a = AudioStreamPlayer.new()
	_bgm_a.name = "BgmPlayerA"
	_bgm_a.volume_db = BGM_VOLUME_DB
	_bgm_a.finished.connect(_on_bgm_finished.bind(_bgm_a))
	add_child(_bgm_a)

	_bgm_b = AudioStreamPlayer.new()
	_bgm_b.name = "BgmPlayerB"
	_bgm_b.volume_db = BGM_SILENT_DB
	_bgm_b.finished.connect(_on_bgm_finished.bind(_bgm_b))
	add_child(_bgm_b)

	for i in range(SFX_POOL_SIZE):
		var sfx := AudioStreamPlayer.new()
		sfx.name = "SfxPlayer%d" % i
		sfx.volume_db = -3.0
		add_child(sfx)
		_sfx_pool.append(sfx)

	EventBus.mute_toggled.connect(_on_mute_toggled)


func play_bgm(track_name: String) -> void:
	if track_name.is_empty():
		stop_bgm()
		return
	if track_name == _current_bgm and _get_active_bgm().playing:
		return

	var stream: AudioStream = _load_audio("bgm_" + track_name)
	if stream == null:
		return

	_enable_stream_loop(stream)
	_current_bgm = track_name

	var old_player: AudioStreamPlayer = _get_active_bgm()
	_bgm_using_a = not _bgm_using_a
	var new_player: AudioStreamPlayer = _get_active_bgm()

	new_player.stream = stream
	new_player.volume_db = BGM_SILENT_DB
	new_player.play()

	if is_instance_valid(_bgm_tween):
		_bgm_tween.kill()
	_bgm_tween = create_tween()
	_bgm_tween.set_parallel(true)
	_bgm_tween.tween_property(new_player, "volume_db", BGM_VOLUME_DB, CROSSFADE_SEC)
	if old_player.playing:
		_bgm_tween.tween_property(old_player, "volume_db", BGM_SILENT_DB, CROSSFADE_SEC)
		_bgm_tween.chain().tween_callback(old_player.stop)


func stop_bgm() -> void:
	_current_bgm = ""
	if is_instance_valid(_bgm_tween):
		_bgm_tween.kill()
	if _bgm_a != null:
		_bgm_a.stop()
	if _bgm_b != null:
		_bgm_b.stop()


func play_sfx(sfx_name: String, pitch_jitter: float = 0.0) -> void:
	if GameState.is_muted or sfx_name.is_empty() or _sfx_pool.is_empty():
		return
	var stream: AudioStream = _load_audio("sfx_" + sfx_name)
	if stream == null:
		return
	var player: AudioStreamPlayer = _sfx_pool[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	player.stream = stream
	player.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 1.0
	player.play()


func get_current_bgm() -> String:
	return _current_bgm


func _get_active_bgm() -> AudioStreamPlayer:
	return _bgm_a if _bgm_using_a else _bgm_b


func _on_bgm_finished(player: AudioStreamPlayer) -> void:
	if player == _get_active_bgm() and not _current_bgm.is_empty() and player.stream != null:
		player.play()


func _on_mute_toggled(_muted: bool) -> void:
	pass


func _load_audio(base_name: String) -> AudioStream:
	if _stream_cache.has(base_name):
		return _stream_cache[base_name] as AudioStream
	for ext in [".ogg", ".wav"]:
		var full_path: String = AUDIO_DIR + base_name + ext
		if ResourceLoader.exists(full_path):
			var res: AudioStream = load(full_path) as AudioStream
			if res != null:
				_stream_cache[base_name] = res
				return res
	return null


func _enable_stream_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			var sample_bytes: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
			var channels: int = 2 if wav.stereo else 1
			var total_frames: int = wav.data.size() / maxi(sample_bytes * channels, 1)
			if total_frames > 0:
				wav.loop_begin = 0
				wav.loop_end = total_frames
