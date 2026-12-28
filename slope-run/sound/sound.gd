extends Node
## All sound. Everything is loaded and pooled in _ready(). The WAV files come from sound/render.py.
## Music is one player with six stems locked to the same sample. Landing notes follow the chord that is playing.
## Any .mp3, .ogg or .wav in user://music plays instead of the stems. It is dull in the air and opens on landing.
const DIR := "res://sound/wav/"
const STEMS: Array[String] = ["pad", "bass", "arp", "drums", "lead", "drive"]
const STEM_IN: Array[Vector2] = [Vector2(-1.0, 0.0), Vector2(-0.6, 0.5), Vector2(-0.7, 1.4), Vector2(-0.4, 1.2), Vector2(1.7, 2.8), Vector2(3.1, 4.4)] ## heat where a stem starts, and is full
const BAR := 4.0 * 60.0 / 125.0
const BARS := 16
## Notes that fit each chord of the loop (two bars each), as steps of the octave from C.
const CHORDS: Array[Array] = [[2, 5, 9, 0], [2, 5, 9, 10], [5, 7, 9, 0], [0, 2, 4, 7], [2, 5, 9, 0], [2, 5, 7, 10], [2, 5, 9, 10], [0, 2, 5, 7], [0, 4, 7, 2]]
## Per region: key shift in semitones (it moves the tempo too) and how open the music filter is, in Hz.
const KEY: Array[float] = [0.0, 2.0, -2.0, 3.0, 1.0]
const OPEN: Array[float] = [15000.0, 19000.0, 3800.0, 17000.0, 15000.0]
const SILENT := 0.0001
const VOICES := 40
const SMASHES := 5
const THREADS := 3
## Tunes for a long row of good landings, as steps up the chord. A new one starts every eight landings.
const TUNES: Array[Array] = [[7, 9, 8, 6, 7, 5, 6, 8], [9, 7, 8, 10, 9, 6, 7, 5], [6, 8, 7, 9, 10, 8, 9, 7], [5, 7, 6, 8, 7, 9, 6, 8]]
const OWN := "user://music"
const OWN_LOUD := 0.11     ## the player's songs are brought to this loudness (RMS), like the stems

