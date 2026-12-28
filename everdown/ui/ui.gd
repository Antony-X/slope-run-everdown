extends CanvasLayer
## Everything drawn over the game: speed, depth, place, chain, launch ring, pop words, first hints and the pause menu.
const Type := preload("res://ui/type.gd")
const Menu := preload("res://ui/menu.gd")
const Bar := preload("res://ui/bar.gd")
const KMH := 3.6
const LET_GO := 0.12                   ## seconds before the edge when letting go is perfect

# One grid for the whole screen (in a 2560 x 1440 space): the same margin on all sides, three rows of text, four sizes.
const M := 80.0                        ## from the edge of the screen to the visible edge of a glyph
const ROW1 := 153.0                    ## baselines from the top
const ROW2 := 217.0
const ROW3 := 265.0
const HERO := 160
const BIG := 104
const WORD := 64
const SMALL := 34
const BLOCK := 560.0                   ## width of the speed block, bottom left
const LINE_FROM := 500                 ## metres without a mistake before the line is shown

var _light := Type.face(300, 88)
var _mid := Type.face(400)
var _bold := Type.face(700)
var _hud := Control.new()
var _menu := Menu.new()
var _bar := Bar.new()
var _ring := ColorRect.new()
var _ring_mat := ShaderMaterial.new()
var _speed: Label
var _depth: Label
var _place: Label
var _ahead: Label
var _dot := Dot.new()
var _chain: Label
var _unit: Label
var _line: Label
var _region: Label
var _pop: Label                        ## the word on screen now: _pop_big or _pop_small
var _pop_big: Label
var _pop_small: Label
var _pop_sub: Label
var _hint := PanelContainer.new()

var _file := "user://settings.cfg"
var _live := true                      ## false in automatic tests: leave the mouse, the window and the files alone
var _frames := 0
var _clock := 0.0
var _slow_clock := 0.0
var _speed_now := 0.0
var _speed_int := -1
var _depth_int := -1
var _digits := 0
var _digit_w := 0.0
var _line_int := 0
var _line_a := 0.0
var _place_int := -1
var _ahead_text := ""
var _place_bump := 0.0
var _shades: Array[Control] = []
var _shade_now := Color.BLACK
var _ink := Color.WHITE
var _alt := Color.WHITE
var _region_t := 99.0
var _pop_t := 99.0
var _pop_rank := 0
var _pop_life := 1.0
var _waiting: Array[Array] = []        ## important words that wait for the place to be free
var _silk_wait := 0.0
var _pass_wait := 0.0
var _passed := ""
var _passing := ""                     ## a rival just passed, not said yet
var _pass_hold := 0.0
var _record_wait := 0.0
var _burst := 1.0
var _burst_power := 0.0
var _ring_alpha := 0.0
var _load_was := 0.0
var _hints_on := false
var _hint_i := -1
var _hint_t := 0.0
var _hint_wait := 0.8
var _did: Array[float] = [0.0, 0.0, 0.0, 0.0]   ## seconds the player has done what each hint asks


func _ready() -> void:
	layer = 10
	_live = OS.get_cmdline_user_args().is_empty() and DisplayServer.get_name() != "headless"
	Game.settings["full_screen"] = true
	_build_hints()
	if _live: _load_settings()
	_hints_on = _hints_on or not _live
	_build()
	Game.landed.connect(_on_landed)
	Game.released.connect(_on_released)
	Game.chain_changed.connect(_on_chain)
	Game.chain_dropped.connect(_on_dropped)
	Game.region_changed.connect(_on_region)
	Game.rival_passed.connect(_on_passed)
	Game.record_beaten.connect(_on_record)
	Game.run_started.connect(_on_run_started)
	if _live: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


class Dot extends Control:
	var color := Color.WHITE:
		set(v):
			if v == color: return
			color = v
			queue_redraw()
	func _draw() -> void:
		draw_circle(size * 0.5, size.x * 0.5 + 3.0, Color(0, 0, 0.03, 0.4), true, -1.0, true)
		draw_circle(size * 0.5, size.x * 0.5, color, true, -1.0, true)


# ---------------------------------------------------------------- build

