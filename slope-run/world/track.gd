extends Node3D
## The course: one track straight ahead (-Z) on a 45 degree slope. Runs of obstacles, then a tunnel with speed arrows, then a jump.
## The ball gains speed all the time and gets a hard push in every tunnel. Every part is sized by the time you have to react at
## the speed of that place, and carries the line a player can take (`ways`), which tests/bot.gd rides to prove that it can be done.
const G := 1.0                      ## slope of the track, metres down per metre forward
const AHEAD := 1150.0
const BEHIND := 70.0
const WIDE := 10.0
const NEAR := 45.0
const RAMPS := 160
const BLOCKS := 160
const TOWERS := 400
const TUBES := 24
const GONE := Transform3D(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(0, -9999, 0))     ## drawn as nothing
const CELL := 30.0                  ## metres of track per row of towers
const TALL := 6.5                   ## height of a red block over the track
const SUNK := 1.4                   ## and how deep it stands in it
# Speed forward in m/s. Along the slope it is 1.41 times that.
const FIRST := 46.0
const LAST := 132.0
const BUILD := 0.011                ## how much of the way to LAST is gained per second
const PUSH := 0.11                  ## and in every tunnel
const BURST := 9.0                  ## m/s on top of that inside a tunnel, it fades after it


## A red block. Touching it ends the run.
class Block:
	var pos := Vector3.ZERO           ## middle, render space
	var half := Vector3.ONE
	var frame := Basis.IDENTITY
	var slot := 0
	var swing := 0.0                  ## metres it moves to each side
	var rate := 0.0
	var phase := 0.0
	var home := Vector3.ZERO          ## the middle when it stands fully out, in the middle of its swing
	var sinks := false                ## goes down into the track and comes up again
	var up := 1.0                     ## 1 = fully out, 0 = under the track
	var tower := false
	var done := false

	func x_at(t: float) -> float:
		return home.x + swing * sin(rate * t + phase) if swing > 0.0 else home.x

	func up_at(t: float) -> float:
		return smoothstep(-0.15, 0.5, sin(rate * t + phase)) if sinks else 1.0


class Way:
	var z := 0.0                      ## be at x when you get here
	var x := 0.0
	var over := NAN                   ## the same for someone who rides over the tunnel
	var block: Block = null           ## a moving block: choose the free side
	var trio: Array[Block] = []       ## blocks that go up and down: choose the one that is down


var landing := {"ok": false, "pos": Vector3.ZERO, "normal": Vector3.UP, "time": 0.0, "ramp": null}
var path := PackedVector3Array()
var ramps: Array[Ramp] = []
var blocks: Array[Block] = []
var ways: Array[Way] = []
var safe: Ramp = null                 ## the last platform the ball stood on
var best_piece := -1                  ## the track after this many points gets golden edges: your best run ended here
var piece := 0
var stage := 0
var inside := false                   ## the ball is in a tunnel
var inside_x := 0.0                   ## and this is its middle
var last_us := 0

var names := {}                       ## part number -> its kind, for tests
var only := ""                        ## tests: build nothing but this part
var _near: Array[Ramp] = []
var _ends: Array[Vector2] = []        ## (part number, z where it ends)
var _towers: Array[Array] = []        ## [slot, position, size]
var _tubes: Array[Array] = []         ## [slot, roof]
var _gates: Array[Vector2] = []       ## z from, to of the red towers
var _ramp_mm := MultiMesh.new()
var _tube_mm := MultiMesh.new()
var _block_mm := MultiMesh.new()
var _tower_mm := MultiMesh.new()
var _ramp_n := 0
var _tube_n := 0
var _block_n := 0
var _tower_n := 0
var _tower_z := 0.0
var _at := Vector3.ZERO               ## where the next platform starts
var _gain := 0.0                      ## how far the speed has come
var _v := FIRST                       ## m/s forward at the cursor
var _points := 0                      ## points laid out so far
var _open := false                    ## the cursor stands behind a gap
var _rng := RandomNumberGenerator.new()
var _plan: Array[String] = []
var _recent: Array[String] = []
var _n := Vector3(0, 1, -G).normalized()       ## up, off the slope
var _frame := Basis(Vector3.RIGHT, Vector3(0, 1, -G).normalized(), Vector3(0, G, 1).normalized())


