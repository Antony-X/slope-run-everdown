extends CanvasLayer
## Everything drawn over the game: the score, the speed, short words, the end of a run and the pause menu.
const Type := preload("res://ui/type.gd")
const Menu := preload("res://ui/menu.gd")
const M := 80.0                        ## from the edge of the screen, in a 2560 x 1440 space
const PAD := {JOY_BUTTON_START: KEY_ESCAPE, JOY_BUTTON_B: KEY_ESCAPE, JOY_BUTTON_A: KEY_ENTER, JOY_BUTTON_Y: KEY_E, JOY_BUTTON_DPAD_UP: KEY_UP,
	JOY_BUTTON_DPAD_DOWN: KEY_DOWN, JOY_BUTTON_DPAD_LEFT: KEY_LEFT, JOY_BUTTON_DPAD_RIGHT: KEY_RIGHT}

var _light := Type.face(300, 88)
var _mid := Type.face(400)
var _bold := Type.face(700)
var _hud := Control.new()
var _over := Control.new()
var _menu := Menu.new()
var _score: Label
var _best: Label
var _speed: Label
var _unit: Label
var _pop: Label
var _hint: Label
var _end_score: Label
var _end_best: Label
var _slow := ColorRect.new()
var _file := "user://slope.cfg"
var _live := true                      ## false in automatic tests: leave the mouse, the window and the files alone
var _frames := 0
var _bump := 0.0
var _pop_t := 99.0
var _hint_t := 0.0
var _over_t := 0.0
var _speed_now := 0.0
var _speed_int := -1
var _new_best := false
var _seen := false                     ## the player has steered in an earlier run


func _ready() -> void:
	layer = 10
	_live = OS.get_cmdline_user_args().is_empty() and DisplayServer.get_name() != "headless"
	if _live: _load()
	_build()
	Game.run_started.connect(_on_start)
	Game.revived.connect(func() -> void: _show_over(false))
	Game.passed.connect(_on_passed)
	Game.died.connect(_on_died)
	Game.boosted.connect(func(_a: float) -> void: _say("Faster"))
	Game.near_miss.connect(func(c: float, _p: Vector3) -> void:
		if c > 0.45: _say("Close"))
	if _live: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------------------------------------------------------------- build

func _build() -> void:
	for c: Control in [_hud, _over]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(c)
	_score = _write(_hud, _light, 200, Vector2(0.5, 0.0), 40.0)
	_best = _write(_hud, _mid, 34, Vector2(0.5, 0.0), 258.0)
	_pop = _write(_hud, _bold, 76, Vector2(0.5, 0.0), 330.0)
	_pop.modulate.a = 0.0
	_hint = _write(_hud, _mid, 42, Vector2(0.5, 0.0), 440.0)
	_hint.text = "A and D or the mouse to steer"
	_speed = _write(_hud, _light, 128, Vector2(0.0, 1.0), -M - 130.0, HORIZONTAL_ALIGNMENT_RIGHT)
	_speed.offset_left = M
	_speed.offset_right = M + 232.0
	_unit = _write(_hud, _mid, 34, Vector2(0.0, 1.0), -M - 58.0, HORIZONTAL_ALIGNMENT_LEFT)
	_unit.offset_left = M + 250.0
	_unit.offset_right = M + 500.0
	_unit.text = "km/h"
	_hud.add_child(_slow)
	_slow.anchor_top = 1.0
	_slow.anchor_bottom = 1.0
	_slow.position = Vector2(M + 6.0, 0)
	_slow.offset_top = -M + 14.0
	_slow.offset_bottom = -M + 20.0
	_slow.color = Color(1, 1, 1, 0.9)

	var wash := ColorRect.new()
	wash.color = Color(0, 0, 0.03, 0.5)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.add_child(wash)
	_end_score = _write(_over, _light, 380, Vector2(0.5, 0.5), -400.0)
	_end_best = _write(_over, _mid, 56, Vector2(0.5, 0.5), 20.0)
	var keys := HBoxContainer.new()
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	keys.add_theme_constant_override("separation", 26)
	keys.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	keys.offset_left = -900.0
	keys.offset_right = 900.0
	keys.offset_top = 170.0
	keys.offset_bottom = 260.0
	_over.add_child(keys)
	_key(keys, "Space", "Play again")
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(70, 0)
	keys.add_child(gap)
	_key(keys, "E", "Continue")
	_over.visible = false

	add_child(_menu)
	_menu.chosen.connect(_on_menu)
	_menu.changed.connect(func(key: String) -> void:
		if key == "full_screen" and _live: _apply_window())


func _write(on: Control, font: Font, px: int, anchor: Vector2, top: float, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Type.label(font, px, align)
	l.anchor_left = anchor.x
	l.anchor_right = anchor.x
	l.anchor_top = anchor.y
	l.anchor_bottom = anchor.y
	l.offset_left = -900.0
	l.offset_right = 900.0
	l.offset_top = top
	l.offset_bottom = top + px * 1.2
	l.pivot_offset = Vector2(900.0, px * 0.6)
	on.add_child(l)
	return l


## A key cap and what it does.
func _key(row: HBoxContainer, cap: String, does: String) -> void:
	var p := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0.0)
	box.border_color = Color(1, 1, 1, 0.85)
	box.set_border_width_all(3)
	box.content_margin_left = 24.0
	box.content_margin_right = 24.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	p.add_theme_stylebox_override("panel", box)
	var a := Type.label(_bold, 46)
	a.text = cap
	p.add_child(a)
	row.add_child(p)
	var b := Type.label(_mid, 50)
	b.text = does
	row.add_child(b)


