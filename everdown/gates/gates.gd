extends Node3D
## Glass across some ramps. Burst through it (a little speed lost) or slip through the gap (a push).
## Where the glass stands depends only on the ramp's id. The ball's path is tested against flat gate planes, so speed never matters.
const PANES := 1024                  ## most panes standing at once
const LANES := 160                   ## most arrow strips at once
const BURSTS := 14                   ## most panes breaking at once
const SHARDS := 150
const FAR := 600.0                   ## metres, glass is fully faded out here
const SHARE := 31                    ## percent of the plain ramps that carry glass, about one in four of all
const ENTRY := 62.0                  ## metres of every ramp kept free of glass, a normal flight comes down at 55
const LIP := 42.0                    ## metres before the lip kept free, that is where you load a launch
const BETWEEN := 60.0                ## metres between two walls on one ramp
const START_CLEAR := 380.0           ## metres around the start of a run without glass
const SCAN_US := 14                  ## main thread time per frame spent looking for new ramps
const R := BallSim.RADIUS

## One gate: a vertical plane across a ramp with some panes in it.
class Gate:
	var c := Vector3.ZERO            ## middle of the ramp under the gate, render space
	var f := Vector3.FORWARD         ## flat direction of the ramp
	var rt := Vector3.RIGHT
	var n := Vector3.UP              ## surface normal in the middle
	var k := 0.0
	var bank := 0.0
	var hw := 14.0
	var tall := 6.0
	var thick := 0.3
	var kind := 0                    ## 0 one gap, 1 pillars, 2 full pane
	var lo := PackedFloat32Array()   ## pane edges in lat
	var hi := PackedFloat32Array()
	var slot := PackedInt32Array()   ## -1 = broken
	var lane := -1                   ## arrows on the floor that lead into the gap
	var used := false                ## already threaded or smashed on this visit

	func floor_y(lat: float) -> float:
		return c.y + (k * lat * lat if k >= 0.0 else k * (sqrt(lat * lat + Ramp.ROUND * Ramp.ROUND) - Ramp.ROUND)) + bank * lat

class Group:
	var gates: Array[Gate] = []
	var at := Vector3.ZERO
	var seen := 0

var _root := Node3D.new()            ## moves against the origin shifts, so the panes need no update
var _panes := MultiMesh.new()
var _bursts := MultiMesh.new()
var _lanes := MultiMesh.new()
var _pane_mat := ShaderMaterial.new()
var _burst_mat := ShaderMaterial.new()
var _lane_mat := ShaderMaterial.new()
var _burst_node := MultiMeshInstance3D.new()
var _burst_at := 0
var _burst_until := -1.0
var _free := PackedInt32Array()
var _free_lanes := PackedInt32Array()
var _active := {}                    ## ramp id -> Group
var _items: Array = []
var _gone: Array[Group] = []          ## out of reach, taken down two per frame
var _cursor := 0
var _pass := 1
var _fill := true
var _prev := Vector3.ZERO
var _start := Vector3.ZERO           ## true position of the start of the run
var _made := 0
var _rest := 0                       ## no looking for new ramps until this time, usec


func _ready() -> void:
	add_child(_root)
	_pane_mat.shader = load("res://gates/pane.gdshader")
	_pane_mat.set_shader_parameter("far", FAR)
	_burst_mat.shader = load("res://gates/shatter.gdshader")
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.subdivide_width = 11
	_setup(_panes, box, PANES)
	_setup(_bursts, _shard_mesh(), BURSTS)
	_lane_mat.shader = load("res://gates/lane.gdshader")
	var strip := PlaneMesh.new()
	strip.size = Vector2(2, 1)
	strip.center_offset = Vector3(0, 0, 0.5)
	strip.subdivide_width = 3
	strip.subdivide_depth = 23
	_setup(_lanes, strip, LANES)
	_place(MultiMeshInstance3D.new(), _lanes, _lane_mat)
	var a := MultiMeshInstance3D.new()
	_place(a, _panes, _pane_mat)
	_place(_burst_node, _bursts, _burst_mat)
	_pane_mat.render_priority = 1
	_burst_mat.render_priority = 2
	_clear()
	Game.origin_shifted.connect(_on_shift)
	Game.run_started.connect(_on_run)


func _setup(mm: MultiMesh, mesh: Mesh, n: int) -> void:
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	mm.custom_aabb = AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	for i in n:                      # touch every instance now, so the first change in play costs nothing
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))
		mm.set_instance_color(i, Color(-100, -100, 0, 0))
		mm.set_instance_custom_data(i, Color(0, 0, 0, 0))


func _place(i: MultiMeshInstance3D, mm: MultiMesh, mat: ShaderMaterial) -> void:
	i.multimesh = mm
	i.material_override = mat
	i.custom_aabb = AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_root.add_child(i)