func _ready() -> void:
	_setup(_ramp_mm, _slab(), RAMPS, "res://world/ramp.gdshader")
	_setup(_tube_mm, _arch(), TUBES, "res://world/tube.gdshader")
	_setup(_block_mm, _cube(), BLOCKS, "res://world/block.gdshader")
	_setup(_tower_mm, _cube(), TOWERS, "res://world/tower.gdshader")
	Game.origin_shifted.connect(_on_shift)


func _setup(mm: MultiMesh, mesh: Mesh, n: int, shader: String) -> void:
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	var i := MultiMeshInstance3D.new()
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	i.multimesh = mm
	i.material_override = m
	i.custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(i)


func _cube() -> Mesh:
	var m := BoxMesh.new()
	m.size = Vector3.ONE
	return m


## The top and four sides of a platform. x = -1..1 across, z = 0..1 along, y = 0 top, -1 bottom. UV.x = 1 on the sides, UV2 = their direction.
func _slab() -> Mesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quad := func(p: Array, side: float, way: Vector2) -> void:
		for i: int in [0, 1, 2, 0, 2, 3]:
			s.set_uv(Vector2(side, 0.0))
			s.set_uv2(way)
			s.set_normal(Vector3.UP)
			s.add_vertex(p[i])
	var nx := 16
	var nz := 64
	for j in nz:
		var a := float(j) / nz
		var b := float(j + 1) / nz
		for i in nx:
			var c := float(i) / nx * 2.0 - 1.0
			var d := float(i + 1) / nx * 2.0 - 1.0
			quad.call([Vector3(c, 0, a), Vector3(c, 0, b), Vector3(d, 0, b), Vector3(d, 0, a)], 0.0, Vector2.ZERO)
		for x: float in [-1.0, 1.0]:
			quad.call([Vector3(x, 0, a), Vector3(x, 0, b), Vector3(x, -1, b), Vector3(x, -1, a)], 1.0, Vector2(x, 0))
	for z: float in [0.0, 1.0]:
		for i in nx:
			var c := float(i) / nx * 2.0 - 1.0
			var d := float(i + 1) / nx * 2.0 - 1.0
			quad.call([Vector3(c, 0, z), Vector3(d, 0, z), Vector3(d, -1, z), Vector3(c, -1, z)], 1.0, Vector2(0, 1.0 - 2.0 * z))
	return s.commit()


## The inside of a tunnel. x = 0..1 around the arch, z = 0..1 along.
func _arch() -> Mesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 40
	var nz := 64
	for j in nz:
		for i in nx:
			for q: Vector2 in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]:
				s.set_normal(Vector3.UP)
				s.add_vertex(Vector3((i + q.x) / nx, 0.0, (j + q.y) / nz))
	return s.commit()


# ---------------------------------------------------------------- run

static func speed_at(gain: float) -> float:
	return LAST - (LAST - FIRST) * exp(-gain)


func start(run_seed: int) -> Dictionary:
	_rng.seed = run_seed
	Game.off_x = 0; Game.off_y = 0; Game.off_z = 0
	ramps.clear(); blocks.clear(); ways.clear(); _ends.clear(); _towers.clear(); _near.clear(); _tubes.clear(); _gates.clear(); names.clear()
	for mm: MultiMesh in [_ramp_mm, _tube_mm, _block_mm, _tower_mm]:
		for i in mm.instance_count: mm.set_instance_transform(i, GONE)
	_at = Vector3.ZERO
	_tower_z = 60.0
	piece = 0
	stage = 0
	_gain = 0.0
	_v = FIRST
	_open = false
	_plan.clear()
	_recent.clear()
	inside = false
	landing.ok = false
	# It starts in a tunnel that shoots the ball out, over a first jump.
	var first := _add(_v * 1.7, 6.4, 0.0, {"kind": 3.0})
	first.v0 = 34.0
	first.v1 = _v + BURST
	_roof(first, false)
	_go(first.length)
	_leap(1.15, 0.0)
	var r := _add(_v * 1.0, WIDE)
	_way(_v * 0.6, 0.0, r)
	_go(r.length)
	piece = 1
	_points = 0                       # the start does not count
	safe = first
	while _at.z > -AHEAD: _next()
	_grow_towers()
	return at_start_of(first, 6.0, 0.6)