func _build() -> void:
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)
	_shade(false)
	_shade(true)

	_ring_mat.shader = load("res://ui/ring.gdshader")
	_ring.material = _ring_mat
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_ring)

	_place = _write(_light, BIG, M, ROW1, Vector2.ZERO)
	_put(_dot, Rect2(M, ROW2 - 23.0, 22, 22), Vector2.ZERO)
	_dot.visible = false
	_ahead = _write(_mid, SMALL, M + 36.0, ROW2, Vector2.ZERO)

	_depth = _write(_light, BIG, -M, ROW1, Vector2(1.0, 0.0), HORIZONTAL_ALIGNMENT_RIGHT)
	_write(_mid, SMALL, -M, ROW2, Vector2(1.0, 0.0), HORIZONTAL_ALIGNMENT_RIGHT).text = "metres down"
	_line = _write(_mid, SMALL, -M, ROW3, Vector2(1.0, 0.0), HORIZONTAL_ALIGNMENT_RIGHT)

	_speed = _write(_light, HERO, M, -M - 52.0, Vector2(0.0, 1.0))
	_digit_w = _light.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, HERO).x
	_unit = _write(_mid, SMALL, M, -M - 52.0, Vector2(0.0, 1.0))
	_unit.text = "km/h"
	_chain = _write(_mid, SMALL, M + BLOCK, -M - 52.0, Vector2(0.0, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	_put(_bar, Rect2(M, -M - Bar.TALL, BLOCK, Bar.TALL), Vector2(0.0, 1.0))

	# Every word has the same place: top centre, on the rows of the numbers beside it. Hints sit one row lower.
	_region = _write(_light, BIG, 0.0, ROW1, Vector2(0.5, 0.0), HORIZONTAL_ALIGNMENT_CENTER)
	_pop_big = _write(_bold, BIG, 0.0, ROW1, Vector2(0.5, 0.0), HORIZONTAL_ALIGNMENT_CENTER)
	_pop_small = _write(_bold, WORD, 0.0, ROW1, Vector2(0.5, 0.0), HORIZONTAL_ALIGNMENT_CENTER)
	_pop_sub = _write(_mid, SMALL, 0.0, ROW2, Vector2(0.5, 0.0), HORIZONTAL_ALIGNMENT_CENTER)
	_pop = _pop_small
	_place.pivot_offset = Vector2(0, _light.get_ascent(BIG) - 36.0)
	for l: Label in [_pop_big, _pop_small]: l.pivot_offset = Vector2(WIDE * 0.5, _bold.get_ascent(l.label_settings.font_size) - l.label_settings.font_size * 0.35)

	_hud.add_child(_hint)
	_hint.anchor_left = 0.5
	_hint.anchor_right = 0.5
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 256.0
	_hint.modulate.a = 0.0

	add_child(_menu)
	_menu.chosen.connect(_on_menu)
	_menu.changed.connect(_on_setting)
	# Draw every glyph once in the first frames, nearly invisible, so none is made while playing.
	_region.text = "Neon Reef Sunrise The Deep Ember Fall Aurora"
	for l: Label in [_pop_big, _pop_small]: l.text = "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz"
	_pop_sub.text = "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz 0123456789.,:/"
	_ahead.text = "ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz"
	_chain.text = "Combo 0123456789"
	_depth.text = "0123456789,"
	_line.text = "0123456789, m without a mistake"
	_speed.text = "0123456789"
	_place.text = "1st 2nd 3rd 4th"
	for l: Label in [_region, _pop_big, _pop_small, _pop_sub, _line, _speed, _depth, _place, _ahead, _chain]: l.modulate.a = 0.02


const WIDE := 1600.0

## A line of text whose visible edge is at x and whose baseline is at y, both counted from the anchor.
func _write(font: Font, px: int, x: float, y: float, anchor: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Type.label(font, px, align)
	var side := px * 0.055                 # the empty space a glyph carries on its side
	var left := x - side
	if align == HORIZONTAL_ALIGNMENT_RIGHT: left = x - WIDE + side
	elif align == HORIZONTAL_ALIGNMENT_CENTER: left = x - WIDE * 0.5
	_put(l, Rect2(left, y - font.get_ascent(px), WIDE, font.get_height(px)), anchor)
	return l


func _put(c: Control, r: Rect2, anchor: Vector2) -> Control:
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = r.position.x
	c.offset_top = r.position.y
	c.offset_right = r.end.x
	c.offset_bottom = r.end.y
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(c)
	return c


## The sky darkens a little towards the top, and so does the bottom left corner, so white text stays readable on bright skies.
func _shade(corner: bool) -> void:
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	g.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.66), Color(1, 1, 1, 0.46), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128 if corner else 4
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL if corner else GradientTexture2D.FILL_LINEAR
	t.fill_from = Vector2(0.0, 1.0) if corner else Vector2.ZERO
	t.fill_to = Vector2(1.0, 1.0) if corner else Vector2(0.0, 1.0)
	var x := TextureRect.new()
	x.texture = t
	x.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_put(x, Rect2(0, -600, 1150, 600) if corner else Rect2(0, 0, 0, 540), Vector2(0.0, 1.0 if corner else 0.0))
	if not corner: x.anchor_right = 1.0
	_shades.append(x)


# ---------------------------------------------------------------- every frame

func tick(dt: float, real_dt: float) -> void:
	_frames += 1
	if _frames == 4:
		for l: Label in [_region, _pop_big, _pop_small, _pop_sub, _line]: l.modulate.a = 0.0
		for l: Label in [_speed, _depth, _place, _ahead, _chain]: l.modulate.a = 1.0
		_speed_int = -1
		_depth_int = -1
		_chain.text = ""
		_ahead.text = ""
		_place.text = ""
		_place_int = -1
	if Game.paused:
		_hud.modulate.a = maxf(0.0, _hud.modulate.a - real_dt * 12.0)
		_menu.tick(real_dt)
		return
	if _hud.modulate.a < 1.0: _hud.modulate.a = minf(1.0, _hud.modulate.a + real_dt * 8.0)
	_colours()
	_numbers(real_dt)
	_ring_tick(real_dt)
	if _frames < 5: return
	_words(real_dt)
	if _hints_on: _hints(real_dt)


func _colours() -> void:
	var a: Dictionary = Regions.LIST[Game.region % Regions.LIST.size()]
	var b: Dictionary = Regions.LIST[(Game.region + 1) % Regions.LIST.size()]
	_ink = (a.edge as Color).lerp(b.edge, Game.region_blend)
	_alt = a.alt
	# Darker behind the text where the sky is bright, in the colour of that sky.
	var light := lerpf((a.mid as Color).get_luminance(), (b.mid as Color).get_luminance(), Game.region_blend)
	var want := lerpf(0.45, 1.0, smoothstep(0.1, 0.45, light))
	var top := (a.up as Color).lerp(b.up, Game.region_blend)
	var tint := Color(top.r * 0.2, top.g * 0.2, top.b * 0.2 + 0.02, want)
	if not tint.is_equal_approx(_shade_now):
		_shade_now = tint
		for x in _shades: x.modulate = tint


func _numbers(real_dt: float) -> void:
	_speed_now = lerpf(_speed_now, Game.speed() * KMH, 1.0 - exp(-real_dt * 14.0))
	_clock += real_dt
	if _clock > 0.033:
		_clock = 0.0
		var s := roundi(_speed_now)
		if s != _speed_int:
			_speed_int = s
			_speed.text = str(s)
			var n := _speed.text.length()
			if n != _digits:
				_digits = n
				_unit.offset_left = M + _digit_w * n + 10.0
		var d := maxi(0, int(Game.depth()))
		if d != _depth_int:
			_depth_int = d
			_depth.text = Type.thousands(d)
	_slow_clock += real_dt
	if _slow_clock > 0.2:
		_slow_clock = 0.0
		_rivals()
		_run_line()
	var la := move_toward(_line_a, 1.0 if _line_int >= LINE_FROM else 0.0, real_dt * 3.0)
	if la != _line_a and _frames > 4:
		_line_a = la
		_line.modulate.a = la
	if _place_bump > 0.0:
		_place_bump = maxf(0.0, _place_bump - real_dt * 2.2)
		_place.modulate = Color.WHITE.lerp(_ink, _place_bump)
		_place.scale = Vector2.ONE * (1.0 + 0.22 * _place_bump * _place_bump)
	# Tier bar and slow motion line, redrawn only when something moved.
	var show_slow := 1.0 if Game.slow_charge < 0.995 else 0.0
	var sa := move_toward(_bar.slow_alpha, show_slow, real_dt * 5.0)
	var lost := maxf(0.0, _bar.lost - real_dt * 1.8)
	if absf(_bar.heat - Game.heat) > 0.004 or sa != _bar.slow_alpha or lost != _bar.lost or (sa > 0.0 and absf(_bar.slow - Game.slow_charge) > 0.001) or _bar.ink != _ink:
		_bar.heat = Game.heat
		_bar.slow = Game.slow_charge
		_bar.slow_alpha = sa
		_bar.lost = lost
		_bar.ink = _ink
		_bar.alt = _alt
		_bar.queue_redraw()


## Metres since the last mistake, once it is worth protecting. Fades out with its last value when it is lost.
func _run_line() -> void:
	var s: Node = get_parent().parts.get("score")
	var v: Variant = s.get("line") if s != null else null
	var m := int(v) if v != null else 0
	if m == _line_int: return
	_line_int = m
	if m >= LINE_FROM: _line.text = "%s m without a mistake" % Type.thousands(m)


func _rivals() -> void:
	var r: Node = get_parent().parts.get("rivals")
	var on: bool = r != null and bool(Game.settings.rivals) and "place" in r and int(r.place) > 0
	_place.visible = on
	_ahead.visible = on
	_dot.visible = on
	if not on: return
	var p := int(r.place)
	if p != _place_int:
		if _place_int > 0 and p < _place_int: _place_bump = 1.0
		_place_int = p
		_place.text = ordinal(p)
	var t := _ahead_line(r, p)
	if t != _ahead_text:
		_ahead_text = t
		_ahead.text = t


## Who to catch next, or who is closest behind when leading. The dot has the colour of that rival's ball.
func _ahead_line(r: Node, place: int) -> String:
	if not "list" in r: return ""
	var best: Dictionary = {}
	for x: Dictionary in r.list:
		if bool(x.ahead) != (place > 1): continue
		if best.is_empty() or absf(x.gap) < absf(best.gap): best = x
	if best.is_empty(): return ""
	_dot.color = best.colour
	return "%s %d m %s" % [best.name, maxi(1, roundi(absf(best.gap))), "ahead" if place > 1 else "behind"]


static func ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]: return "%dth" % n
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]


