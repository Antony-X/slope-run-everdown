extends Node3D
## The endless world: streams chunks of ramps, predicts where the ball will land, and grows a catch ramp when nothing is there.
const Gen := preload("res://world/gen.gd")
const Chunk := preload("res://world/chunk.gd")
const VIEW := 2200.0                 ## metres of ramps around the ball
const VIEW_UP := 260.0
const VIEW_DOWN := 1800.0
const POOL := 620
const MAX_TASKS := 4
const NEAR_CELL := 40.0
const HOME := 60                    ## chunks made before the first frame
const EXTRA := 16                    ## most start, catch and Drop ramps at once
const SIM_DT := 1.0 / 40.0
const FALLING := 0.42                ## a catch ramp waits until the ball falls at least this steeply, so it is always met from above
const SIM_TIME := 4.2                ## how far ahead the flight is predicted
const LEAD := 0.9                    ## a catch ramp grows this many seconds ahead
const DROP_LEAD := 2.0               ## the same for the huge trough under a Drop
const BUDGET_US := 70                ## prediction pauses for this frame after this long
const NO_RAMPS: Array[Ramp] = []

var landing := {"ok": false, "pos": Vector3.ZERO, "normal": Vector3.UP, "time": 0.0, "ramp": null}
var path := PackedVector3Array()     ## predicted ball positions, SIM_DT apart
var last_what := []
var last_us := 0                     ## time the last update took, for tests

var _chunks := {}                    ## Vector3i -> Chunk
var _list: Array[Chunk] = []
var _pending: Array[Chunk] = []
var _wanted := {}
var _free: Array[MultiMeshInstance3D] = []
var _root := Node3D.new()            ## at minus the world offset, children sit at whole true metres, so nothing drifts
var _offsets: Array[Vector3i] = []
var _centre := Vector3i(1 << 20, 0, 0)
var _scan := 0
var _started := 0
var _sweep := 0
var _meshes: Array[Mesh] = []
var _mat: ShaderMaterial
var _cache := {}
var _extra: Array[Ramp] = []
var _extra_node: MultiMeshInstance3D
var _extra_id := 1
var _extra_off := Vector3i.ZERO      ## the world offset the extra ramps are placed for

var _sim := BallSim.new()
var _sim_t := -1.0
var _sim_path := PackedVector3Array()
var _steer := 0.0
var _misses := 0
var _job: Job = null
var _gravity := 1.0
var _close := false                  ## the predicted path passes near a ramp, so a little steering would reach it
var _catch_wait := 0.0
var _drop_done := -1
var _start_pos := Vector3.ZERO
var _start_vel := Vector3.ZERO


func _ready() -> void:
	for d in [Vector2i(31, 95), Vector2i(11, 39), Vector2i(3, 11)]:
		var m := PlaneMesh.new()
		m.size = Vector2(2, 1)
		m.center_offset = Vector3(0, 0, 0.5)
		m.subdivide_width = d.x
		m.subdivide_depth = d.y
		_meshes.append(m)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://world/ramp.gdshader")
	add_child(_root)
	for i in POOL:
		var n := _make_node(Gen.MAX)
		_root.add_child(n)
		_free.append(n)
	_extra_node = _make_node(EXTRA)
	_extra_node.multimesh.mesh = _meshes[0]
	_extra_node.custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	add_child(_extra_node)
	var rx := ceili(VIEW / Gen.W) + 1
	for x in range(-rx, rx + 1):
		for z in range(-rx, rx + 1):
			if Vector2(x, z).length() * Gen.W > VIEW: continue
			for y in range(-ceili(VIEW_DOWN / Gen.H), ceili(VIEW_UP / Gen.H) + 1):
				_offsets.append(Vector3i(x, y, z))
	_offsets.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _far(a) < _far(b))
	Game.origin_shifted.connect(_on_shift)
	_lay_road()


func _exit_tree() -> void:
	_drop_job()
	for c in _pending: WorkerThreadPool.wait_for_task_completion(c.task)
	_pending.clear()