func at_start_of(r: Ramp, s: float, share: float) -> Dictionary:
	var v := r.v0 * share
	return {"pos": r.point(s, 0.0) + Vector3.UP * BallSim.lift(r.slope(s, 0.0)), "vel": Vector3(0.0, -v * r.g0, -v)}


func update(b: BallSim) -> void:
	var t0 := Time.get_ticks_usec()
	for i in 2:
		if _at.z > b.pos.z - AHEAD: _next()
	_grow_towers()
	var back := maxf(b.pos.z, safe.origin.z) + BEHIND       # a continued run starts on `safe` again, so nothing after it goes away
	while ramps.size() > 1 and ramps[0].origin.z - ramps[0].length > back: _ramp_mm.set_instance_transform(ramps.pop_front().id % RAMPS, GONE)
	while not _tubes.is_empty() and _tubes[0][1].origin.z - _tubes[0][1].length > back: _tube_mm.set_instance_transform(_tubes.pop_front()[0], GONE)
	while not blocks.is_empty() and blocks[0].pos.z > back: _block_mm.set_instance_transform(blocks.pop_front().slot, GONE)
	while not ways.is_empty() and ways[0].z > back: ways.pop_front()
	while not _towers.is_empty() and float(_towers[0][1].z) > back + 90.0: _tower_mm.set_instance_transform(_towers.pop_front()[0], GONE)
	_near.clear()
	for r in ramps:
		if r.origin.z < b.pos.z - NEAR: break
		if r.origin.z - r.length < b.pos.z + NEAR: _near.append(r)
	for k in blocks:
		if (k.swing <= 0.0 and not k.sinks) or k.home.z < b.pos.z - 800.0: continue
		_move(k, b)
	inside = false
	if b.grounded:
		var stand := b.ramp.floor_ramp if b.ramp.floor_ramp != null else b.ramp
		if not stand.trap: safe = stand
		if b.ramp.tube != null:
			inside = true
			inside_x = b.ramp.origin.x
	_look_ahead(b)
	last_us = Time.get_ticks_usec() - t0


## Blocks that slide or sink. One that is down when you are close stays down: it never jumps up in your face.
func _move(k: Block, b: BallSim) -> void:
	if k.swing > 0.0: k.pos.x = k.x_at(Game.time)
	else:
		var want := k.up_at(Game.time)
		var close := (b.pos.z - k.home.z) / maxf(-b.vel.z, 1.0) < 1.05
		if close and want > k.up and k.up < 0.12: want = 0.0 if k.up < 0.02 else maxf(0.0, k.up - 0.004)
		k.up = want
		k.pos = k.home - _n * (1.0 - k.up) * (TALL + 0.4)
	_draw_block(k)


## Parts of the course the ball has left behind since the last call.
func passed(z: float) -> int:
	var n := 0
	while not _ends.is_empty() and z < _ends[0].y:
		_ends.pop_front()
		n += 1
	return n


func ramps_near(_p: Vector3) -> Array[Ramp]:
	return _near


## The block the ball touches, or null. A little smaller than it looks, in the player's favour.
func touched(p: Vector3) -> Block:
	for k in blocks:
		if k.home.z < p.z - 14.0: break
		if k.up < 0.12: continue
		var d := (p - k.pos) * k.frame          # in the block's own directions
		var c := d.clamp(-k.half, k.half)
		if (d - c).length_squared() < 0.8 * 0.8: return k
	return null


## Height of the track at z, to tell a fall from a jump.
func floor_y(z: float) -> float:
	var y := INF
	for r in ramps:
		if r.origin.z < z: return minf(y, r.origin.y)
		y = r.origin.y - r.g0 * clampf(r.origin.z - z, 0.0, r.length)
	return y