var _wav: Dictionary[String, AudioStream] = {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _music: AudioStreamPlayer
var _sync := AudioStreamSynchronized.new()
var _layers: Dictionary[String, AudioStreamPlayer] = {}
var _tone := AudioEffectLowPassFilter.new()   ## music brightness
var _slow := AudioEffectLowPassFilter.new()   ## whole mix, slow motion
var _bus_music := 0
var _bus_sfx := 0
var _vol := -1.0
var _vol_music := -1.0

var _key := 0.0            ## semitones, gliding
var _open := 15000.0
var _speed := 40.0         ## smoothed for the ear
var _ground := 0.0         ## 0..1 rolling loudness, drops at once on launch
var _air := 0.0
var _load := 0.0
var _dive := 0.0
var _was_load := 0.0
var _heat := 0.0
var _run: Array[Vector4] = [] ## notes waiting for their beat: (sixteenth, step, volume, 1 = silk bell)
var _live := 1.0           ## 0 in pause
var _duck := 0.0
var _slowing := false
var _was_paused := false
var _clock := 0.0
var _last_step := 0
var _streak := 0           ## good landings in a row, for the melody
var _last_land := -1.0
var _last_miss := -1.0
var _miss_row := 0          ## near misses in quick succession climb
var _last_catch := -1.0
var _best_tier := 0
var _tune := 0
var _tired := 0.0          ## 0..1, rises when good landings come quickly, then the notes step back
var _land_dull := 0.0      ## after a rough landing the player's own music opens slowly
var _last_smash := -1.0
var _last_thread := -1.0
var _thread_row := 0
var _smash_i := 0
var _thread_i := 0

var _own: AudioStreamPlayer
var _own_on := false       ## the player's own music has taken over
var _own_files: PackedStringArray = []
var _own_at := 0
var _own_job := -1         ## worker thread task that is loading a song
var _own_got: AudioStream  ## the next song, ready to play
var _own_got_gain := 1.0
var _own_gain := 1.0
var _own_wait := false     ## a song should be playing but is still loading
var _own_open := 1.0       ## 0 = dull, 1 = fully open
var _own_fails := 0
var _beat := 0.0           ## sixteenths, for the notes while the stems are off


func _ready() -> void:
	_make_buses()
	for i in VOICES:
		_voices.append(_player("SFX"))
	for n: String in ["land_deep", "land_silk_air", "land_rough", "release", "miss_l", "miss_r", "miss_c", "tier_1", "tier_2", "tier_3", "tier_4", "tier_5",
			"tier_drop", "region", "record", "catch", "slow_in", "slow_out", "boost", "pass_up", "pass_down", "full"]:
		_wav[n] = _load_wav(n, false)
	for i in SMASHES: _wav["smash_%d" % (i + 1)] = _load_wav("smash_%d" % (i + 1), false)
	for i in THREADS: _wav["thread_%d" % (i + 1)] = _load_wav("thread_%d" % (i + 1), false)
	for m in range(62, 96, 4):
		_wav["silk_%d" % m] = _load_wav("silk_%d" % m, false)
		_wav["clean_%d" % m] = _load_wav("clean_%d" % m, false)
	for n: String in ["roll_low", "roll_high", "wind_low", "wind_high", "load"]:
		var p := _player("SFX")
		p.stream = _load_wav(n, true)
		p.volume_linear = 0.0
		_layers[n] = p
		p.play()
	_sync.stream_count = STEMS.size()
	for i in STEMS.size():
		_sync.set_sync_stream(i, _load_wav("music_" + STEMS[i], true))
		_sync.set_sync_stream_volume(i, 0.0 if i == 0 else -80.0)
	_music = _player("Music")
	_music.stream = _sync
	_music.volume_linear = 0.0
	_music.play()
	_own = _player("Music")
	_own.finished.connect(_own_next)
	if not DirAccess.dir_exists_absolute(OWN):
		DirAccess.make_dir_recursive_absolute(OWN)
		var tip := FileAccess.open(OWN + "/Put your music here.txt", FileAccess.WRITE)
		if tip: tip.store_string("Put .mp3, .ogg or .wav files in this folder and they play in the game instead of its own music.\r\nNew files are found when you pause the game or start it.\r\n")
	_own_scan()

	Game.run_started.connect(_on_run_started)
	Game.landed.connect(_on_landed)
	Game.launched.connect(_on_launched)
	Game.released.connect(_on_released)
	Game.near_miss.connect(_on_near_miss)
	Game.smashed.connect(_on_smashed)
	Game.threaded.connect(_on_threaded)
	Game.boosted.connect(func(a: float) -> void: _play("boost", 0.35 + 0.5 * clampf(a, 0.0, 1.0)))
	Game.chain_changed.connect(_on_chain_changed)
	Game.chain_dropped.connect(func(_o: int, n: int) -> void:
		_best_tier = n
		_play("tier_drop", 0.5, _tuned()))
	Game.catch_ramp.connect(func(_r: Ramp) -> void:
		if absf(Game.time - _last_catch) > 0.4: _play("catch", 0.45, _tuned())
		_last_catch = Game.time)
	Game.region_changed.connect(func(_i: int, _t: String) -> void: _play("region", 0.75, pow(2.0, KEY[Game.region % KEY.size()] / 12.0)))
	Game.rival_passed.connect(func(_n: String, we: bool) -> void: _play("pass_up" if we else "pass_down", 0.5, _tuned()))
	Game.record_beaten.connect(func(_w: String, _v: float) -> void: _play("record", 0.75, _tuned()))


func _make_buses() -> void:
	for n: String in ["Music", "SFX"]:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, n)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	_bus_music = AudioServer.get_bus_index("Music")
	_bus_sfx = AudioServer.get_bus_index("SFX")
	_tone.cutoff_hz = 15000.0
	_tone.resonance = 0.3
	_slow.cutoff_hz = 20000.0
	_slow.resonance = 0.35
	AudioServer.add_bus_effect(_bus_music, _tone)
	AudioServer.add_bus_effect(0, _slow)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.8
	lim.release = 0.12
	AudioServer.add_bus_effect(0, lim)


## Reads the plain WAV when it is there, so no import step is needed. An exported game uses the imported one.
func _load_wav(n: String, loop: bool) -> AudioStream:
	var path := DIR + n + ".wav"
	var s: AudioStreamWAV = AudioStreamWAV.load_from_file(path) if FileAccess.file_exists(path) else load(path)
	if loop:
		s.loop_begin = 0
		s.loop_end = roundi(s.get_length() * s.mix_rate)
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	return s