# ---------------------------------------------------------------- every frame

func tick(_dt: float, real_dt: float) -> void:
	_frames += 1
	_menu.visible = Game.paused
	if Game.paused:
		_menu.tick(real_dt)
		return
	_bump = maxf(0.0, _bump - real_dt * 5.0)
	_score.scale = Vector2.ONE * (1.0 + 0.10 * _bump * _bump)
	_speed_now = lerpf(_speed_now, Game.speed() * 3.6, 1.0 - exp(-real_dt * 12.0))
	var v := roundi(_speed_now)
	if v != _speed_int and _frames % 8 == 0:
		_speed_int = v
		_speed.text = str(v)
	_pop_t += real_dt
	_pop.modulate.a = clampf(minf(_pop_t * 14.0, (0.95 - _pop_t) * 5.0), 0.0, 1.0)
	_pop.scale = Vector2.ONE * (1.0 + 0.35 * exp(-_pop_t * 16.0))
	if not _seen and absf(Game.ball.vel.x) > 6.0 and Game.time > 0.5: _hint_t += real_dt
	_hint.modulate.a = move_toward(_hint.modulate.a, 0.0 if _seen or _hint_t > 0.8 or Game.dead else 1.0, real_dt * 4.0)
	var full: bool = Game.slow_charge >= 0.999
	_slow.modulate.a = move_toward(_slow.modulate.a, 0.0 if full else 1.0, real_dt * 4.0)
	_slow.size.x = 300.0 * Game.slow_charge
	if Game.dead:
		_over_t += real_dt
		if _over_t > 0.35 and not _over.visible: _show_over(true)
		_over.modulate.a = clampf((_over_t - 0.35) * 7.0, 0.0, 1.0)


func _say(word: String) -> void:
	if word == "Close" and _pop_t < 0.9: return
	_pop.text = word
	_pop_t = 0.0


func _show_over(on: bool) -> void:
	_over.visible = on
	_hud.visible = not on
	if not on: _over_t = 0.0


# ---------------------------------------------------------------- events

func _on_start() -> void:
	_show_over(false)
	_score.text = "0"
	_new_best = false
	_pop_t = 99.0
	_best.text = "Best %d" % Game.best if Game.best > 0 else ""


func _on_passed(n: int) -> void:
	_score.text = str(n)
	_bump = 1.0
	if Game.revives > 0 or n <= Game.best: return
	if not _new_best and Game.best > 0:
		_say("New best")
		Game.record_beaten.emit("count", n)
	_new_best = true
	Game.best = n
	_best.text = ""


func _on_died(_fell: bool) -> void:
	_over_t = 0.0
	_seen = _seen or Game.count > 3
	_end_score.text = str(Game.count)
	_end_best.text = "New best" if _new_best and Game.revives == 0 else ("Best %d" % Game.best if Game.best > 0 else "")
	_save()


# ---------------------------------------------------------------- keys, pause and settings

func _input(e: InputEvent) -> void:
	if not e.is_pressed(): return
	var code := KEY_NONE
	if e is InputEventKey: code = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
	elif e is InputEventMouseButton and Game.dead and not Game.paused and e.button_index == MOUSE_BUTTON_LEFT: code = KEY_SPACE
	elif e is InputEventJoypadButton and (Game.paused or Game.dead or e.button_index == JOY_BUTTON_START): code = PAD.get(e.button_index, KEY_NONE)
	if code == KEY_NONE: return
	if code == KEY_ESCAPE and not e.is_echo():
		if Game.paused: _menu.back()
		else: pause(true)
	elif Game.paused:
		if not e.is_echo() or code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D]: _menu.key(code)
	elif e.is_echo(): return
	elif code == KEY_R or (Game.dead and _over_t > 0.2 and code in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]): get_parent().restart()
	elif code == KEY_E and Game.dead: get_parent().revive()
	else: return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _live and not Game.paused and _frames > 5: pause(true)
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _live and not Game.paused: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if what == NOTIFICATION_WM_CLOSE_REQUEST: _save()


func pause(on: bool) -> void:
	if on == Game.paused: return
	Game.paused = on
	if on:
		_menu.ink = Color("4dc8ff")
		_menu.open()
	else:
		_menu.visible = false
		_save()
	if _live: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	Game.paused_changed.emit(on)


func _on_menu(what: String) -> void:
	match what:
		"continue": pause(false)
		"restart":
			pause(false)
			get_parent().restart()
		"quit":
			_save()
			get_tree().quit()


func _apply_window() -> void:
	var w := get_window()
	if Game.settings.full_screen: w.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
	else:
		w.mode = Window.MODE_WINDOWED
		w.size = DisplayServer.screen_get_size(w.current_screen) * 2 / 3
		w.move_to_center()


func _load() -> void:
	var c := ConfigFile.new()
	if c.load(_file) != OK: return
	for k: String in Game.settings:
		var v: Variant = c.get_value("settings", k, null)
		if typeof(v) == typeof(Game.settings[k]): Game.settings[k] = v
	Game.best = int(c.get_value("run", "best_2", 0))
	_seen = Game.best > 3
	if not Game.settings.full_screen: _apply_window()


func _save() -> void:
	if not _live: return
	var c := ConfigFile.new()
	c.load(_file)                      # keeps what other versions wrote
	for k: String in Game.settings: c.set_value("settings", k, Game.settings[k])
	c.set_value("run", "best_2", Game.best)
	c.save(_file)