## Where the ball will come down: the first platform its flight crosses.
func _look_ahead(b: BallSim) -> void:
	landing.ok = false
	if b.grounded: return
	var f := -b.vel.z
	var first := 4.0
	for r in ramps:
		if r.origin.z < b.pos.z - f * 2.6: break
		var s0 := r.origin.z - b.pos.z
		if s0 > r.length: continue
		var lat0 := b.pos.x - r.middle(s0)
		var c := b.pos.y - (r.origin.y - r.g0 * s0 + r.bank * lat0 + r.top) - BallSim.RADIUS * sqrt(1.0 + r.g0 * r.g0 + r.bank * r.bank)
		var vy := b.vel.y + r.g0 * f - r.bank * b.vel.x     # as seen from the platform
		var root := vy * vy + 2.0 * BallSim.GRAVITY * c
		if root < 0.0: continue
		var t := (vy + sqrt(root)) / BallSim.GRAVITY
		var s := s0 + f * t
		var lat := b.pos.x + b.vel.x * t - r.middle(s)
		if t <= 0.0 or t >= first or s < -0.6 or s > r.length or absf(lat) > r.half_width + BallSim.EDGE or not r.solid(s, lat): continue
		first = t
		landing.ok = true
		landing.ramp = r
		landing.time = t
		landing.pos = r.point(s, lat)
		landing.normal = r.normal(s, lat)


func _on_shift(o: Vector3) -> void:
	_at -= o
	_tower_z -= o.z
	for r in ramps:
		r.origin -= o
		_ramp_mm.set_instance_transform(r.id % RAMPS, _pack(r))
	for t in _tubes: _tube_mm.set_instance_transform(t[0], _pack_tube(t[1]))
	for k in blocks:
		k.pos -= o
		k.home -= o
		_draw_block(k)
	for w in ways:
		w.x -= o.x
		w.over -= o.x
		w.z -= o.z
	for i in _ends.size(): _ends[i].y -= o.z
	for i in _gates.size(): _gates[i] -= Vector2(o.z, o.z)
	for t in _towers:
		t[1] -= o
		_tower_mm.set_instance_transform(t[0], Transform3D(Basis.from_scale(t[2]), t[1]))
	landing.pos -= o


# ---------------------------------------------------------------- pieces of a part

## A platform that starts at the cursor, `dx` metres to the side. `more` sets any other field of the ramp.
func _add(length: float, half: float, dx := 0.0, more := {}) -> Ramp:
	_open = false
	var r := Ramp.new()
	r.id = _ramp_n
	_ramp_n += 1
	r.piece = piece
	r.stage = stage
	r.origin = _at + Vector3(dx, 0, 0)
	r.length = length
	r.half_width = half
	r.g0 = G
	r.v0 = _v
	r.v1 = speed_at(_gain + BUILD * length / _v)
	for key: String in more: r.set(key, more[key])
	if _points == best_piece and r.kind == 0.0: r.kind = 5.0
	ramps.append(r)
	var i := r.id % RAMPS
	_ramp_mm.set_instance_transform(i, _pack(r))
	_ramp_mm.set_instance_custom_data(i, Color(0.0, r.kind, _rng.randf(), 0.0))
	_ramp_mm.set_instance_color(i, Color(r.top, r.win, r.hin, r.rise) if r.top > 0.0 else Color(0, 0, 0, 0))
	return r


## The roof over `under`: two legs rise out of the track, meet over the mouth, and carry on as a second track on top.
func _roof(under: Ramp, red: bool) -> Ramp:
	var r := _add(under.length, WIDE, under.origin.x - _at.x, {"top": 10.6, "win": under.half_width, "hin": 8.8, "rise": _v * 0.62, "red": red, "floor_ramp": under})
	under.tube = r
	var i := _tube_n % TUBES
	_tube_n += 1
	_tubes.append([i, r])
	_tube_mm.set_instance_transform(i, _pack_tube(r))
	return r


## The shader reads the columns as raw numbers, see world/ramp_shape.gdshaderinc.
func _pack(r: Ramp) -> Transform3D:
	return Transform3D(Basis(Vector3(r.bend, r.pipe, r.length), Vector3(r.g0, r.kick, r.half_width), Vector3(r.klen, r.bank, r.ease)), r.origin)


func _pack_tube(r: Ramp) -> Transform3D:
	return Transform3D(Basis(Vector3(r.length, r.half_width, r.g0), Vector3(r.top, r.win, r.hin), Vector3(r.rise, float(r.red), 0.0)), r.origin)