func _ring_tick(real_dt: float) -> void:
	var b: BallSim = Game.ball
	var want := 0.0
	var gap := 1.0
	var now := 0.0
	if b.grounded and b.ramp != null and b.load > 0.02:
		want = 1.0
		var along := maxf(1.0, b.vel.length())
		var t := (b.ramp.length - b.sl.x) / along
		gap = clampf(t / 0.9, 0.0, 1.0)
		now = 1.0 - smoothstep(LET_GO, LET_GO * 1.6, t) if b.load > 0.5 else 0.0
	elif b.load > 0.02 and b.air_time < 0.16:          # just past the edge, letting go still counts
		want = 1.0
		gap = 0.0
		now = 1.0 if b.load > 0.5 else 0.0
	var leaking := b.grounded and b.load < _load_was and b.load > 0.02     # in the air it always runs out, that is no mistake
	_load_was = b.load
	_burst = minf(1.0, _burst + real_dt * 3.2)
	if _burst < 1.0 and want == 0.0: want = _burst_power
	_ring_alpha = move_toward(_ring_alpha, want, real_dt * (9.0 if want > _ring_alpha else 7.0))
	var on := _ring_alpha > 0.003 or _frames < 5
	if on != _ring.visible: _ring.visible = on
	if not on: return
	var cam: Camera3D = Game.cam
	var away := maxf(2.0, -(cam.global_transform.affine_inverse() * b.pos).z)
	var screen := _hud.size
	var ball_px := screen.y * 0.5 / (away * tan(deg_to_rad(cam.fov) * 0.5))
	var half := maxf(ball_px * 1.45, 74.0) * 2.0       # the ring itself sits at half the square
	_ring.size = Vector2(half, half) * 2.0
	_ring.position = cam.unproject_position(b.pos) - _ring.size * 0.5
	_ring_mat.set_shader_parameter("alpha", _ring_alpha)
	_ring_mat.set_shader_parameter("fill", b.load if _burst >= 1.0 else 0.0)
	_ring_mat.set_shader_parameter("gap", gap)
	_ring_mat.set_shader_parameter("now", now)
	_ring_mat.set_shader_parameter("burst", _burst if _burst < 1.0 else 0.0)
	_ring_mat.set_shader_parameter("ink", _alt if leaking else _ink)