func _player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func _play(n: String, vol: float, pitch := 1.0, in_pause := false) -> void:
	if Game.paused and not in_pause: return
	var p := _voices[_next]
	_next = (_next + 1) % VOICES
	p.stream = _wav[n]
	p.volume_linear = vol
	p.pitch_scale = pitch * _slow_pitch()
	p.stream_paused = false
	p.play()


func _tuned() -> float:
	return pow(2.0, _key / 12.0)


func _slow_pitch() -> float:
	return lerpf(0.55, 1.0, clampf((Game.time_scale - 0.35) / 0.65, 0.0, 1.0))


## Where the music is, 0..256, in sixteenth notes since the start of the loop.
func _sixteenth() -> float:
	if _own_on: return fposmod(_beat, 256.0)
	return fposmod((_music.get_playback_position() + AudioServer.get_time_since_last_mix() + 0.015) / BAR * 16.0, 256.0)


## Answers a good landing with quiet notes that run up the chord exactly on the beat grid.
## shape 0 runs up, 1 skips, 2 falls back at the end.
func _flourish(step: int, count: int, vol: float, shape := 0) -> void:
	var first := ceilf(_sixteenth() + 0.5)
	_run.clear()
	for i in count:
		var up := i
		if shape == 1: up = i + (i & 1)
		elif shape == 2: up = mini(i, count - 1 - i) + 1
		_run.append(Vector4(fposmod(first + i, 256.0), step + 1 + up, vol * (1.0 - 0.09 * i), 0.0))


## Small bright bells after broken glass, twice as fast as a flourish. Up when it was a gain, down when it cost speed.
func _sparkle(top: int, count: int, vol: float, up: bool) -> void:
	var first := ceilf(_sixteenth() * 2.0 + 0.6) * 0.5
	_run.clear()
	for i in count:
		_run.append(Vector4(fposmod(first + i * 0.5, 256.0), top - count + 1 + i if up else top - i, vol * (1.0 - 0.13 * i), 1.0))


## A note of the chord playing right now. step 0 is the lowest, going up the chord across octaves.
func _note(step: int, silk: bool, vol: float) -> void:
	var bar := int(_sixteenth() / 16.0) % BARS
	var chord := CHORDS[0 if _own_on else (8 if bar == 15 else bar >> 1)]
	var m := 62
	var left := step if step <= 12 else 9 + (step - 9) % 4    # never shrill
	while true:
		if chord.has(m % 12):
			if left == 0: break
			left -= 1
		m += 1
	var base := clampi(62 + roundi((m - 62) / 4.0) * 4, 62, 94)
	_play(("silk_%d" if silk else "clean_%d") % base, vol, pow(2.0, (m - base + _key) / 12.0))