## A red block on r at s metres, from lat0 to lat1. It stands square on the slope.
func _red(r: Ramp, s: float, lat0: float, lat1: float, swing := 0.0, sink := -1.0) -> Block:
	var k := Block.new()
	k.half = Vector3((lat1 - lat0) * 0.5, (TALL + SUNK) * 0.5, 1.6)
	k.frame = _frame
	k.pos = r.point(s, (lat0 + lat1) * 0.5) + _n * (TALL - SUNK) * 0.5
	k.home = k.pos
	if swing > 0.0:
		k.swing = swing
		k.rate = 1.5 + 0.06 * minf(stage, 8)
		k.phase = _rng.randf() * TAU
	elif sink >= 0.0:
		k.sinks = true
		k.rate = 1.7
		k.phase = sink
	_place(k)
	return k


func _place(k: Block) -> void:
	k.slot = _block_n % BLOCKS
	_block_n += 1
	blocks.append(k)
	_draw_block(k)
	_block_mm.set_instance_custom_data(k.slot, Color(k.half.x * 2.0, k.half.y * 2.0, k.half.z * 2.0, float(k.swing > 0.0 or k.sinks)))


func _draw_block(k: Block) -> void:
	_block_mm.set_instance_transform(k.slot, Transform3D(Basis(k.frame.x * k.half.x * 2.0, k.frame.y * k.half.y * 2.0, k.frame.z * k.half.z * 2.0), k.pos))


## Two red towers beside the track, where a new run of obstacles begins.
func _red_towers() -> void:
	for side: float in [-1.0, 1.0]:
		var k := Block.new()
		k.tower = true
		k.half = Vector3(6.0, 170.0, 6.0)
		k.pos = _at + Vector3(side * (WIDE + 20.0), 24.0 - 170.0, -8.0)
		k.home = k.pos
		_place(k)
	_gates.append(Vector2(_at.z + 10.0, _at.z - 26.0))


func _way(s: float, lat: float, r: Ramp, k: Block = null, over := NAN) -> Way:
	var w := Way.new()
	w.z = r.origin.z - s
	w.x = r.middle(s) + lat
	w.over = r.middle(s) + over
	w.block = k
	ways.append(w)
	return w


## Move the cursor along the slope.
func _go(length: float, dx := 0.0) -> void:
	_at += Vector3(dx, -G * length, -length)
	_gain += BUILD * length / _v
	_v = speed_at(_gain)


## A gap. The ball flies `t` seconds and lands well past the next edge.
func _hop(t: float, dx := 0.0) -> void:
	_go(_v * t * 0.6, dx)
	_at.y -= 0.5 * BallSim.GRAVITY * t * t
	_open = true


## A ramp that curls up at its end and throws the ball for `t` seconds.
func _leap(t: float, dx: float, length := 0.0) -> void:
	var u := _v * 0.95
	var g := BallSim.GRAVITY * 0.5
	var kick := (g * t * t - 1.0) / (6.25 * t + 1.0)          # it lands 1 m under the line of the track
	var r := _add(maxf(length, u * 0.95), WIDE, 0.0, {"kick": kick, "klen": _v * 0.32})
	_way(r.length - 1.0, 0.0, r)
	_go(r.length)
	_go(_v * t * 0.66, dx)
	_at.y -= 1.0
	_open = true


func _end() -> void:
	_point(_at.z)
	piece += 1


## Passing z gives a point.
func _point(z: float) -> void:
	_ends.append(Vector2(_points, z))
	_points += 1


## To the side that leads back to the middle, so the track never wanders off.
func _side() -> float:
	return -1.0 if _rng.randf() < 0.5 + clampf((_at.x + Game.off_x) / 60.0, -0.5, 0.5) else 1.0


# ---------------------------------------------------------------- the parts

const EASY: Array[String] = ["blocks", "thin", "tilt", "sides", "steps", "leap", "pipe"]
const MEDIUM: Array[String] = ["five", "redtube", "snake", "fork", "pipe", "leap", "tilt", "redtube"]
const HARD: Array[String] = ["pistons", "movers", "slalom", "zigzag", "five", "redtube", "snake", "pistons"]