# ---------------------------------------------------------------- words

func _words(real_dt: float) -> void:
	_silk_wait -= real_dt
	_pass_wait -= real_dt
	_record_wait -= real_dt
	_say_passed(real_dt)
	if _region_t < REGION_LIFE:
		_region_t += real_dt
		_region.modulate.a = smoothstep(0.0, 0.4, _region_t) * (1.0 - smoothstep(REGION_LIFE - 0.7, REGION_LIFE, _region_t))
	elif _pop_t >= _pop_life and not _waiting.is_empty():
		var w: Array = _waiting.pop_front()
		_pop_show(w[0], w[1], w[2], w[3])
	if _pop_t < _pop_life:
		_pop_t += real_dt
		# Drops in large, lands, rests, then fades.
		var a := clampf(_pop_t / 0.11, 0.0, 1.0)
		var k := 1.0 + 0.35 * pow(1.0 - a, 2.0) - 0.04 * sin(clampf((_pop_t - 0.11) / 0.16, 0.0, 1.0) * PI)
		var out := smoothstep(_pop_life - 0.3, _pop_life, _pop_t)
		_pop.scale = Vector2(k, k)
		_pop.modulate.a = a * (1.0 - out)
		_pop_sub.modulate.a = smoothstep(0.06, 0.18, _pop_t) * (1.0 - out)