# ---------------------------------------------------------------- every frame
func tick(dt: float, real_dt: float) -> void:
	var b: BallSim = Game.ball
	if Game.paused != _was_paused:
		_was_paused = Game.paused
		for p in _voices: p.stream_paused = _was_paused
		if _was_paused: _own_scan()     # songs dropped into the folder while playing are found here
	if b == null: return
	if not b.grounded and _ground > 0.0:
		_ground = 0.0
		_clock = 1.0              # the hum must stop on this very frame
	_clock += real_dt
	if _clock < 0.004: return     # the sound card takes a new block every 10 ms, more updates are never heard
	var d := minf(_clock, 0.05)
	_clock = 0.0
	_volumes()
	_live = move_toward(_live, 0.0 if Game.paused else 1.0, d * 6.0)
	var hold := _live <= 0.0
	if _music.stream_paused != (hold or _own_on): _music.stream_paused = hold or _own_on
	if _own.stream_paused != hold: _own.stream_paused = hold
	if _own_job >= 0 and WorkerThreadPool.is_task_completed(_own_job): _own_arrived()
	if dt <= 0.0 and _live <= 0.0:
		for n in _layers: _layers[n].volume_linear = 0.0
		return

	# The ball: hum on the ground, wind in the air, both follow speed.
	var slow := _slow_pitch()
	_speed = lerpf(_speed, Game.speed(), 1.0 - exp(-d * 14.0))
	var v := clampf((_speed - 20.0) / 110.0, 0.0, 1.25)
	if b.grounded: _ground = move_toward(_ground, 1.0, d * 14.0)
	_air = lerpf(_air, 0.0 if b.grounded else 1.0, 1.0 - exp(-d * (9.0 if b.grounded else 5.0)))
	_load = move_toward(_load, b.load if b.grounded else 0.0, d * (6.0 if b.grounded else 30.0))
	var hush := 1.0               # the air holds its breath just before a landing, so the landing feels deeper
	if not b.grounded and Game.world:
		var l: Dictionary = Game.world.landing
		if l.get("ok", false): hush = lerpf(0.4, 1.0, clampf(float(l.get("time", 1.0)) / 0.2, 0.0, 1.0))
	var dive := 1.0 if Game.heavy and not b.grounded else 0.0
	_dive = lerpf(_dive, dive, 1.0 - exp(-d * 10.0))
	_drive("roll_low", _ground * (0.3 + 0.22 * v), (0.62 + 1.15 * v + 0.12 * _load) * slow)
	_drive("roll_high", _ground * v * v * 0.5, (0.65 + 0.85 * v) * slow)
	_drive("wind_low", (0.05 + 0.48 * v) * (0.35 + 0.65 * _air) * hush, (0.7 + 0.75 * v + 0.2 * _dive) * slow)
	_drive("wind_high", v * (0.12 + 0.45 * _air + 0.3 * _dive) * hush, (0.7 + 0.6 * v + 0.3 * _dive) * slow)
	_drive("load", pow(_load, 1.3) * 0.42, pow(2.0, _load + _key / 12.0) * slow)
	if _load >= 0.97 and _was_load < 0.97: _play("full", 0.7, _tuned())
	_was_load = _load

	# Slow motion closes one filter over everything.
	if Game.slowmo and not _slowing and Game.time_scale < 0.75:
		_slowing = true
		_play("slow_in", 0.6, 1.0 / slow)
	elif _slowing and (not Game.slowmo or Game.time_scale > 0.85):
		_slowing = false
		_play("slow_out", 0.55, 1.0 / slow)
	var k := (slow - 0.55) / 0.45
	_slow.cutoff_hz = 900.0 * pow(20500.0 / 900.0, k)

	# Music: stems by heat, colour by region.
	var r := Game.region % KEY.size()
	_key = move_toward(_key, KEY[r], d * 2.5)
	_heat = lerpf(_heat, Game.heat, 1.0 - exp(-d * 3.0))
	_duck = lerpf(_duck, 0.0, 1.0 - exp(-d * 7.0))
	_tired = move_toward(_tired, 0.0, d * 0.1)
	if _own_on:
		# In the air the song sinks behind a wall, on landing it bursts open. A hot run keeps more of it in the air.
		_beat += d * slow * 16.0 / BAR
		_land_dull = move_toward(_land_dull, 0.0, d * 0.9)
		var want := 1.0 - 0.55 * _land_dull if b.grounded else 0.0
		_own_open = lerpf(_own_open, want, 1.0 - exp(-d * (22.0 if b.grounded else 4.5)))
		var shut := 750.0 + 260.0 * _heat
		_tone.cutoff_hz = shut * pow(20400.0 / shut, _own_open)
		_own.volume_linear = _live * _own_gain * (1.0 - 0.6 * _duck) * lerpf(0.8, 1.0, _own_open)
		_own.pitch_scale = slow
	else:
		_open = lerpf(_open, OPEN[r] * (0.45 + 0.55 * clampf(_heat / 1.5, 0.0, 1.0)), 1.0 - exp(-d * 1.5))
		_tone.cutoff_hz = minf(_open, 20000.0)
		for i in range(1, STEMS.size()):
			var a := smoothstep(STEM_IN[i].x, STEM_IN[i].y, _heat)
			_sync.set_sync_stream_volume(i, linear_to_db(maxf(a, SILENT)))
		_music.volume_linear = _live * (1.0 - _duck)
		_music.pitch_scale = _tuned() * slow
	if not _run.is_empty() and dt > 0.0 and fposmod(_sixteenth() - _run[0].x, 256.0) < 128.0:
		var n: Vector4 = _run.pop_front()
		_note(int(n.y), n.w > 0.5, n.z)


func _drive(n: String, vol: float, pitch: float) -> void:
	var p := _layers[n]
	p.volume_linear = vol * _live
	p.pitch_scale = pitch