func _next() -> void:
	if only != "" and _plan.is_empty(): _plan.assign([only, only, "tunnel"])
	if _plan.is_empty():
		var from := [EASY, EASY, EASY] if stage == 0 else [MEDIUM, EASY, MEDIUM] if stage == 1 else [HARD, MEDIUM, HARD]
		for list: Array in from: _plan.append(_choose(list))
		_plan.append("tunnel")
		_red_towers()
	var part: String = _plan.pop_front()
	names[piece] = part
	call("_part_" + part, _v * maxf(0.72, 1.0 - stage * 0.028))
	if _open:                                     # after a flight there is always ground to land on
		var r := _add(_v * 0.66, WIDE)
		_way(_v * 0.5, 0.0, r)
		_go(r.length)
	elif part not in ["tunnel", "blocks"] and _rng.randf() < 0.6:
		_hop(_rng.randf_range(0.45, 0.62))
	_end()


func _choose(list: Array) -> String:
	var pick: String = list[_rng.randi() % list.size()]
	while pick in _recent: pick = list[_rng.randi() % list.size()]
	_recent.append(pick)
	if _recent.size() > 3: _recent.pop_front()
	return pick


## Small blocks here and there.
func _part_blocks(u: float) -> void:
	var r := _add(u * 2.75, WIDE)
	var last := 0.0
	for i in 3:
		var s := u * (0.85 + 0.75 * i)
		var c := clampf(last + _rng.randf_range(-3.0, 3.0), -6.5, 6.5)        # in the way of the straight line
		_red(r, s, c - 2.4, c + 2.4)
		last = c + (6.0 if c < 0.0 else -6.0)
		_way(s + 3.0, last, r)
		if i < 2: _point(r.origin.z - s - 3.0)
	_go(r.length)


## A gate of two, one in the middle.
func _part_sides(u: float) -> void:
	var r := _add(u * 2.0, WIDE)
	_red(r, u * 0.8, -WIDE, -5.2)
	_red(r, u * 0.8, 5.2, WIDE)
	_way(u * 0.8 + 3.0, 0.0, r)
	_point(r.origin.z - u * 0.8 - 3.0)
	_red(r, u * 1.55, -3.6, 3.6)
	_way(u * 1.55 + 3.0, _side() * 6.8, r)
	_go(r.length)


func _part_five(u: float) -> void:
	var gap := u * 0.8
	var r := _add(u * 0.8 + gap * 3.0 + u * 0.4, WIDE)
	for i in 4:
		var s := u * 0.8 + gap * i
		if i % 2 == 0:
			_red(r, s, -WIDE, -4.6)
			_red(r, s, 4.6, WIDE)
			_way(s + 3.0, 0.0, r)
		else:
			_red(r, s, -3.6, 3.6)
			_way(s + 3.0, _side() * 6.8, r)
		if i < 3: _point(r.origin.z - s - 3.0)
	_go(r.length)


func _part_slalom(u: float) -> void:
	var gap := maxf(u * 0.8, _v * 0.74)
	var n := 3 if stage < 5 else 4
	var r := _add(u * 0.85 + gap * (n - 1) + u * 0.4, WIDE)
	var side := _side()
	for i in n:
		var s := u * 0.85 + gap * i
		_red(r, s, -WIDE if side > 0.0 else -0.8, 0.8 if side > 0.0 else WIDE)
		_way(s + 3.0, side * 5.0, r)
		if i < n - 1: _point(r.origin.z - s - 3.0)
		side = -side
	_go(r.length)


func _part_thin(u: float) -> void:
	var a := _add(u * 0.7, WIDE)
	var dx := _side() * _rng.randf_range(2.0, 6.0)
	_way(a.length - 4.0, dx, a)
	_go(a.length)
	var r := _add(u * 1.9, maxf(2.6, 3.4 - stage * 0.08), dx)
	_way(r.length * 0.5, 0.0, r)
	_way(r.length - 2.0, 0.0, r)
	_go(r.length, dx)


