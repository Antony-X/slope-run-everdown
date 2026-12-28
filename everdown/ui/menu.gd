extends Control
## The pause menu. It draws itself, so every row looks and behaves the same with mouse and keyboard.
signal chosen(what: String)          ## "continue", "restart", "quit"
signal changed(key: String)          ## a setting was changed

const Type := preload("res://ui/type.gd")
const LEFT := 300.0
const CONTROL := 1060.0              ## where sliders and values start
const SLIDER := 520.0
const PAGES := {
	"main": [["Continue", "do", "continue"], ["Restart from the top", "do", "restart"], ["Settings", "page", "settings"],
		["Records", "page", "records"], ["Quit", "do", "quit"]],
	"settings": [["Mouse sensitivity", "slide", "mouse_sens", 0.2, 3.0], ["Volume", "slide", "volume", 0.0, 1.0], ["Music", "slide", "music", 0.0, 1.0],
		["Field of view", "slide", "fov", 0.8, 1.25], ["Camera shake", "slide", "shake", 0.0, 1.5], ["Rivals", "flip", "rivals"],
		["Full screen", "flip", "full_screen"], ["Back", "page", "main"]],
	"records": [["Back", "page", "main"]],
}
const TITLES := {"main": "Everdown", "settings": "Settings", "records": "Records"}

var records: Array = []              ## [[label, value], ...] filled by ui.gd
var page := "main"
var sel := 0
var ink := Color.CYAN
var _light := Type.face(300)
var _bold := Type.face(600)
var _wash := GradientTexture2D.new()
var _ball_y := -1.0
var _roll := 0.0
var _drag := false


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var g := Gradient.new()
	g.set_color(0, Color(0.0, 0.0, 0.03, 0.93))
	g.set_color(1, Color(0.0, 0.0, 0.03, 0.45))
	_wash.gradient = g
	_wash.width = 256
	_wash.height = 4
	visible = false


func open() -> void:
	visible = true
	modulate.a = 0.0
	_drag = false
	go("main", 0)


func go(to: String, row := 0) -> void:
	page = to
	sel = row
	_ball_y = _row_y(sel)
	queue_redraw()


func tick(real_dt: float) -> void:
	if modulate.a < 1.0: modulate.a = minf(1.0, modulate.a + real_dt * 9.0)
	var want := _row_y(sel)
	if absf(want - _ball_y) > 0.2:
		var step := (want - _ball_y) * (1.0 - exp(-real_dt * 26.0))
		_ball_y += step
		_roll += step / 17.0
		queue_redraw()


func _rows() -> Array:
	return PAGES[page]


func _row_h() -> float:
	return 112.0 if page == "main" else 84.0


func _top() -> float:
	var n := _rows().size() + (records.size() if page == "records" else 0)
	return size.y * 0.5 - n * _row_h() * 0.5 + 70.0


## Centre line of a row.
func _row_y(i: int) -> float:
	var skip := records.size() + 0.4 if page == "records" else (0.4 if _rows()[i][0] == "Back" else 0.0)
	return _top() + (i + skip + 0.5) * _row_h()


func _text(font: Font, at: Vector2, s: String, px: int, c: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	# Capitals are 0.7 of the size and glyphs carry a little empty space on the left: both are taken out here.
	draw_string(font, at + Vector2(px * -0.055, px * 0.35), s, align, width, px, c)


func _draw() -> void:
	draw_texture_rect(_wash, Rect2(Vector2.ZERO, size), false)
	if page != "main": draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0.03, 0.6))
	_text(_light, Vector2(LEFT, _top() - 130.0), TITLES[page], 132, Color.WHITE)
	var px := 64 if page == "main" else 44
	if page == "records":
		for i in records.size():
			var y := _top() + (i + 0.5) * _row_h()
			_text(_light, Vector2(LEFT, y), records[i][0], px, Color(1, 1, 1, 0.75))
			_text(_bold, Vector2(CONTROL, y), records[i][1], px, Color.WHITE)
	for i in _rows().size():
		var row: Array = _rows()[i]
		var y := _row_y(i)
		var c := Color.WHITE if i == sel else Color(1, 1, 1, 0.62)
		_text(_light, Vector2(LEFT, y), row[0], px, c)
		if row[1] == "slide": _draw_slider(row, y, i == sel)
		if row[1] == "flip": _draw_flip(row, y)
	_draw_ball(Vector2(LEFT - 62.0, _ball_y), 17.0)