## All shards of one pane plus its flash. UV = home in the pane, UV2 = (random, 0 centre .. 1 rim, -1 = flash).
func _shard_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for i in SHARDS:
		var home := Vector2((float(i % 15) + rng.randf()) / 15.0, (float(i / 15) + rng.randf()) / 10.0)
		var n := rng.randi_range(3, 5)
		var id := (i + 0.5) / SHARDS
		var pts: Array[Vector3] = []
		var turn := rng.randf() * TAU
		for j in n:
			var an := turn + (j + rng.randf_range(-0.28, 0.28)) * TAU / n
			pts.append(Vector3(cos(an), sin(an), 0.0) * rng.randf_range(0.5, 1.0))
		for j in n:
			for p: Vector3 in [Vector3.ZERO, pts[j], pts[(j + 1) % n]]:
				v.append(p)
				uv.append(home)
				uv2.append(Vector2(id, 0.0 if p == Vector3.ZERO else 1.0))
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		v.append(Vector3(q.x, q.y, 0.0))
		uv.append(q * 0.5 + Vector2(0.5, 0.5))
		uv2.append(Vector2(0.0, -1.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _clear() -> void:
	for id in _active: _release(_active[id])
	for g in _gone: _release(g)
	_active.clear()
	_gone.clear()
	_free.resize(PANES)
	for i in PANES: _free[i] = PANES - 1 - i
	_free_lanes.resize(LANES)
	for i in LANES: _free_lanes[i] = LANES - 1 - i
	_root.position = Vector3.ZERO
	_items = []
	_cursor = 0
	_fill = true


func _on_run() -> void:
	_clear()
	for i in BURSTS: _bursts.set_instance_transform(i, Transform3D(Basis(Vector3(0, 0, -100), Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))
	_prev = Game.ball.pos
	_start = _prev + Vector3(Game.off_x, Game.off_y, Game.off_z)


func _on_shift(o: Vector3) -> void:
	_prev -= o
	_root.position -= o
	for id in _active:
		var g: Group = _active[id]
		g.at -= o
		for x in g.gates: x.c -= o
	if _root.position.length() > 16000.0:   # keep the numbers small on very long runs
		var move := _root.position
		_root.position = Vector3.ZERO
		for grp: Group in _active.values() + _gone:
			for x: Gate in grp.gates:
				if x.lane >= 0:
					var l := _lanes.get_instance_transform(x.lane)
					l.origin += move
					_lanes.set_instance_transform(x.lane, l)
				for s in x.slot:
					if s < 0: continue
					var t := _panes.get_instance_transform(s)
					t.origin += move
					_panes.set_instance_transform(s, t)


func tick(dt: float, _real_dt: float) -> void:
	if Game.ball == null or Game.world == null: return
	_scan()
	_pane_mat.set_shader_parameter("now", Game.time)
	_lane_mat.set_shader_parameter("now", Game.time)
	var b: BallSim = Game.ball
	if dt > 0.0: _collide(b)
	_prev = b.pos
	var busy := Game.time < _burst_until
	if busy: _burst_mat.set_shader_parameter("now", Game.time)
	if _burst_node.visible != busy: _burst_node.visible = busy


# ---------------------------------------------------------------- touching

func _collide(b: BallSim) -> void:
	if _active.is_empty(): return
	var a := _prev
	var move := b.pos - a
	if move.length_squared() > 60.0 * 60.0: return
	for r: Ramp in Game.world.ramps_near(b.pos):
		var grp: Group = _active.get(r.id)
		if grp == null: continue
		for g in grp.gates:
			if g.used: continue
			var d0 := (a - g.c).dot(g.f)
			var d1 := (b.pos - g.c).dot(g.f)
			if d0 == d1: continue
			var side := -R if d1 > d0 else R          # the front of the ball touches first
			if (d0 - side) * (d1 - side) > 0.0 or d0 == side: continue
			var p := a + move * clampf((side - d0) / (d1 - d0), 0.0, 1.0)
			var lat := (p - g.c).dot(g.rt)
			if absf(lat) > g.hw + 1.5: continue
			var h := p.y - g.floor_y(lat)
			if h < -2.0 or h > g.tall + 0.4: continue
			_cross(b, g, p, lat, h)


func _cross(b: BallSim, g: Gate, p: Vector3, lat: float, h: float) -> void:
	var clear := 99.0
	var sides := 0
	for i in g.lo.size():
		if g.slot[i] < 0: continue
		var d := maxf(g.lo[i] - lat, lat - g.hi[i])     # metres from the ball's middle to the pane
		if d < R * 0.75:
			_smash(b, g, i, p, lat, h)
			return
		clear = minf(clear, d)
		sides |= 1 if g.lo[i] > lat else 2
	g.used = true
	if sides != 3: return
	var tight := clampf(1.0 - (clear - R * 0.75) / 3.2, 0.0, 1.0)
	b.vel += b.vel.normalized() * lerpf(3.0, 5.0, tight)
	for i in g.slot.size():
		if g.slot[i] >= 0:
			var col := _panes.get_instance_color(g.slot[i])
			col.r = Game.time
			_panes.set_instance_color(g.slot[i], col)
	if g.lane >= 0:
		var c := _lanes.get_instance_custom_data(g.lane)
		c.g = Game.time
		_lanes.set_instance_custom_data(g.lane, c)
	Game.threaded.emit(p, tight)


func _smash(b: BallSim, g: Gate, i: int, p: Vector3, lat: float, h: float) -> void:
	g.used = true
	var speed := b.vel.length()
	_hide(_panes, g.slot[i])
	_free.append(g.slot[i])
	g.slot[i] = -1
	_burst_at = (_burst_at + 1) % BURSTS
	var width := g.hi[i] - g.lo[i]
	_bursts.set_instance_transform(_burst_at, Transform3D(
		Basis(Vector3(g.rt.x, g.rt.z, Game.time), Vector3(g.lo[i], g.hi[i], g.tall), Vector3(g.k, g.bank, randf() * 50.0)), g.c - _root.position))
	var v := b.vel - g.n * minf(b.vel.dot(g.n), 0.0)      # shards fly along the ramp, never into it
	_bursts.set_instance_color(_burst_at, Color(v.x, v.y, v.z, lat))
	_bursts.set_instance_custom_data(_burst_at, Color(clampf(h, 0.5, g.tall), clampf(0.42 + width * 0.05, 0.45, 1.0), 0, 0))
	_burst_until = Game.time + 2.0
	var clean := Game.tier >= 5
	if not clean: b.vel *= 0.94
	Game.smashed.emit(p, speed, clean)


# ---------------------------------------------------------------- which ramps are around

## Looks through the ramps of the world a few at a time.
func _scan() -> void:
	for i in mini(2, _gone.size()): _release(_gone.pop_back())
	var t0 := Time.get_ticks_usec()
	if t0 < _rest and not _fill: return
	_made = 0
	if _cursor >= _items.size():
		if not _items.is_empty() and not _fill:
			_drop_unseen()
			_rest = t0 + 250000
		_pass += 1
		_cursor = 0
		_items = _all_ramps()
	var at: Vector3 = Game.ball.pos
	while _cursor < _items.size():
		var it: Variant = _items[_cursor]
		_items[_cursor] = null           # never keep a chunk alive that the world has let go of, freeing many at once would hitch
		_cursor += 1
		if it is Ramp: _consider(it, Vector3.ZERO, at)
		else: _chunk(it, at)
		if not _fill and (_made > 0 or Time.get_ticks_usec() - t0 > SCAN_US): return
	if _fill and not _items.is_empty(): _fill = false


## The world keeps chunks {ramps, local, base}. Older or simpler worlds: a dictionary of ramps, or only the near ones.
func _all_ramps() -> Array:
	var w: Node = Game.world
	if w.has_method("ramps_within"): return w.ramps_within(Game.ball.pos, FAR)
	var l: Variant = w.get("_list")
	if l is Array and not l.is_empty() and not (l[0] is Ramp) and l[0].get("local") != null: return l.duplicate()
	var d: Variant = w.get("_ramps")
	if d is Dictionary: return d.values()
	return w.ramps_near(Game.ball.pos).duplicate()


func _chunk(c: Object, at: Vector3) -> void:
	var base: Vector3i = c.base
	var o := Vector3(base.x - Game.off_x, base.y - Game.off_y, base.z - Game.off_z)
	var box: AABB = c.aabb
	var q := at - o
	if q.distance_squared_to(q.clamp(box.position, box.end)) > FAR * FAR: return
	var ramps: Array = c.ramps
	var local: PackedVector3Array = c.local
	for i in ramps.size():
		var r: Ramp = ramps[i]
		_consider(r, o + local[i] - r.origin, at)


func _consider(r: Ramp, shift: Vector3, at: Vector3) -> void:
	if r.kind > 1.5 or posmod(hash(r.id * 7 + 3), 100) >= SHARE or r.length < ENTRY + LIP + 8.0: return
	var g: Group = _active.get(r.id)
	if g:
		g.seen = _pass
		return
	var mid := r.centre() + shift
	if mid.distance_squared_to(at) > FAR * FAR: return
	if (mid + Vector3(Game.off_x, Game.off_y, Game.off_z)).distance_squared_to(_start) < START_CLEAR * START_CLEAR: return
	_active[r.id] = _build(r, shift, mid)
	_made += 1


func _drop_unseen() -> void:
	var at: Vector3 = Game.ball.pos
	for id in _active.keys():
		var g: Group = _active[id]
		if g.seen != _pass or g.at.distance_squared_to(at) > (FAR + 80.0) * (FAR + 80.0):
			_gone.append(g)
			_active.erase(id)


func _release(g: Group) -> void:
	for x in g.gates:
		if x.lane >= 0:
			_hide(_lanes, x.lane)
			_free_lanes.append(x.lane)
			x.lane = -1
		for i in x.slot.size():
			if x.slot[i] < 0: continue
			_hide(_panes, x.slot[i])
			_free.append(x.slot[i])
			x.slot[i] = -1


func _hide(mm: MultiMesh, s: int) -> void:
	mm.set_instance_transform(s, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))


# ---------------------------------------------------------------- building

func _build(r: Ramp, shift: Vector3, mid: Vector3) -> Group:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([r.id, 4242])
	var grp := Group.new()
	grp.at = mid
	grp.seen = _pass
	var from := ENTRY
	var to := r.length - LIP
	var two := to - from > BETWEEN / 0.62 and rng.randf() < 0.5
	var s := rng.randf_range(from, lerpf(from, to, 0.35)) if two else rng.randf_range(from, to)
	var turn := 1.0 if rng.randf() < 0.5 else -1.0
	for n in (2 if two else 1):
		var g := Gate.new()
		g.c = r.point(s, 0.0) + shift
		g.f = r.dir_flat(s)
		g.n = r.normal(s, 0.0)
		g.rt = Vector3(-g.f.z, 0.0, g.f.x)
		g.k = r.k
		g.bank = r.bank
		g.hw = r.half_width
		var luck := rng.randf()
		g.kind = 0 if luck < 0.5 else (1 if luck < 0.8 else 2)
		_panels(g, rng, turn)
		turn = -turn
		for i in g.lo.size(): _stand(g, i)
		if g.kind == 0: _arrows(r, shift, g, s)
		grp.gates.append(g)
		s = rng.randf_range(maxf(s + BETWEEN, lerpf(from, to, 0.65)), to)
	return grp


func _panels(g: Gate, rng: RandomNumberGenerator, turn: float) -> void:
	var w := g.hw - 0.3
	if g.kind == 0:
		g.tall = 6.5
		var gap := rng.randf_range(6.0, 8.5)
		var m := turn * rng.randf_range(0.05, 0.5) * (w - gap * 0.5)
		g.lo = PackedFloat32Array([-w, m + gap * 0.5])
		g.hi = PackedFloat32Array([m - gap * 0.5, w])
	elif g.kind == 1:
		g.tall = 9.0
		g.thick = 1.3
		var n := maxi(3, roundi(2.0 * w / 7.5))
		var step := (2.0 * w - 1.5) / (n - 1)
		for i in n:
			var m := -w + 0.75 + step * i
			g.lo.append(m - 0.75)
			g.hi.append(m + 0.75)
	else:
		g.tall = 6.0
		g.lo = PackedFloat32Array([-w])
		g.hi = PackedFloat32Array([w])


func _stand(g: Gate, i: int) -> void:
	if _free.is_empty():
		g.slot.append(-1)
		return
	var s := _free[-1]
	_free.resize(_free.size() - 1)
	g.slot.append(s)
	_panes.set_instance_transform(s, Transform3D(
		Basis(Vector3(g.rt.x, g.rt.z, g.thick), Vector3(g.lo[i], g.hi[i], g.tall), Vector3(g.k, g.bank, 0.0)), g.c - _root.position))
	_panes.set_instance_color(s, Color(-100.0, -100.0 if _fill else Game.time, 0, 0))
	# Which edges look onto a gap: they shine brighter, like door posts.
	_panes.set_instance_custom_data(s, Color(1.0 if g.kind < 2 and g.lo[i] > -g.hw + 0.5 else 0.0, 1.0 if g.kind < 2 and g.hi[i] < g.hw - 0.5 else 0.0,
		1.0 if g.kind == 1 else 0.0, 0))


func _arrows(r: Ramp, shift: Vector3, g: Gate, s: float) -> void:
	if _free_lanes.is_empty(): return
	g.lane = _free_lanes[-1]
	_free_lanes.resize(_free_lanes.size() - 1)
	_lanes.set_instance_transform(g.lane, Transform3D(Basis(Vector3(r.heading, r.curvature, r.length), Vector3(r.g0, r.g1, r.half_width),
		Vector3(r.k, r.bank, 0.0)), r.origin + shift - _root.position))
	_lanes.set_instance_color(g.lane, Color(s, (g.hi[0] + g.lo[1]) * 0.5, (g.lo[1] - g.hi[0]) * 0.32, 0.0))
	_lanes.set_instance_custom_data(g.lane, Color(-100.0 if _fill else Game.time, -100.0, 0, 0))