## A narrow track that winds left and right.
func _part_snake(u: float) -> void:
	var a := _add(u * 0.6, WIDE)
	_way(a.length - 2.0, 0.0, a)
	_go(a.length)
	var side := _side()
	for far: float in [7.0, -13.0, 12.0, -6.0]:
		var r := _add(u * (0.7 + absf(far) * 0.05), 4.0, 0.0, {"bend": far * side})
		for i in 4: _way(r.length * (0.25 + 0.25 * i) - 0.5, 0.0, r)
		_go(r.length, far * side)
		if far > -13.0 and far != -6.0: _point(_at.z)


func _part_tilt(u: float) -> void:
	if _open:                                  # two gaps in a row would be one too long
		var a := _add(u * 0.7, WIDE)
		_go(a.length)
	_hop(0.55)
	var side := _side()
	for i in 2 if stage > 0 else 1:
		var r := _add(u * 1.7, WIDE, 0.0, {"bank": side * _rng.randf_range(0.26, 0.36)})
		_way(r.length * 0.5, 0.0, r)
		_way(r.length - 1.0, 0.0, r)
		_go(r.length)
		_hop(0.62)
		side = -side


## Short platforms one after the other, each a little lower.
func _part_steps(_u: float) -> void:
	for i in 4:
		var dx := _side() * _rng.randf_range(1.5, 5.0)
		_hop(0.5, dx)
		var r := _add(_v * 0.62, 6.5)
		_way(_v * 0.24, 0.0, r)
		_way(r.length - 1.0, 0.0, r)
		_go(r.length)
		if i < 3: _point(_at.z)


func _part_leap(u: float) -> void:
	_leap(1.5 if stage < 2 else 1.75, _side() * _rng.randf_range(1.0, 6.0), u)


## Two strips with a hole between them. Later one of them is blocked.
func _part_fork(u: float) -> void:
	var a := _add(u * 0.75, WIDE)
	var side := _side()
	_way(a.length - 3.0, side * 6.7, a)
	_go(a.length)
	var good := _add(u * 1.5, 3.3, side * 6.7)
	var bad := _add(u * 1.5, 3.3, -side * 6.7)
	if stage >= 2:
		bad.trap = true
		_red(bad, u * 0.7, -3.3, 3.3)
	_way(good.length - 1.0, 0.0, good)
	_go(good.length)
	var z := _add(u * 0.55, WIDE)
	_go(z.length)


## Narrow platforms side by side, touching along their edges.
func _part_zigzag(u: float) -> void:
	var a := _add(u * 0.6, WIDE)
	_go(a.length)
	var side := _side()
	var half := 5.0
	var length := u * 1.3
	var both := u * 0.62              # metres where you can cross over
	_way(a.length - 1.0, 0.0, a)
	for i in 4:
		var r := _add(length, half)
		if i < 3:
			_way(length - both, 0.0, r)
			_go(length - both, side * half * 2.0)
			side = -side
		else:
			_way(length - 1.0, 0.0, r)
			_go(length)


## A half pipe. Blocks stand in the bottom, so you ride up its walls.
func _part_pipe(u: float) -> void:
	var r := _add(u * 3.2, WIDE, 0.0, {"pipe": 0.042, "ease": _v * 0.4})
	var side := _side()
	for i in 3:
		var s := u * (0.95 + 0.75 * i)
		if stage == 0 and i == 1: continue
		_red(r, s, -3.4 - side * 0.6, 3.4 - side * 0.6)
		_way(s + 3.0, side * 6.4, r)
		_point(r.origin.z - s - 3.0)
		if _rng.randf() < 0.6: side = -side
	_go(r.length)


## A tunnel with red walls: thread it, or take a leg up and ride over it.
func _part_redtube(u: float) -> void:
	var a := _add(u * 0.75, WIDE)
	_go(a.length)
	var side := _side()
	_way(a.length - 1.0, 0.0, a, null, side * 8.3)
	var r := _add(_v * 0.6 + u * 1.4, 5.0)
	var roof := _roof(r, true)
	_way(_v * 0.64, 0.0, r, null, side * 6.0)
	if stage >= 2:
		var s := _v * 0.6 + u * 0.95
		_red(roof, s, -2.4 + side * 5.5, 2.4 + side * 5.5)
		_way(s + 3.0, 0.0, r, null, -side * 3.0)
	_way(r.length - 1.0, 0.0, r, null, -side * 3.0)
	_go(r.length)
	var z := _add(_v * 1.45, WIDE)
	_go(z.length)


