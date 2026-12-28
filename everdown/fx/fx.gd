extends Node3D
## Bursts, streaks and marks. Everything is made in _ready() and animated on the GPU, tick() only sets a few uniforms.

const BURSTS := 8
const RINGS := 10
const SPARKS := 200
const NEAR_DIST := 5.5         ## metres from the ball's skin that count as a near miss


## One pooled spray of sparks.
class Burst:
	var node: MultiMeshInstance3D
	var mat: ShaderMaterial
	var age := 99.0
	var life := 1.0
	var pos := Vector3.ZERO


## One pooled ring, on a ramp or in the air.
class Ring:
	var node: MeshInstance3D
	var mat: ShaderMaterial
	var age := 99.0            ## negative = still waiting to start
	var life := 1.0
	var r0 := 1.0
	var r1 := 10.0
	var width := 0.2
	var gain := 1.0
	var origin := Vector3.ZERO
	var at := Vector2.ZERO
	var drift := Vector2.ZERO  ## metres per second along (s, lat), it runs on with the ball
	var on_ramp := true
	var follow := false        ## air rings that stay with the ball
	var floor_n := Vector3.UP  ## the ramp under the ball, air rings dissolve into it
	var floor_h := -100.0


## The landing marker on one ramp: a wide ring with four marks closes in on a thin still one.
class Mark:
	var aim: Ring
	var target: Ring
	var ramp: Ramp = null
	var at := Vector2.ZERO
	var time := 0.0
	var alpha := 0.0
	var quality := 1.0
	var fresh := true

	func holds(r: Ramp) -> bool:
		return ramp != null and ramp.id == r.id

	func aim_at(r: Ramp) -> void:
		ramp = r
		fresh = true


var _bursts: Array[Burst] = []
var _rings: Array[Ring] = []
var _next_burst := 0
var _next_ring := 0
var _seed := 0.0
var _wind: ShaderMaterial
var _wind_node: MultiMeshInstance3D
var _grind: ShaderMaterial
var _grind_node: MultiMeshInstance3D
var _grind_amt := 0.0
var _dots: ShaderMaterial
var _dots_node: MultiMeshInstance3D
var _dots_amt := 0.0
var _path_first := Vector3.INF ## tells a new prediction from the old one
var _path_age := 0.0
var _marks: Array[Mark] = []   ## two, so one can fade out while the other fades in
var _mark := 0                 ## the one in use
var _mark_lost := 0.0          ## seconds without a landing on its ramp
var _cam_pos := Vector3.ZERO
var _cam_vel := Vector3.ZERO
var _last_dt := 0.0
var _frame := 0
var _warm := 4                 ## frames in which everything is drawn once, so nothing compiles later
# Near misses
var _miss_ramp: Ramp = null
var _miss_dist := 99.0
var _miss_pos := Vector3.ZERO
var _miss_done := {}           ## ramp ids already counted in this flight


func _ready() -> void:
	var quad := QuadMesh.new()
	var streak: Shader = load("res://fx/streak.gdshader")
	var ring: Shader = load("res://fx/ring.gdshader")
	var sparks := _multi(quad, SPARKS)
	for i in BURSTS:
		var b := Burst.new()
		b.mat = _material(streak)
		b.node = _spawn_multi(sparks, b.mat)
		_bursts.append(b)
	_wind = _material(streak)
	_wind.set_shader_parameter(&"mode", 1)
	_wind_node = _spawn_multi(_multi(quad, 620), _wind)
	_grind = _material(streak)
	_grind.set_shader_parameter(&"mode", 2)
	_grind.set_shader_parameter(&"life", 0.34)
	_grind.set_shader_parameter(&"size", 0.03)
	_grind.set_shader_parameter(&"kick", Vector3(9.0, 9.0, 0.3))
	_grind.set_shader_parameter(&"carry", Vector2(0.45, 0.45))
	_grind.set_shader_parameter(&"drag", 2.0)
	_grind.set_shader_parameter(&"gravity", 20.0)
	_grind.set_shader_parameter(&"gain", 1.6)
	_grind.set_shader_parameter(&"alt", 0.12)
	_grind_node = _spawn_multi(_multi(quad, 160), _grind)
	_dots = _material(streak)
	_dots.set_shader_parameter(&"mode", 3)
	_dots_node = _spawn_multi(_multi(quad, 64), _dots)
	var band := PlaneMesh.new()
	band.size = Vector2(1, 2)
	band.subdivide_width = 127
	band.subdivide_depth = 3
	for i in RINGS:
		_rings.append(_make_ring(band, ring))
	for i in 2:
		var m := Mark.new()
		m.aim = _make_ring(band, ring)
		m.target = _make_ring(band, ring)
		for r: Ring in [m.aim, m.target]:
			r.mat.render_priority = 1
			r.mat.set_shader_parameter(&"dark", 1.0)
			r.mat.set_shader_parameter(&"white", 0.6)
		m.aim.mat.set_shader_parameter(&"width", 0.07)
		m.aim.mat.set_shader_parameter(&"thin", 1.25)
		m.target.mat.set_shader_parameter(&"width", 0.045)
		m.target.mat.set_shader_parameter(&"thin", 0.8)
		_marks.append(m)
	Game.landed.connect(_on_landed)
	Game.launched.connect(_on_launched)
	Game.released.connect(_on_released)
	Game.boosted.connect(_on_boosted)
	Game.near_miss.connect(_on_near_miss)
	Game.threaded.connect(_on_threaded)
	Game.smashed.connect(_on_smashed)
	Game.chain_changed.connect(_on_chain)
	Game.origin_shifted.connect(_on_shift)
	Game.run_started.connect(_on_start)