const REGION_LIFE := 2.8

## One word at a time. Rank 1 and 2 are small and are dropped when the place is taken, 3 and 4 are large and wait.
func pop(word: String, sub := "", rank := 1, colour := Color.WHITE) -> void:
	var taken := _region_t < REGION_LIFE or (_pop_t < _pop_life and _pop_rank >= rank)
	if rank < 3 and (taken or _hint.modulate.a > 0.0): return
	if taken:
		if _waiting.size() < 3: _waiting.append([word, sub, rank, colour])
		return
	_pop_show(word, sub, rank, colour)


func _pop_show(word: String, sub: String, rank: int, colour: Color) -> void:
	_pop.modulate.a = 0.0
	_pop = _pop_big if rank >= 3 else _pop_small
	_pop_rank = rank
	_pop_t = 0.0
	_pop_life = 1.9 if rank >= 3 else 1.0
	_pop.text = word
	_pop.label_settings.font_color = colour
	_pop_sub.text = sub


func _on_landed(quality: float, _s: float, _p: Vector3, _n: Vector3, air: float) -> void:
	if quality > 0.9 and air > 0.6 and _silk_wait <= 0.0:
		_silk_wait = 4.0             # the sound and the splash answer every one, the word only now and then
		pop("Perfect", "", 1)


func _on_released(power: float) -> void:
	_burst = 0.0
	_burst_power = clampf(power, 0.25, 1.0)
	_did[1] = 1.0


func _on_chain(chain: int, tier: int) -> void:
	_chain.text = "Combo %d" % chain if chain > 1 else ""
	if tier == 5 and _bar.get_meta("tier", 0) < 5: pop("Full speed", "", 3, _ink.lerp(Color.WHITE, 0.55))
	_bar.set_meta("tier", tier)


func _on_dropped(old: int, _new: int) -> void:
	_bar.lost = 1.0
	_bar.lost_at = clampi(old - 1, 0, 4)


## A new run starts clean: no word, combo or place left over from the last one.
func _on_run_started() -> void:
	_waiting.clear()
	_pop_t = 99.0
	_pop.modulate.a = 0.0
	_pop_sub.modulate.a = 0.0
	if _region.text != str(Regions.LIST[0].title):
		_region_t = 99.0
		_region.modulate.a = 0.0
	_chain.text = ""
	_bar.lost = 0.0
	_bar.set_meta("tier", 0)
	_line_a = 0.0
	_line.modulate.a = 0.0
	_line_int = 0
	_place_int = -1
	_silk_wait = 0.0
	_pass_wait = 0.0
	_passing = ""
	_record_wait = 0.0