func _make_node(n: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = n
	mm.visible_instance_count = 0
	var i := MultiMeshInstance3D.new()
	i.multimesh = mm
	i.material_override = _mat
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	i.visible = false
	return i


func _far(o: Vector3i) -> float:
	return Vector3(o.x * Gen.W, (o.y + 1.0) * Gen.H, o.z * Gen.W).length_squared()


# ---------------------------------------------------------------- start

func start() -> Dictionary:
	Game.off_x = 0; Game.off_y = 0; Game.off_z = 0
	_root.position = Vector3.ZERO
	_extra_off = Vector3i.ZERO
	for c in _list: c.place(Vector3(c.base))
	_extra.clear()
	_cache.clear()
	_drop_done = -1
	_drop_job()
	_sim_t = -1.0
	landing.ok = false
	path = PackedVector3Array()
	var pos := Vector3(0, 0, 0)
	# Fill in everything close by before the first frame, the rest streams in.
	_centre = _chunk_at(pos)
	_scan = 0
	var home: Array[Chunk] = []
	for i in mini(HOME, _offsets.size()):
		var k := _centre + _offsets[i]
		if _request(k, true): home.append(_pending[-1])
	for c in home:
		c.keep = true
		_pending.erase(c)
		_adopt(c)
	for r: Ramp in Gen.road:
		var own := _copy(r)
		own.id = _extra_id
		_extra_id += 1
		_add_extra(own)
	_region()
	return {"pos": _start_pos, "vel": _start_vel}


## The first seconds are laid by hand: a short steep start with a lip, a wide trough exactly under that flight,
## and the entry of the first field ramp exactly under the next one.
func _lay_road() -> void:
	var a := Ramp.new()
	a.length = 125.0
	a.g0 = 0.72
	a.g1 = -0.08
	a.half_width = 28.0
	a.k = 0.011
	a.hue = 0.2
	a.setup()
	var v := (a.dir_flat(8.0) + Vector3.DOWN * a.g0).normalized() * 46.0
	_start_pos = a.point(8.0, 0.0) + a.normal(8.0, 0.0) * (BallSim.RADIUS + 0.01)
	_start_vel = v
	var sim := BallSim.new()
	sim.pos = _start_pos
	sim.vel = v
	var b := Ramp.new()
	b.length = 205.0
	b.half_width = 30.0
	b.k = 0.009
	b.hue = 0.75
	b.curvature = 0.0024
	b.bank = -0.13
	_fly_onto(sim, [a], 1.45, b, 24.0)
	b.g1 = 0.02
	b.setup()
	var c := Ramp.new()
	_fly_onto(sim, [a, b], 1.5, c, 22.0)
	Gen.road = [a, b]
	Gen.road_end = c.origin
	Gen.road_heading = c.heading
	var cy := roundi(c.origin.y / Gen.CY)
	Gen.road_cell = Vector3i(roundi(c.origin.x / Gen.CX - fposmod(cy * 0.7549, 1.0)), cy, roundi(c.origin.z / Gen.CX - fposmod(cy * 0.5698, 1.0)))


## Roll and fly with no steering for `air` seconds of flight, then put the entry of r under the ball.
func _fly_onto(sim: BallSim, ramps: Array, air: float, r: Ramp, entry: float) -> void:
	for i in 4800:
		sim.step(1.0 / 240.0, 0.0, false, 0.0, ramps)
		if not sim.grounded and sim.air_time > air: break
	var flat := Vector2(sim.vel.x, sim.vel.z).length()
	r.heading = Gen.bearing(sim.vel)
	r.g0 = clampf(-sim.vel.y / flat - 0.05, 0.4, 0.75)
	r.origin = sim.pos - Gen.dir(r.heading) * entry
	r.origin.y = sim.pos.y - BallSim.RADIUS * sqrt(1.0 + r.g0 * r.g0) + r.g0 * entry
	r.setup()


func _copy(f: Ramp) -> Ramp:
	var r := Ramp.new()
	r.origin = f.origin
	r.heading = f.heading; r.curvature = f.curvature; r.length = f.length
	r.g0 = f.g0; r.g1 = f.g1; r.half_width = f.half_width; r.k = f.k; r.bank = f.bank
	r.hue = f.hue; r.kind = f.kind
	return r.setup()


# ---------------------------------------------------------------- every frame

func update(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	if _extra_off != Vector3i(Game.off_x, Game.off_y, Game.off_z):   # moved without a shift: those ramps stayed behind
		_drop_job()
		_extra.clear()
		_cache.clear()
		_draw_extras()
	_stream()
	var t1 := Time.get_ticks_usec()
	_steer = lerpf(_steer, Game.steer, 1.0 - exp(-dt * 14.0))
	_predict(dt)
	last_what = [t1 - t0, Time.get_ticks_usec() - t1]
	_drop_old_extras()
	_region()
	last_us = Time.get_ticks_usec() - t0


## Which way the river runs down at p, flat.
func stream_at(p: Vector3) -> Vector3:
	return Gen.dir(Gen.flow(p.x + Game.off_x, p.y + Game.off_y, p.z + Game.off_z))


func _region() -> void:
	var d := maxf(0.0, Game.depth()) / Regions.DEPTH
	var i := floori(d)
	Game.region_blend = smoothstep(0.88, 1.0, d - i)
	if i != Game.region:
		Game.region = i
		Game.region_changed.emit(i, Regions.LIST[i % Regions.LIST.size()].title)


## Ramps the ball could touch around p. Built once per 40 m cell, then a plain lookup.
func ramps_near(p: Vector3) -> Array[Ramp]:
	var k := Vector3i(floori(p.x / NEAR_CELL), floori(p.y / NEAR_CELL), floori(p.z / NEAR_CELL))
	var found: Variant = _cache.get(k)
	if found != null: return found
	if _cache.size() > 200: _cache.clear()
	var out: Array[Ramp] = []
	var m := (Vector3(k) + Vector3.ONE * 0.5) * NEAR_CELL
	var lo := _chunk_at(m - Vector3(370, 30, 370))
	var hi := _chunk_at(m + Vector3(370, 200, 370))
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c: Chunk = _chunks.get(Vector3i(x, y, z))
				if c == null: continue
				c.place(_render(c))
				var q := m - c.at
				if not c.aabb.grow(62.0).has_point(q): continue
				for i in c.ramps.size():
					if c.mids[i].distance_squared_to(q) < 235.0 * 235.0 and _touches(c.ramps[i], m): out.append(c.ramps[i])
	for r in _extra:
		if _touches(r, m): out.append(r)
	_cache[k] = out
	return out


## Every field ramp whose body comes within `radius` of p. Not for every frame.
func field_within(p: Vector3, radius: float) -> Array[Ramp]:
	var out: Array[Ramp] = []
	var lo := _chunk_at(p - Vector3(radius + 290.0, radius + 20.0, radius + 290.0))
	var hi := _chunk_at(p + Vector3(radius + 290.0, radius + 190.0, radius + 290.0))
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c: Chunk = _chunks.get(Vector3i(x, y, z))
				if c == null: continue
				var q := p - _render(c)
				if not c.aabb.grow(radius).has_point(q): continue
				c.place(_render(c))
				for i in c.ramps.size():
					var reach := radius + c.ramps[i].length * 0.5 + 20.0
					if c.mids[i].distance_squared_to(q) < reach * reach: out.append(c.ramps[i])
	return out


## Every ramp around p, start, catch and Drop ramps included. For tests, rivals and gates, not for every frame.
func ramps_within(p: Vector3, radius: float) -> Array[Ramp]:
	var out := field_within(p, radius)
	for r in _extra:
		if r.centre().distance_to(p) < radius + r.length * 0.5: out.append(r)
	return out


func _touches(r: Ramp, m: Vector3) -> bool:
	var q := r.to_local(m)
	if q.x < -36.0 or q.x > r.length + 36.0 or absf(q.y) > r.half_width + 36.0: return false
	return absf(m.y - r.height(clampf(q.x, 0.0, r.length), clampf(q.y, -r.half_width, r.half_width))) < 78.0


# ---------------------------------------------------------------- streaming

func _chunk_at(p: Vector3) -> Vector3i:
	return Vector3i(floori((p.x + Game.off_x) / Gen.W), floori((p.y + Game.off_y) / Gen.H), floori((p.z + Game.off_z) / Gen.W))


func _render(c: Chunk) -> Vector3:
	return Vector3(c.base.x - Game.off_x, c.base.y - Game.off_y, c.base.z - Game.off_z)


func _request(k: Vector3i, fast := false) -> bool:
	if _wanted.has(k): return false
	var c := Chunk.new(k)
	_wanted[k] = true
	_started += 1
	c.task = WorkerThreadPool.add_task(c.generate, fast, "ramps")
	_pending.append(c)
	return true


func _adopt(c: Chunk) -> void:
	WorkerThreadPool.wait_for_task_completion(c.task)
	_chunks[c.key] = c
	_list.append(c)
	if c.ramps.is_empty() or _free.is_empty(): return
	c.node = _free.pop_back()
	c.node.position = Vector3(c.base)
	c.node.custom_aabb = c.aabb
	c.node.multimesh.buffer = c.buffer
	c.node.multimesh.visible_instance_count = c.ramps.size()
	c.node.visible = true
	c.buffer = PackedFloat32Array()
	_set_lod(c)
	if (_render(c) - Game.ball.pos).length_squared() < 1500.0 * 1500.0: _cache.clear()


func _set_lod(c: Chunk) -> void:
	if c.node == null: return
	var box := AABB(c.aabb.position + _render(c), c.aabb.size)
	var p: Vector3 = Game.ball.pos
	var d := p.distance_to(p.clamp(box.position, box.end))
	var l := 0 if d < 160.0 else (1 if d < 850.0 else 2)
	if l != c.lod:
		c.lod = l
		c.node.multimesh.mesh = _meshes[l]


func _stream() -> void:
	var c0 := _chunk_at(Game.ball.pos + Game.ball.vel * 1.0)
	_started = 0
	if c0 != _centre:
		_centre = c0
		_scan = 0
	for i in 30:
		if _started >= 3 or _pending.size() >= MAX_TASKS or _scan >= _offsets.size(): break
		_request(_centre + _offsets[_scan])
		_scan += 1
	var i := 0
	var taken := 0
	while i < _pending.size() and taken < 1:
		if WorkerThreadPool.is_task_completed(_pending[i].task):
			_adopt(_pending[i])
			_pending.remove_at(i)
			taken += 1
		else:
			i += 1
	for n in mini(8, _list.size()):
		_sweep = (_sweep + 1) % _list.size()
		var c := _list[_sweep]
		var o := c.key - _centre
		if Vector2(o.x, o.z).length() * Gen.W > VIEW + Gen.W * 1.2 or o.y * Gen.H > VIEW_UP + Gen.H * 1.5 or o.y * Gen.H < -VIEW_DOWN - Gen.H * 2.0:
			if c.keep:
				if c.node: c.node.visible = false
				continue
			_drop_chunk(_sweep)
			if _list.is_empty(): break
		else:
			if c.node and not c.node.visible: c.node.visible = true
			_set_lod(c)


func _drop_chunk(i: int) -> void:
	var c := _list[i]
	_chunks.erase(c.key)
	_wanted.erase(c.key)
	_list[i] = _list[-1]
	_list.pop_back()
	if c.node:
		c.node.visible = false
		_free.append(c.node)
		c.node = null


func _on_shift(o: Vector3) -> void:
	_drop_job()
	_extra_off = Vector3i(Game.off_x, Game.off_y, Game.off_z)
	_root.position = Vector3(-Game.off_x, -Game.off_y, -Game.off_z)
	_cache.clear()
	for r in _extra: r.origin -= o
	_extra_node.position -= o
	for c in _list:
		if absf(_render(c).y) < 700.0: c.place(_render(c))
	_sim.pos -= o
	landing.pos -= o
	for i in path.size(): path[i] -= o
	for i in _sim_path.size(): _sim_path[i] -= o


# ---------------------------------------------------------------- prediction

func _predict(dt: float) -> void:
	var b: BallSim = Game.ball
	_catch_wait -= dt
	_take_grown()
	if b.grounded:
		_sim_t = -1.0
		_misses = 0
		landing.ok = false
		if not path.is_empty(): path = PackedVector3Array()
		return
	landing.time -= dt
	_gravity = float(Game.pal().gravity)
	var t0 := Time.get_ticks_usec()
	for i in clampi(int(dt * 6500.0), 10, 45):
		if Time.get_ticks_usec() - t0 > BUDGET_US: return
		if _sim_t < 0.0:
			_sim.pos = b.pos
			_sim.vel = b.vel
			_sim.normal = b.normal
			_sim.stream = b.stream
			_sim.ramp = null
			_sim.grounded = false
			_sim.air_time = b.air_time
			_sim._push = b._push
			_sim._push_rate = b._push_rate
			_sim._told = true
			_sim_t = 0.0
			_sim_path.clear()
			_sim_path.append(b.pos)
			_close = false
		var steer := _steer * clampf(1.7 - _sim_t, 0.0, 1.0)
		_sim.step(SIM_DT, steer, Game.heavy, Game.heat, NO_RAMPS, _gravity, bool(Game.settings.assist))
		_sim_t += SIM_DT
		_sim_path.append(_sim.pos)
		if _hit_test(b): return
		if _sim_t >= SIM_TIME:
			_misses += 1
			if _misses > 1: landing.ok = false
			_finish(b, INF, 0.0)
			return


func _hit_test(b: BallSim) -> bool:
	var p := _sim.pos
	var v := _sim.vel
	for r in ramps_near(p):
		var q := r.to_local(p)
		if not r.inside(q):
			if not _close and r.inside(q, 26.0) and absf(p.y - r.height(q.x, q.y)) < 12.0: _close = true
			continue
		var n := r.normal(q.x, q.y)
		var d := (p.y - r.height(q.x, q.y)) * n.y - BallSim.RADIUS
		var vn := v.dot(n)
		if d >= 0.0 or d < -3.0 - v.length() * SIM_DT * 1.2 or vn >= 0.0: continue
		var back := clampf(d / vn, 0.0, SIM_DT)
		var at := p - v * back - n * BallSim.RADIUS
		landing.ok = true
		landing.pos = at
		landing.normal = n
		landing.time = _sim_t - back
		landing.ramp = r
		_misses = 0
		_finish(b, landing.time, -vn / maxf(1.0, v.length()))
		return true
	return false


## A prediction pass is complete: publish it and decide whether the ball needs a catch ramp.
func _finish(b: BallSim, hit_in: float, impact: float) -> void:
	path = _sim_path.duplicate()
	_sim_t = -1.0
	if _catch_wait > (0.8 if hit_in == INF else 0.0): return      # a catch the player steered away from is replaced quickly
	var deep := Game.depth() + b.pos.y - path[-1].y
	var border := Gen.drop_border(deep)
	if border != INF and hit_in == INF and _drop_done != roundi((deep + border) / Regions.DEPTH):
		if b.air_time > 1.5 and _grow(b, clampf(3.6 - b.air_time, LEAD, DROP_LEAD), true): _job.border = roundi((deep + border) / Regions.DEPTH)
		if _job != null or b.air_time < 2.3: return       # no room for the trough: an ordinary catch ramp instead
	var wait := 0.95 if Game.heavy or _close else 0.7      # short hops: this is a game about riding, not falling
	var longest := 2.3
	var rough := impact > 0.8 and hit_in > LEAD + 0.25
	if b.air_time < wait or (b.air_time + hit_in < longest and not rough): return
	var lead := LEAD if b.air_time < 1.6 else 0.6      # a long fall is caught sooner, before steering can change it much
	if hit_in < lead + 0.1: return
	_grow(b, lead, false)


## Order a catch ramp for the place the ball reaches in `lead` seconds. A worker finds the shape, _take_grown() stands it up.
func _grow(b: BallSim, lead: float, huge: bool) -> bool:
	var i := roundi(lead / SIM_DT)
	if _job != null or path.size() <= i + 1: return false
	var fall := path[i + 1] - path[i - 1]
	if -fall.y < FALLING * Vector2(fall.x, fall.z).length(): return false      # still rising or flat: a ramp here would be hit from below
	var j := Job.new()
	for later: int in [0, 5, 10, 16]:       # when nothing fits at the first place, the next ones are tried in the same go
		var n := i + later
		if path.size() <= n + 1: break
		j.moments.append([path[n], (path[n + 1] - path[n - 1]) / (2.0 * SIM_DT), later * SIM_DT])
	j.p = path[i]
	j.v = j.moments[0][1]
	j.steer = _steer
	j.huge = huge
	j.entry = 45.0 if huge else clampf(0.005 * (j.v.x * j.v.x + j.v.z * j.v.z), 5.0, 20.0)   # a slow ball falls in a tight curve
	j.way = path.slice(maxi(0, i - 24), i + 17)
	j.due = Game.time + lead
	j.id = _extra_id
	_extra_id += 1
	j.extras = _extra.duplicate()
	var m := j.p + Gen.dir(Gen.bearing(j.v)) * 200.0
	var box := AABB(m - Vector3(480, 480, 480), Vector3(960, 760, 960))
	var lo := _chunk_at(box.position - Vector3(290, 20, 290))      # ramps reach this far out of their own block
	var hi := _chunk_at(box.end + Vector3(290, 190, 290))
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				var c: Chunk = _chunks.get(Vector3i(x, y, z))
				if c == null or c.ramps.is_empty(): continue
				c.place(_render(c))
				if box.intersects(AABB(c.aabb.position + c.at, c.aabb.size)): j.chunks.append(c)
	_job = j
	j.task = WorkerThreadPool.add_task(j.run, true, "catch ramp")
	return true


func _take_grown() -> void:
	if _job == null or not WorkerThreadPool.is_task_completed(_job.task): return
	WorkerThreadPool.wait_for_task_completion(_job.task)
	var j := _job
	_job = null
	var r := j.ramp
	if r == null or Game.ball.grounded: return    # nothing fits here: the next pass looks a little further on
	if j.huge: _drop_done = j.border
	r.born = Game.time
	_add_extra(r)
	_catch_wait = j.due - Game.time + 0.35
	landing.ok = true
	landing.normal = r.normal(j.entry, 0.0)
	landing.pos = j.p - landing.normal * BallSim.RADIUS
	landing.time = j.due - Game.time
	landing.ramp = r
	Game.catch_ramp.emit(r)


func _drop_job() -> void:
	if _job: WorkerThreadPool.wait_for_task_completion(_job.task)
	_job = null


# ---------------------------------------------------------------- start, catch and Drop ramps

func _add_extra(r: Ramp) -> void:
	if _extra.size() >= EXTRA: _extra.remove_at(0)
	_extra.append(r)
	_cache.clear()
	_draw_extras()


func _draw_extras() -> void:
	var buf := PackedFloat32Array()
	_extra_node.position = Game.ball.pos.round() if Game.ball else Vector3.ZERO
	for r in _extra: buf.append_array(r.pack(_extra_node.position))
	buf.resize(EXTRA * 20)
	_extra_node.multimesh.buffer = buf
	_extra_node.multimesh.visible_instance_count = _extra.size()
	_extra_node.visible = true


func _drop_old_extras() -> void:
	if _extra.is_empty(): return
	var r := _extra[0]
	if r != Game.ball.ramp and r.origin.distance_squared_to(Game.ball.pos) > 900.0 * 900.0:
		_extra.remove_at(0)
		_cache.clear()
		_draw_extras()


## Finds the shape of one catch ramp on a worker thread. Its entry matches the fall at p, its lip throws the ball at a real ramp,
## and it never runs through, or close under or over, a ramp that already stands.
class Job:
	extends RefCounted
	## Shapes a catch ramp may take, tried in order: length factor, extra bend (radians, 0 = aim at the next ramp), width factor.
	const SHAPES: Array[Vector3] = [
		Vector3(1.0, 0.0, 1.0), Vector3(0.75, 0.0, 1.0), Vector3(0.55, 0.0, 0.9),
		Vector3(0.85, 0.25, 0.95), Vector3(0.85, -0.25, 0.95),
		Vector3(0.8, 0.5, 0.9), Vector3(0.8, -0.5, 0.9), Vector3(0.45, 0.0, 0.8),
		Vector3(0.6, 0.9, 0.8), Vector3(0.6, -0.9, 0.8), Vector3(0.4, 0.0, 0.7),
		Vector3(0.4, 1.3, 0.65), Vector3(0.4, -1.3, 0.65), Vector3(0.3, 0.0, 0.6)]

	var way := PackedVector3Array()    ## the fall around p, to check that it meets the ramp from above
	var moments := []                  ## [place, velocity, seconds after the first] of the fall, tried in order
	var p := Vector3.ZERO
	var v := Vector3.ZERO
	var steer := 0.0
	var entry := 20.0
	var huge := false
	var border := -1
	var due := 0.0
	var id := 0
	var chunks: Array[Chunk] = []
	var extras: Array[Ramp] = []
	var task := -1
	var ramp: Ramp = null              ## the result, null when no shape fits


	func run() -> void:
		for m: Array in moments:
			p = m[0]
			v = m[1]
			if _fit():
				due += float(m[2])
				return


	func _fit() -> bool:
		var r := Ramp.new()
		var flat := maxf(8.0, Vector2(v.x, v.z).length())
		r.id = id
		r.kind = 2.0
		r.g0 = clampf(tan(atan(-v.y / flat) - 0.07), 0.3, 2.6)
		r.length = clampf(190.0 + 80.0 * r.g0 + v.length() * 1.3, 280.0, 460.0)
		r.half_width = 23.0
		r.k = 0.015
		if huge:
			r.kind = 4.0
			r.length = 430.0
			r.half_width = 48.0
			r.k = 0.007
		r.hue = 0.5
		var h := Gen.bearing(v)
		var from := p - Gen.dir(h) * entry
		from.y = p.y - BallSim.RADIUS * sqrt(1.0 + r.g0 * r.g0) + r.g0 * entry - 0.5 * (r.g0 - 0.2) * entry * entry / r.length
		var steep := r.g0
		var full := r.length
		var wide := r.half_width
		var exit_y := from.y - 0.5 * (r.g0 + 0.2) * full
		var want := h + steer * 0.6
		var mid := from + Gen.dir(h) * full * 0.5
		# The real ramp that a flight from the lip reaches best, and everything the new ramp must stay clear of.
		var target := from + Gen.dir(want) * (full + Gen.FLIGHT)
		var target_y := 0.0
		var best := 1.1
		var others: Array[Ramp] = []
		for e in extras:
			if e.centre().distance_to(mid) < (full + e.length) * 0.5 + 90.0: others.append(e)
		for c in chunks:
			for i in c.ramps.size():
				var f := c.ramps[i]
				if (c.at + c.mids[i]).distance_to(mid) < (full + f.length) * 0.5 + 90.0: others.append(f)
				var o := c.at + c.local[i]
				var fall := exit_y - o.y
				if fall < 10.0 or fall > 130.0: continue
				var d := o + Gen.dir(f.heading) * Gen.INTO - from
				var far := Vector2(d.x, d.z).length() - full
				if far < 95.0 or far > 270.0: continue
				var turn := Gen.bearing(d)
				var s := absf(angle_difference(want, turn)) + 0.35 * absf(angle_difference(turn, f.heading)) + absf(far - 185.0) * 0.003 + (0.25 if f.kind == 1.0 else 0.0) + absf(fall - Gen.FALL) * 0.006
				if s < best:
					best = s
					target = o + Gen.dir(f.heading) * Gen.INTO
					target_y = o.y
		var turn_to := clampf(angle_difference(h, Gen.bearing(target - from)), -0.6, 0.6)
		for shape in SHAPES:
			r.length = full * shape.x
			r.half_width = wide * shape.z
			r.g0 = steep
			r.g1 = 0.2
			if shape.y == 0.0:
				Gen.aim(r, from, h, target, 0.6)
				if best < 1.1: Gen.fit_lip(r, Vector3(target.x, target_y, target.z))
			else:
				r.origin = from
				r.heading = h
				r.curvature = (turn_to + shape.y) / full
			r.origin.y = p.y - BallSim.RADIUS * sqrt(1.0 + steep * steep) + r.drop(entry)
			r.bank = clampf(-r.curvature * 55.0, -0.2, 0.2)
			r.setup()
			if _from_above(r) and _clears(r, others):
				ramp = r
				return true
		return false


	func _from_above(r: Ramp) -> bool:
		for q in way:
			var at := r.to_local(q)
			if at.x > entry: return true
			if r.inside(at, 2.0) and q.y < r.height(at.x, at.y) + BallSim.RADIUS * 0.6: return false
		return true


	func _clears(r: Ramp, others: Array[Ramp]) -> bool:
		for o in others:
			if Gen.near(r, o) and Gen.conflict(r, o): return false
		return true