func _make_ring(mesh: Mesh, shader: Shader) -> Ring:
	var r := Ring.new()
	r.mat = _material(shader)
	r.node = MeshInstance3D.new()
	r.node.mesh = mesh
	_add(r.node, r.mat)
	return r


func _multi(mesh: Mesh, n: int) -> MultiMesh:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.mesh = mesh
	m.instance_count = n
	m.custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	for i in n:
		m.set_instance_transform(i, Transform3D.IDENTITY)
	return m


func _material(s: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	return m


func _spawn_multi(m: MultiMesh, mat: ShaderMaterial) -> MultiMeshInstance3D:
	var n := MultiMeshInstance3D.new()
	n.multimesh = m
	_add(n, mat)
	return n


func _add(n: GeometryInstance3D, mat: ShaderMaterial) -> void:
	n.material_override = mat
	n.custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(n)


# ---------------------------------------------------------------- every frame

func tick(dt: float, _real_dt: float) -> void:
	var b: BallSim = Game.ball
	if b == null or Game.cam == null:
		return
	_frame += 1
	_track_camera(dt)
	for u in _bursts:
		if u.age < u.life:
			u.age += dt
			u.mat.set_shader_parameter(&"age", u.age)
			u.mat.set_shader_parameter(&"cam_vel", _cam_vel)
		elif _warm == 0 and u.node.visible:
			u.node.visible = false
	for r in _rings:
		if r.age < r.life:
			_tick_ring(r, dt, b)
		elif _warm == 0 and r.node.visible:
			r.node.visible = false
	_tick_speed(dt, b)
	_tick_marker(dt, b)
	if dt > 0.0 and not b.grounded:
		_watch_near_misses(b)
	if _warm > 0:
		_warm -= 1


func _track_camera(dt: float) -> void:
	var p := Game.cam.global_position
	if _last_dt > 0.0:
		var v := (p - _cam_pos) / _last_dt
		if v.length_squared() < 90000.0: # a cut or a restart is not motion
			_cam_vel = _cam_vel.lerp(v, 1.0 - exp(-_last_dt * 14.0))
	_cam_pos = p
	_last_dt = dt


func _tick_ring(r: Ring, dt: float, b: BallSim) -> void:
	r.age += dt
	var x := clampf(r.age / r.life, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - x, 2.6)
	var fade := (1.0 - x) * (1.0 - x) if r.age >= 0.0 else 0.0
	if r.follow:
		r.origin = b.pos
		r.floor_h = -1.0 if b.grounded else minf(r.floor_h, -1.0) - dt * 40.0 # the ramp drops away after a launch
		if b.grounded: r.floor_n = b.normal
		r.mat.set_shader_parameter(&"ground", Vector4(r.floor_n.x, r.floor_n.y, r.floor_n.z, r.floor_h))
	r.mat.set_shader_parameter(&"origin", r.origin)
	if r.on_ramp:
		r.mat.set_shader_parameter(&"at", r.at + r.drift * (1.0 - exp(-2.2 * maxf(r.age, 0.0))) / 2.2)
	r.mat.set_shader_parameter(&"radius", lerpf(r.r0, r.r1, e))
	r.mat.set_shader_parameter(&"width", r.width * (1.0 - 0.6 * x))
	r.mat.set_shader_parameter(&"alpha", r.gain * fade)


func _tick_speed(dt: float, b: BallSim) -> void:
	var sp := b.vel.length()
	var wind := smoothstep(66.0, 112.0, sp)
	_wind_node.visible = wind > 0.0 or _warm > 0
	if _wind_node.visible:
		_wind.set_shader_parameter(&"amount", wind * 1.33)
		_wind.set_shader_parameter(&"cam_vel", _cam_vel)
		_wind.set_shader_parameter(&"scroll", Vector3(posmod(Game.off_x, 128), posmod(Game.off_y, 128), posmod(Game.off_z, 128)))
	var want := smoothstep(52.0, 105.0, sp) * (0.55 + 0.09 * Game.heat) if b.grounded or b.air_time < 0.04 else 0.0
	_grind_amt = lerpf(_grind_amt, want, 1.0 - exp(-dt * 14.0))
	_grind_node.visible = _grind_amt > 0.01 or _warm > 0
	if _grind_node.visible:
		_grind.set_shader_parameter(&"age", fmod(Game.time, 1000.0))
		_grind.set_shader_parameter(&"amount", _grind_amt)
		_grind.set_shader_parameter(&"pos", b.pos - b.normal * 0.95)
		_grind.set_shader_parameter(&"vel", b.vel)
		_grind.set_shader_parameter(&"up", b.normal)
		_grind.set_shader_parameter(&"cam_vel", _cam_vel)


## The landing marker. When the target ramp changes, the old one fades out while a new one fades in.
func _tick_marker(dt: float, b: BallSim) -> void:
	var l: Dictionary = Game.world.landing
	var ok: bool = l.ok and l.ramp != null and not b.grounded and b.air_time > 0.08
	_mark_lost += dt
	if ok:
		var ramp: Ramp = l.ramp
		if not _marks[_mark].holds(ramp):
			var other := _marks[1 - _mark]
			if _marks[_mark].alpha <= 0.0:
				_marks[_mark].aim_at(ramp)
				_mark_lost = 0.0
			elif _mark_lost > 0.08 and (other.holds(ramp) or other.alpha <= 0.0): # a target seen for one frame changes nothing
				_mark = 1 - _mark
				if not other.holds(ramp): other.aim_at(ramp)
				_mark_lost = 0.0
		var m := _marks[_mark]
		if m.holds(ramp):
			_mark_lost = 0.0
			var at := ramp.to_local(l.pos)
			var q := _landing_quality(l.normal, l.time, b)
			m.at = at if m.fresh else m.at.lerp(at, 1.0 - exp(-dt * 30.0))
			m.time = l.time if m.fresh else lerpf(m.time - dt, l.time, 1.0 - exp(-dt * 20.0))
			m.quality = q if m.fresh else lerpf(m.quality, q, 1.0 - exp(-dt * 8.0))
			m.fresh = false
	var strongest := 0.0
	for i in 2:
		var m := _marks[i]
		var goal := 1.0 if i == _mark and not b.grounded and _mark_lost < 0.12 else 0.0
		m.alpha = move_toward(m.alpha, goal, dt * (8.0 if goal > 0.0 else (13.0 if not b.grounded else 20.0)))
		var on := m.alpha > 0.0 and m.ramp != null
		m.aim.node.visible = on or _warm > 0
		m.target.node.visible = on or _warm > 0
		if on:
			strongest = maxf(strongest, m.alpha)
			_draw_mark(m)
	var path: PackedVector3Array = Game.world.path
	var arc := strongest if path.size() > 3 and not b.grounded else 0.0
	_dots_amt = move_toward(_dots_amt, arc, dt * 10.0)
	_dots_node.visible = _dots_amt > 0.0 or _warm > 0
	if arc > 0.0:
		_path_age += dt
		if path[0] != _path_first:
			_path_first = path[0]
			_path_age = path[0].distance_to(b.pos) / maxf(b.vel.length(), 1.0)
			_dots.set_shader_parameter(&"pts", path)
			_dots.set_shader_parameter(&"pts_n", float(mini(path.size(), 64)))
		_dots.set_shader_parameter(&"pts_from", _path_age * 40.0) # path points are 1/40 s apart
	if _dots_amt > 0.0:
		_dots.set_shader_parameter(&"amount", _dots_amt)


func _draw_mark(m: Mark) -> void:
	var k := clampf(m.time / 1.6, 0.0, 1.0)
	var see := _cam_pos.distance_to(m.ramp.point(m.at.x, m.at.y))
	var small := clampf(see * 0.135, 2.8, m.ramp.half_width * 0.5) # wide enough to show on both sides of the ball
	var e := smoothstep(0.0, 1.0, m.alpha)
	_place(m.aim, m.ramp, m.at)
	_place(m.target, m.ramp, m.at)
	var room := maxf(small, (m.ramp.half_width - absf(m.at.y)) * 0.85) # a ring cut by the edge would look broken
	m.aim.mat.set_shader_parameter(&"radius", minf(small * (1.0 + 1.3 * k), room))
	m.aim.mat.set_shader_parameter(&"ticks", small * 0.3)
	m.aim.mat.set_shader_parameter(&"alpha", e * lerpf(1.25, 0.95, k))
	m.aim.mat.set_shader_parameter(&"alt", 1.0 - m.quality)
	m.target.mat.set_shader_parameter(&"radius", small)
	m.target.mat.set_shader_parameter(&"alpha", e * 0.7)
	m.target.mat.set_shader_parameter(&"alt", 1.0 - m.quality)


## Rough forecast of how smooth the landing will be: 1 = along the ramp, 0 = flat into it.
func _landing_quality(n: Vector3, time: float, b: BallSim) -> float:
	var v := b.vel + Vector3.DOWN * 22.0 * time
	return 1.0 - smoothstep(0.2, 0.62, absf(v.normalized().dot(n)))


func _place(r: Ring, ramp: Ramp, at: Vector2) -> void:
	r.mat.set_shader_parameter(&"ra", Vector4(ramp.heading, ramp.curvature, ramp.length, ramp.half_width))
	r.mat.set_shader_parameter(&"rb", Vector4(ramp.g0, ramp.g1, ramp.k, ramp.bank))
	r.mat.set_shader_parameter(&"origin", ramp.origin)
	r.mat.set_shader_parameter(&"at", at)


## Flying close past a ramp. Counted at the closest point, once per ramp and flight.
func _watch_near_misses(b: BallSim) -> void:
	if _frame % 3 != 0 or b.air_time < 0.25:
		return
	var best := 99.0
	var best_ramp: Ramp = null
	var best_pos := Vector3.ZERO
	for r: Ramp in Game.world.ramps_near(b.pos):
		if r == b.ramp or _miss_done.has(r.id):
			continue
		var q := r.to_local(b.pos)
		if q.x < -7.0 or q.x > r.length + 7.0 or absf(q.y) > r.half_width + 7.0:
			continue
		var p := r.point(clampf(q.x, 0.0, r.length), clampf(q.y, -r.half_width, r.half_width))
		var d := p.distance_to(b.pos) - BallSim.RADIUS
		if d < best:
			best = d
			best_ramp = r
			best_pos = p
	if best_ramp != null and best < NEAR_DIST and best_ramp != _miss_ramp:
		_miss_ramp = best_ramp
		_miss_dist = 99.0
	if _miss_ramp == null:
		return
	if best_ramp == _miss_ramp and best < _miss_dist:
		_miss_dist = best
		_miss_pos = best_pos
	elif best_ramp != _miss_ramp or best > _miss_dist + 1.5:
		var l: Dictionary = Game.world.landing
		var landing_there: bool = l.ok and l.ramp == _miss_ramp and l.time < 0.7
		_miss_done[_miss_ramp.id] = true
		_miss_ramp = null
		if _miss_dist < NEAR_DIST and not landing_there:
			Game.near_miss.emit(clampf(1.0 - _miss_dist / NEAR_DIST, 0.0, 1.0), _miss_pos)


# ---------------------------------------------------------------- events

func _on_landed(quality: float, speed: float, pos: Vector3, normal: Vector3, air: float) -> void:
	_miss_ramp = null
	_miss_done.clear()
	var big := smoothstep(0.1, 0.9, air)
	if big < 0.05:
		return
	var b: BallSim = Game.ball
	var hot := 1.0 + Game.heat * 0.08
	if quality > 0.9:
		_ring_on(b, 0.0, 2.4, 15.0 + speed * 0.06, 0.5, 0.05, 0.85 * hot * big)
		_burst(pos, normal, 100.0 * big, Vector2(0.6, 0.3), Vector3(14, 8, 0.5), 0.6, 0.022, 1.3 * hot, 0.16)
	elif quality > 0.6:
		_ring_on(b, 0.0, 2.2, 9.0, 0.45, 0.055, 0.65 * big)
		_burst(pos, normal, 60.0 * big, Vector2(0.55, 0.35), Vector3(11, 6, 0.4), 0.5, 0.02, 1.1, 0.15)
	else:
		_burst(pos, normal, 46.0 * big, Vector2(0.45, 0.45), Vector3(18, 5, 0.6), 0.36, 0.024, 1.4, 0.75)


func _on_launched(_speed: float, _pos: Vector3) -> void:
	_miss_ramp = null
	_miss_done.clear()


func _on_released(power: float) -> void:
	if power < 0.12:
		return
	var b: BallSim = Game.ball
	_ring_air(b.vel.normalized(), 1.2, 2.0 + 1.6 * power, 0.22 + 0.13 * power, 0.03 + 0.03 * power, 0.5 + 0.6 * power)
	_burst(b.pos - b.normal, b.normal, 20.0 + 100.0 * power, Vector2(0.35, 0.5), Vector3(7.0 + 8.0 * power, 6.0 + 9.0 * power, 0.8), 0.4 + 0.2 * power, 0.024, 1.1 + 0.8 * power, 0.1)


func _on_boosted(amount: float) -> void:
	var b: BallSim = Game.ball
	var a := clampf(amount, 0.0, 1.0) if amount <= 1.0 else clampf(amount / 20.0, 0.3, 1.0)
	var f := b.vel.normalized()
	_ring_air(f, 1.3, 3.8 + 1.2 * a, 0.35, 0.05, 0.7 + 0.4 * a)
	_ring_air(f, 1.3, 2.4 + 0.6 * a, 0.45, 0.035, 0.5 + 0.4 * a, 0.06)
	_burst(b.pos, b.normal, 60.0 + 70.0 * a, Vector2(0.2, 0.6), Vector3(6, 5, 3), 0.45, 0.026, 1.6, 0.3)


## Long thin lines rushing by on the side that was skimmed.
func _on_near_miss(closeness: float, pos: Vector3) -> void:
	var b: BallSim = Game.ball
	var away := (b.pos - pos).normalized()
	var at := b.pos - away * minf(2.2, b.pos.distance_to(pos))
	_burst(at + b.vel * 0.12, away, 24.0 + 60.0 * closeness, Vector2(0.0, 0.3), Vector3(1.5, 2.0, 24.0), 0.45, 0.03, 1.6 + 2.0 * closeness, 0.45, 0.0)


## Through a gap without touching: the wall and its lane light up by themselves, the ball only adds a thin ring and a breath of wind.
func _on_threaded(_pos: Vector3, tightness: float) -> void:
	var b: BallSim = Game.ball
	_ring_air(b.vel.normalized(), 1.25, 2.3 + 0.9 * tightness, 0.32, 0.035, 0.45 + 0.45 * tightness)
	_burst(b.pos + b.vel * 0.05, b.normal, 14.0 + 26.0 * tightness, Vector2(0.1, 0.4), Vector3(4.0, 3.0, 14.0), 0.4, 0.022, 1.3, 0.1, 0.0)


## Through the glass: the shards belong to the wall, here only fine dust is pulled along behind the ball.
func _on_smashed(_pos: Vector3, _speed: float, clean: bool) -> void:
	var b: BallSim = Game.ball
	_burst(b.pos - b.vel.normalized() * 1.3 - b.normal * 0.5, b.normal, 56.0 if clean else 34.0, Vector2(0.62, 0.3), Vector3(5.0, 4.0, 1.0), 0.5, 0.018, 1.2, 0.0, 10.0)


var _tier := 0

func _on_chain(_chain: int, tier: int) -> void:
	var was := _tier
	_tier = tier
	if tier <= was:
		return
	var b: BallSim = Game.ball
	var top := tier >= 5
	var g := 0.7 + tier * 0.16
	if b.grounded: # together with the landing ring: same centre, second colour
		_ring_on(b, 0.06, 2.2, 9.0 + tier + b.vel.length() * 0.04, 0.5, 0.05, g * 0.8, 1.0)
		if top:
			_ring_on(b, 0.14, 2.0, 7.0 + b.vel.length() * 0.03, 0.55, 0.05, g * 0.6, 1.0)
			_burst(b.pos, b.normal, 160.0, Vector2(0.7, 0.35), Vector3(20, 18, 1), 1.0, 0.045, 2.0, 0.35, 6.0)
		return
	var to_cam := (Game.cam.global_position - b.pos).normalized()
	_ring_air(to_cam, 1.4, 22.0 if top else 5.0 + tier * 1.6, 0.7 if top else 0.45, 0.09 if top else 0.045, g * 0.8)
	if top:
		_ring_air(to_cam, 1.4, 13.0, 0.7, 0.06, g * 0.6, 0.1)
		_burst(b.pos, Vector3.UP, 200.0, Vector2(0.8, 0.35), Vector3(24, 22, 1), 1.2, 0.07, 3.0, 0.35, 6.0)


func _on_start() -> void:
	for u in _bursts:
		u.age = 99.0
	for r in _rings:
		r.age = 99.0
		r.mat.set_shader_parameter(&"alpha", 0.0)
	for m in _marks:
		m.alpha = 0.0
		m.ramp = null
		m.aim.node.visible = false
		m.target.node.visible = false
	_dots_amt = 0.0
	_path_first = Vector3.INF
	_grind_amt = 0.0
	_cam_vel = Vector3.ZERO
	_miss_ramp = null
	_miss_done.clear()
	_tier = 0
	_last_dt = 0.0


func _on_shift(o: Vector3) -> void:
	_cam_pos -= o
	_miss_pos -= o
	for u in _bursts:
		u.pos -= o
		u.mat.set_shader_parameter(&"pos", u.pos)
	for r in _rings:
		r.origin -= o


# ---------------------------------------------------------------- pools

func _burst(pos: Vector3, up: Vector3, amount: float, carry: Vector2, kick: Vector3, life: float, size: float, gain: float, alt: float, gravity := 14.0) -> void:
	var u := _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % BURSTS
	_seed = fmod(_seed + 17.0, 60000.0)
	u.age = 0.0
	u.life = life
	u.pos = pos
	u.node.visible = true
	var m := u.mat
	m.set_shader_parameter(&"age", 0.0)
	m.set_shader_parameter(&"seed", _seed)
	m.set_shader_parameter(&"pos", pos)
	m.set_shader_parameter(&"vel", Game.ball.vel)
	m.set_shader_parameter(&"up", up)
	m.set_shader_parameter(&"amount", minf(amount, SPARKS))
	m.set_shader_parameter(&"carry", carry)
	m.set_shader_parameter(&"kick", kick)
	m.set_shader_parameter(&"life", life)
	m.set_shader_parameter(&"size", size)
	m.set_shader_parameter(&"gain", gain)
	m.set_shader_parameter(&"alt", alt)
	m.set_shader_parameter(&"gravity", gravity)
	m.set_shader_parameter(&"cam_vel", _cam_vel)


func _take_ring(delay: float, r0: float, r1: float, life: float, width: float, gain: float) -> Ring:
	var r := _rings[_next_ring]
	_next_ring = (_next_ring + 1) % RINGS
	r.age = -delay
	r.life = life
	r.r0 = r0
	r.r1 = r1
	r.width = width
	r.gain = gain
	r.node.visible = true
	r.mat.set_shader_parameter(&"alpha", 0.0)
	return r


## A ring on the ramp the ball has just touched. It runs on with the ball while it grows.
func _ring_on(b: BallSim, delay: float, r0: float, r1: float, life: float, width: float, gain: float, alt := 0.0) -> void:
	if b.ramp == null:
		return
	var r := _take_ring(delay, r0, r1, life, width, gain)
	var ramp := b.ramp
	r.on_ramp = true
	r.follow = false
	r.origin = ramp.origin
	r.at = ramp.to_local(b.pos - b.normal)
	var f := ramp.dir_flat(r.at.x)
	var v := Vector2(b.vel.x * f.x + b.vel.z * f.z, -b.vel.x * f.z + b.vel.z * f.x)
	r.drift = v * 0.92
	r.at += v * delay
	r.mat.set_shader_parameter(&"on_ramp", true)
	r.mat.set_shader_parameter(&"alt", alt)
	_place(r, ramp, r.at)


## A ring in the air around the ball. `facing` is its axis.
func _ring_air(facing: Vector3, r0: float, r1: float, life: float, width: float, gain: float, delay := 0.0) -> void:
	var r := _take_ring(delay, r0, r1, life, width, gain)
	r.on_ramp = false
	r.follow = true
	r.floor_h = -1.0 if Game.ball.grounded else -100.0
	r.floor_n = Game.ball.normal
	r.mat.set_shader_parameter(&"on_ramp", false)
	r.mat.set_shader_parameter(&"alt", 0.0)
	r.mat.set_shader_parameter(&"facing", facing)