func _on_region(_i: int, title: String) -> void:
	_region.text = title
	_region_t = minf(0.0, _pop_t - _pop_life)        # after the word that is there now


const PASS_AGAIN := 20.0               ## seconds before the same name is shown again, another name may come after 5

func _on_passed(who: String, we_passed: bool) -> void:
	if we_passed:
		_passing = who
		_pass_hold = 1.0
	elif who == _passing: _passing = ""


## Said only when we are still in front a second later, so it never disagrees with the place in the corner.
func _say_passed(real_dt: float) -> void:
	_pass_hold -= real_dt
	if _passing == "" or _pass_hold > 0.0: return
	var who := _passing
	_passing = ""
	if _pass_wait > (PASS_AGAIN - 5.0 if who != _passed else 0.0): return
	_pass_wait = PASS_AGAIN
	_passed = who
	pop("Passed %s" % who, "", 2)


## The titles of score.gd in words that need no explaining.
const PLAIN := {"Longest line": "Without a mistake", "Best chain": "Best combo", "Silk landings": "Perfect landings", "Gaps threaded": "Narrow gaps passed"}

func _on_record(what: String, value: float) -> void:
	if _record_wait > 0.0 and what != "Depth": return     # several fall together at the end of a good run, all are in the menu
	_record_wait = 10.0
	var title: String = Type.thousands(int(what)) + " m" if what.ends_with(" m") else PLAIN.get(what, what)
	pop("New record", "%s %s" % [title, _record_value(what, value)], 4, _ink.lerp(Color.WHITE, 0.55))


## The value in the player's units. `what` is a title from score.gd, or a distance such as "3000 m" with a time.
static func _record_value(what: String, v: float) -> String:
	if what == "Top speed": return "%s km/h" % Type.thousands(roundi(v * KMH))
	if what == "Depth" or what == "Longest line": return "%s m" % Type.thousands(int(v))
	if what == "Distance": return "%.1f km" % (v / 1000.0)
	if what == "Longest flight": return "%.1f s" % v
	v = snappedf(v, 0.1)
	if what.ends_with(" m"): return "in %d:%04.1f" % [int(v / 60.0), fmod(v, 60.0)]
	return Type.thousands(int(v))


# ---------------------------------------------------------------- first hints

const HINTS := [
	["Steer with the mouse or", "[A]", "[D]"],
	["Hold", "[Space]", "on a ramp, let go at the edge to jump"],
	["Hold", "[Space]", "in the air to dive"],
	["Hold", "[Shift]", "for slow motion"],
]

## Each hint leaves the moment the player has done it, and is skipped when it was done before.
func _hints(real_dt: float) -> void:
	if absf(Game.steer) > 0.35: _did[0] += real_dt
	if Game.heavy and Game.ball.air_time > 0.3: _did[2] += real_dt
	if Game.slowmo: _did[3] += real_dt
	if _hint_i >= 0 and _hint_i < HINTS.size():
		_hint_t += real_dt
		var leave := _did[_hint_i] > 0.3 or _hint_t > 7.0
		_hint.modulate.a = clampf(_hint.modulate.a + real_dt * (-7.0 if leave else 4.0), 0.0, 1.0)
		if not leave or _hint.modulate.a > 0.0: return
		_hint_i += HINTS.size()                       # done, now a short rest
		_hint_wait = 0.7
		return
	_hint_wait -= real_dt
	if _hint_wait > 0.0: return
	var next := posmod(_hint_i, HINTS.size()) + 1 if _hint_i >= 0 else 0
	while next < HINTS.size() and _did[next] > 0.3: next += 1
	if next == 1 and not Game.ball.grounded: return       # that one is about ramps
	if next == 2 and Game.ball.air_time < 0.2: return     # and that one about the air
	if next < HINTS.size():
		_hint_i = next
		_hint_t = 0.0
		for k in HINTS.size(): _hint.get_child(k).visible = k == next
	else:
		_hints_on = false
		_hint.visible = false
		_save_settings()