## Three blocks across the whole track that go up and down in turn.
func _part_pistons(u: float) -> void:
	var r := _add(u * (1.6 if stage < 4 else 2.6), WIDE)
	for i in 1 if stage < 4 else 2:
		var s := u * (1.05 + i)
		var phase := _rng.randf() * TAU
		var w := _way(s + 3.0, 0.0, r)
		for j in 3:
			var c := (j - 1) * 6.7
			w.trio.append(_red(r, s, c - 3.2, c + 3.2, 0.0, phase + j * TAU / 3.0))
	_go(r.length)


func _part_movers(u: float) -> void:
	var n := 1 if stage < 3 else 2
	var r := _add(u * (0.55 + 1.05 * n), WIDE)
	for i in n: _way(u * (1.0 + i * 1.05) + 3.0, 0.0, r, _red(r, u * (1.0 + i * 1.05), -3.3, 3.3, 6.4))
	_go(r.length)


## The end of a run: a tunnel with speed arrows that pushes the ball into the next speed, then a jump.
func _part_tunnel(u: float) -> void:
	var a := _add(u * 0.65, WIDE)
	var side := _side()
	_way(a.length - 1.0, 0.0, a, null, side * 8.4)
	_go(a.length)
	stage += 1
	var push := speed_at(_gain + PUSH)
	var r := _add(_v * 1.7, 6.4, 0.0, {"kind": 3.0, "v1": push + BURST})
	_roof(r, false)
	_way(_v * 0.64, 0.0, r, null, side * 5.0)
	_way(r.length - 1.0, 0.0, r, null, 0.0)
	_go(r.length)
	_gain += PUSH
	_v = speed_at(_gain)
	_leap(1.35, 0.0, _v * 1.55)


# ---------------------------------------------------------------- towers

## Dark towers on both sides. Each one has its own square of ground, clear of the track and of every other tower.
func _grow_towers() -> void:
	while _tower_z > _at.z + 220.0:
		var lo := INF
		var hi := -INF
		var y := -INF
		for i in range(ramps.size() - 1, -1, -1):
			var r := ramps[i]
			if r.origin.z < _tower_z - CELL - 6.0: continue
			if r.origin.z - r.length > _tower_z + 6.0: break
			lo = minf(lo, r.origin.x - r.half_width + minf(0.0, r.bend))
			hi = maxf(hi, r.origin.x + r.half_width + maxf(0.0, r.bend))
			y = maxf(y, r.origin.y - r.g0 * clampf(r.origin.z - _tower_z + CELL * 0.5, 0.0, r.length))
		var beside := 0.0                         # the red towers stand here
		while not _gates.is_empty() and _gates[0].y > _tower_z: _gates.pop_front()
		if not _gates.is_empty() and _gates[0].x > _tower_z - CELL: beside = 22.0
		if lo != INF:
			for side: float in [-1.0, 1.0]:
				var x := (hi if side > 0.0 else -lo) + beside + _rng.randf_range(13.0, 26.0)
				for row in 3:
					var w := _rng.randf_range(11.0, 22.0) * (1.0 + row * 0.5)
					var d := _rng.randf_range(13.0, 24.0)
					var up := _rng.randf_range(-75.0, [6.0, 45.0, 95.0][row])
					if _rng.randf() < 0.8: _tower(Vector3(side * (x + w * 0.5), y + up, _tower_z - CELL * 0.5), Vector3(w, 420.0, d))
					x += w + _rng.randf_range(8.0, 26.0)
		_tower_z -= CELL


func _tower(top: Vector3, size: Vector3) -> void:
	var i := _tower_n % TOWERS
	_tower_n += 1
	var at := top - Vector3(0, size.y * 0.5, 0)
	_towers.append([i, at, size])
	_tower_mm.set_instance_transform(i, Transform3D(Basis.from_scale(size), at))
	_tower_mm.set_instance_custom_data(i, Color(size.x, size.y, size.z, _rng.randf()))