func _volumes() -> void:
	var v := float(Game.settings.volume)
	var m := float(Game.settings.music)
	if (v != _vol or m != _vol_music) and _vol >= 0.0 and Game.paused:
		_play("clean_74", 0.5, 1.0, true)     # lets the player hear the new volume
	if v != _vol:
		_vol = v
		AudioServer.set_bus_volume_linear(0, v * v)
		AudioServer.set_bus_mute(0, v <= 0.0)
	if m != _vol_music:
		_vol_music = m
		AudioServer.set_bus_volume_linear(_bus_music, m * m * 2.0)
		AudioServer.set_bus_mute(_bus_music, m <= 0.0)


# ---------------------------------------------------------------- events
func _on_run_started() -> void:
	_best_tier = 0
	_last_step = 0
	_streak = 0
	_ground = 0.0
	_load = 0.0
	_play("boost", 0.35)


func _on_landed(quality: float, speed: float, _pos: Vector3, _normal: Vector3, air_time: float) -> void:
	if Game.time - _last_land < 0.12 and Game.time >= _last_land: return
	var fresh := clampf((Game.time - _last_land) / 1.1, 0.0, 1.0) if Game.time >= _last_land else 1.0   # quick repeats step back
	_last_land = Game.time
	var big := clampf(0.35 + air_time * 0.35 + speed / 400.0, 0.4, 1.0)
	if quality <= 0.6:
		_play("land_rough", 0.75 * big + 0.15, randf_range(0.92, 1.05))
		_land_dull = 1.0
		_streak = maxi(_streak - 4, 0)
		_last_step = _streak
		return
	# Up the chord for the first eight, then short tunes that change, so a long run never repeats one note.
	var c := _streak
	_streak += 1
	if c >= 8 and c % 8 == 0: _tune = (_tune + randi_range(1, TUNES.size() - 1)) % TUNES.size()
	_last_step = c if c < 8 else int(TUNES[_tune][c % 8])
	var soft := lerpf(0.5, 1.0, fresh) * lerpf(1.0, 0.62, _tired)
	_tired = minf(_tired + 0.16, 1.0)
	var wobble := randf_range(0.965, 1.035)
	_play("land_deep", (0.95 if quality > 0.9 else 0.7) * big * lerpf(0.75, 1.0, fresh), lerpf(1.12, 0.94, big) * wobble)
	if quality > 0.9:
		var top := Game.tier >= 5
		soft = maxf(soft, 0.72)
		_play("land_silk_air", 0.45 * big * soft, randf_range(0.92, 1.1))
		_note(_last_step, true, 0.62 * soft)
		_note(_last_step + (2 if c % 3 else 3), true, 0.26 * soft)
		if top: _note(maxi(_last_step - 4, 0), true, 0.3 * soft)       # a full chord, only at the top tier
		if fresh > 0.6: _flourish(_last_step, (2 + Game.tier) if _tired < 0.7 or top else 2, 0.24 * soft, c % 3)
		_duck = 0.3
	else:
		_note(_last_step, false, 0.5 * soft)
		if fresh > 0.8 and c % 2 == 0: _flourish(_last_step, 1, 0.16 * soft)


## Broken glass. At the top tier it costs nothing and sounds like a prize, below that the bells fall.
func _on_smashed(_pos: Vector3, speed: float, clean: bool) -> void:
	var quick := absf(Game.time - _last_smash) < 0.6
	_last_smash = Game.time
	_smash_i = (_smash_i + randi_range(1, SMASHES - 1)) % SMASHES
	var hard := clampf(speed / 120.0, 0.3, 1.0)
	_play("smash_%d" % (_smash_i + 1), (0.52 + 0.46 * hard) * (0.62 if quick else 1.0), randf_range(0.95, 1.05) * (0.93 if clean else 1.0))
	if not quick or clean: _sparkle(10 if clean else 8, 6 if clean else 4, 0.3 if clean else 0.2, clean)
	_duck = maxf(_duck, 0.45 if clean else 0.35)


## Through a gap: a quick zip of air and one bright note, climbing when gaps come in a row.
func _on_threaded(_pos: Vector3, tightness: float) -> void:
	_thread_row = mini(_thread_row + 1, 5) if absf(Game.time - _last_thread) < 5.0 else 0
	_last_thread = Game.time
	_thread_i = (_thread_i + randi_range(1, THREADS - 1)) % THREADS
	_play("thread_%d" % (_thread_i + 1), 0.45 + 0.35 * tightness, 0.94 + 0.14 * tightness)
	_note(5 + _thread_row, true, 0.3 + 0.18 * tightness)
	if tightness > 0.6: _note(7 + _thread_row, true, 0.16)