func _build_hints() -> void:
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0, 0, 0.04, 0.5)
	pill.set_corner_radius_all(36)
	pill.content_margin_left = 34
	pill.content_margin_right = 34
	pill.content_margin_top = 12
	pill.content_margin_bottom = 12
	_hint.add_theme_stylebox_override("panel", pill)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0.1)
	box.border_color = Color(1, 1, 1, 0.8)
	box.set_border_width_all(2)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 2
	box.content_margin_bottom = 2
	for h: Array in HINTS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for part: String in h:
			var l := Type.label(_mid, SMALL)
			l.text = part.trim_prefix("[").trim_suffix("]")
			l.label_settings.outline_size = 0
			l.label_settings.stacked_outline_count = 0
			if part.begins_with("["): l.add_theme_stylebox_override("normal", box)
			row.add_child(l)
		_hint.add_child(row)
		row.visible = false


# ---------------------------------------------------------------- pause, menu and settings

const PAD := {JOY_BUTTON_START: KEY_ESCAPE, JOY_BUTTON_B: KEY_ESCAPE, JOY_BUTTON_A: KEY_ENTER, JOY_BUTTON_DPAD_UP: KEY_UP,
	JOY_BUTTON_DPAD_DOWN: KEY_DOWN, JOY_BUTTON_DPAD_LEFT: KEY_LEFT, JOY_BUTTON_DPAD_RIGHT: KEY_RIGHT}

func _input(e: InputEvent) -> void:
	if not e.is_pressed(): return
	var code := KEY_NONE
	if e is InputEventKey: code = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
	elif e is InputEventJoypadButton and (Game.paused or e.button_index == JOY_BUTTON_START): code = PAD.get(e.button_index, KEY_NONE)
	if code == KEY_NONE: return
	if code == KEY_ESCAPE and not e.is_echo():
		if Game.paused: _menu.back()
		else: pause(true)
	elif code == KEY_R and not e.is_echo():
		restart()
	elif Game.paused:
		if not e.is_echo() or code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D]: _menu.key(code)
	else: return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _live and not Game.paused and _frames > 5: pause(true)
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _live and not Game.paused: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if what == NOTIFICATION_WM_CLOSE_REQUEST: _save_settings()


func pause(on: bool) -> void:
	if on == Game.paused: return
	Game.paused = on
	if on:
		_menu.ink = _ink
		_menu.records = _records()
		_menu.open()
	else:
		_menu.visible = false
		_save_settings()
	if _live: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	Game.paused_changed.emit(on)


func restart() -> void:
	pause(false)
	get_parent().restart()


func _on_menu(what: String) -> void:
	match what:
		"continue": pause(false)
		"restart": restart()
		"quit":
			_save_settings()
			get_tree().quit()


func _records() -> Array:
	var s: Node = get_parent().parts.get("score")
	var out := []
	if s == null or not "best" in s: return out
	for row: Array in [["top_speed", "Top speed"], ["depth", "Depth"], ["line", "Longest line"], ["air", "Longest flight"], ["chain", "Best chain"], ["silks", "Silk landings"],
		["smashed", "Walls broken"], ["threaded", "Gaps threaded"], ["score", "Score"]]:
		var v := maxf(float(s.best.get(row[0], 0.0)), float(s.run.get(row[0], 0.0)))
		if v > 0.0: out.append([PLAIN.get(row[1], row[1]), _record_value(row[1], v)])
	return out


func _on_setting(key: String) -> void:
	if key == "full_screen" and _live: _apply_window()


func _apply_window() -> void:
	var w := get_window()
	if Game.settings.full_screen: w.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
	else:
		w.mode = Window.MODE_WINDOWED
		w.size = DisplayServer.screen_get_size(w.current_screen) * 2 / 3
		w.move_to_center()


func _load_settings() -> void:
	_hints_on = true
	var c := ConfigFile.new()
	if c.load(_file) != OK: return
	for k: String in Game.settings:
		var v: Variant = c.get_value("settings", k, null)
		if typeof(v) == typeof(Game.settings[k]): Game.settings[k] = v
	_hints_on = not bool(c.get_value("seen", "hints", false))
	if not Game.settings.full_screen: _apply_window()


func _save_settings() -> void:
	if not _live: return
	var c := ConfigFile.new()
	for k: String in Game.settings: c.set_value("settings", k, Game.settings[k])
	c.set_value("seen", "hints", not _hints_on)
	c.save(_file)