func _draw_ball(at: Vector2, r: float) -> void:
	draw_circle(at, r, ink, true, -1.0, true)
	draw_arc(at, r * 0.55, _roll, _roll + 2.0, 12, Color(0, 0, 0.05, 0.8), 4.0, true)


func _draw_slider(row: Array, y: float, on: bool) -> void:
	var v := float(Game.settings[row[2]])
	var f := clampf(inverse_lerp(row[3], row[4], v), 0.0, 1.0)
	draw_rect(Rect2(CONTROL, y - 2.0, SLIDER, 4.0), Color(1, 1, 1, 0.26))
	draw_rect(Rect2(CONTROL, y - 2.0, SLIDER * f, 4.0), ink if on else Color(1, 1, 1, 0.8))
	draw_circle(Vector2(CONTROL + SLIDER * f, y), 13.0, Color.WHITE, true, -1.0, true)
	_text(_bold, Vector2(CONTROL + SLIDER + 30.0, y), "%d%%" % roundi(v * 100.0), 40, Color.WHITE if on else Color(1, 1, 1, 0.75), HORIZONTAL_ALIGNMENT_RIGHT, 120.0)


func _draw_flip(row: Array, y: float) -> void:
	var on: bool = Game.settings[row[2]]
	for i in 2:
		var mine := on == (i == 0)
		var x := CONTROL + i * 130.0
		_text(_bold, Vector2(x, y), ["On", "Off"][i], 40, Color.WHITE if mine else Color(1, 1, 1, 0.5))
		if mine: draw_rect(Rect2(x, y + 28.0, 50.0 if i == 0 else 60.0, 4.0), ink)


func _activate() -> void:
	var row: Array = _rows()[sel]
	match row[1]:
		"do": chosen.emit(row[2])
		"page":
			if row[2] == "main": back()
			else: go(row[2])
		"flip": _flip(row)


func back() -> void:
	if page == "main": chosen.emit("continue")
	else: go("main", 2 if page == "settings" else 3)


func _flip(row: Array) -> void:
	Game.settings[row[2]] = not Game.settings[row[2]]
	changed.emit(row[2])
	queue_redraw()


func _slide_to(row: Array, v: float) -> void:
	Game.settings[row[2]] = clampf(snappedf(v, 0.01), row[3], row[4])
	changed.emit(row[2])
	queue_redraw()


func _slide_mouse(x: float) -> void:
	var row: Array = _rows()[sel]
	_slide_to(row, lerpf(row[3], row[4], clampf((x - CONTROL) / SLIDER, 0.0, 1.0)))


func _hit(at: Vector2) -> int:
	for i in _rows().size():
		if absf(at.y - _row_y(i)) < _row_h() * 0.5 and at.x > LEFT - 110.0 and at.x < CONTROL + SLIDER + 220.0: return i
	return -1


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		if _drag: _slide_mouse(e.position.x)
		else:
			var h := _hit(e.position)
			if h >= 0 and h != sel:
				sel = h
				queue_redraw()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		var h := _hit(e.position)
		if e.pressed and h >= 0:
			sel = h
			_drag = _rows()[h][1] == "slide" and e.position.x > CONTROL - 30.0
			if _drag: _slide_mouse(e.position.x)
			queue_redraw()
		elif not e.pressed:
			if not _drag and h >= 0 and h == sel: _activate()
			_drag = false
	accept_event()


## Keyboard, called by ui.gd while the menu is open.
func key(code: Key) -> void:
	var row: Array = _rows()[sel]
	var side := int(code in [KEY_RIGHT, KEY_D]) - int(code in [KEY_LEFT, KEY_A])
	match code:
		KEY_UP, KEY_W: sel = posmod(sel - 1, _rows().size())
		KEY_DOWN, KEY_S: sel = posmod(sel + 1, _rows().size())
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _activate()
	if side != 0:
		if row[1] == "slide": _slide_to(row, float(Game.settings[row[2]]) + side * 0.05)
		if row[1] == "flip" and Game.settings[row[2]] != (side < 0): _flip(row)
	queue_redraw()