func _on_launched(speed: float, _pos: Vector3) -> void:
	_play("miss_c", clampf(speed / 500.0, 0.06, 0.25), 0.7)


func _on_released(power: float) -> void:
	_play("release", 0.3 + 0.6 * power, lerpf(0.79, 1.0, power) * _tuned())
	if power > 0.85: _note(_last_step + 1, false, 0.3)


func _on_near_miss(closeness: float, pos: Vector3) -> void:
	if absf(Game.time - _last_miss) < 0.12: return
	_miss_row = mini(_miss_row + 1, 9) if absf(Game.time - _last_miss) < 3.0 else 0
	_last_miss = Game.time
	var side := 0.0
	if Game.cam and Game.ball: side = Game.cam.global_basis.x.dot((pos - Game.ball.pos).normalized())
	_play("miss_l" if side < -0.25 else ("miss_r" if side > 0.25 else "miss_c"), 0.4 + 0.5 * closeness, 0.95 + 0.035 * _miss_row)
	_note(3 + _miss_row, false, 0.16 + 0.14 * closeness)


func _on_chain_changed(_chain: int, tier: int) -> void:
	if tier > _best_tier:
		_play("tier_%d" % clampi(tier, 1, 5), 0.72 if tier >= 5 else 0.42 + 0.04 * tier, _tuned())
		if tier >= 5:                  # the one moment that is allowed to be huge
			_play("land_deep", 0.5, 0.8)
			_duck = 0.5
	_best_tier = tier


# ---------------------------------------------------------------- the player's own music
## Looks for songs. Runs at the start and when the game is paused, never while playing.
func _own_scan() -> void:
	var found: PackedStringArray = []
	for f in DirAccess.get_files_at(OWN):
		if f.get_extension().to_lower() in ["mp3", "ogg", "wav"]: found.append(OWN + "/" + f)
	var known := _own_files.duplicate()
	known.sort()
	found.sort()
	if found == known: return
	var order := Array(found)
	order.shuffle()
	_own_files = PackedStringArray(order)
	_own_at = 0
	_own_fails = 0
	if found.is_empty():
		_own.stop()
		_own_on = false
		_own_wait = false
		_own_got = null
		_tone.resonance = 0.3
	elif not _own.playing:
		_own_wait = true
		_own_fetch()


func _own_fetch() -> void:
	if _own_job >= 0 or _own_files.is_empty(): return
	_own_job = WorkerThreadPool.add_task(_own_load.bind(_own_files[_own_at % _own_files.size()]), false, "song")
	_own_at += 1


## On a worker thread: reads the file and measures how loud it is at eight places.
func _own_load(path: String) -> void:
	var s: AudioStream
	match path.get_extension().to_lower():
		"mp3": s = AudioStreamMP3.load_from_file(path)
		"ogg": s = AudioStreamOggVorbis.load_from_file(path)
		"wav":
			s = AudioStreamWAV.load_from_file(path)
			if s: s.loop_mode = AudioStreamWAV.LOOP_DISABLED
	_own_got = null
	if s == null or s.get_length() < 1.0: return
	var play := s.instantiate_playback()
	var sum := 0.0
	for i in 8:
		play.start(s.get_length() * (i + 0.5) / 8.0)
		for v in play.mix_audio(1.0, 4096): sum += v.length_squared()
	play.stop()
	_own_got_gain = clampf(OWN_LOUD / maxf(sqrt(sum / (8.0 * 4096.0 * 2.0)), 0.001), 0.1, 2.5)
	_own_got = s


func _own_arrived() -> void:
	WorkerThreadPool.wait_for_task_completion(_own_job)
	_own_job = -1
	if _own_got == null:               # not a song after all, try the next file
		_own_fails += 1
		if _own_fails < _own_files.size(): _own_fetch()
		return
	_own_fails = 0
	if _own_wait: _own_next()


## Starts the song that is ready and loads the one after it.
func _own_next() -> void:
	if _own_got == null:
		if _own_files.size() == 1 and _own.stream: _own.play()
		else:
			_own_wait = true
			_own_fetch()
		return
	_own_wait = false
	_own_on = true
	_tone.resonance = 0.7
	_own_gain = _own_got_gain
	_own.stream = _own_got
	_own_got = null
	_own.volume_linear = 0.0
	_own.play()
	if _own_files.size() > 1: _own_fetch()


func _exit_tree() -> void:
	if _own_job >= 0: WorkerThreadPool.wait_for_task_completion(_own_job)
