extends Node3D
## Five rivals and the ghost of the best run.
## Each rival aims for a spot some seconds ahead of or behind the player (its lead). The lead drifts with how well the
## player rides, and the rival gets there by real sliding on real ramps and constant-force arcs between them.
const Ghost := preload("res://rivals/ghost.gd")
const NAMES: Array[String] = ["Kira", "Volt", "Nyx", "Juno", "Rook"]
const COLOURS: Array[Color] = [Color("ff4f7b"), Color("ffc53d"), Color("a06bff"), Color("43f59b"), Color("ff7a2f")]
const SPREAD: Array[float] = [0.65, 0.32, 0.0, -0.36, -0.72]   ## seconds between the rivals
const SIDE: Array[float] = [-10.0, 15.0, -22.0, 24.0, 8.0]
const START_LEAD: Array[float] = [1.5, 1.1, 0.75, 0.4, -0.5]
const GRAVITY := 22.0
const TRAIL := 26                 ## pieces of trail per rival
const TRAIL_STEP := 0.045         ## seconds per piece
const LEAD_MAX := 1.8
const LEAD_MIN := -1.9
const APART := 3.6                ## metres between ball centres, never less (they are 2 m wide)
const HYSTERESIS := 5.0           ## metres a pass needs before it counts

class Rival:
	var i := 0
	var lead := 0.0               ## seconds ahead of the player it aims for
	var side := 0.0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var acc := Vector3.ZERO       ## constant during one arc
	var rot := Quaternion.IDENTITY
	var spin := Vector3.ZERO
	var ramp: Ramp = null         ## sliding on this one, null in the air
	var target: Ramp = null       ## where the current arc ends
	var meet: Ramp = null         ## the ramp whose surface it reaches within the next moments of flight
	var above := true             ## it comes from the upper side of that ramp
	var left := 0.0               ## seconds left in the arc
	var tries := 0                ## each new look for a landing searches a different place
	var exit_s := 0.0
	var want_lat := 0.0
	var ahead := false            ## counted as in front of the player
	var pass_wait := 0.0
	var show := 0.0               ## 0..1, grows in after it is placed
	var seg := 0
	var seg_pos := Vector3.ZERO
	var seg_time := 0.0

var place := 6                    ## 1..6, by how far along the way you travel
var list: Array[Dictionary] = []  ## name, colour, gap (metres along the way you travel, + = in front of the player), pos (render space), ahead
var ghost: Node3D
var _r: Array[Rival] = []
var _balls := MultiMesh.new()
var _glow := MultiMesh.new()
var _trail := MultiMesh.new()
var _trail_mat := ShaderMaterial.new()
var _avg := Vector3(0, -20, -40)  ## the player's velocity, averaged over a few seconds
var _pace := 45.0                 ## the player's speed, averaged over longer
var _route: Array[Ramp] = []      ## the last few ramps the player rode or is about to land on
var _pool: Array[Ramp] = []       ## ramps around the player, collected a chunk per frame so no frame pays for a search
var _next_pool: Array[Ramp] = []
var _walk := 0
var _planned := false             ## at most one plan per frame
var _turn := 0                    ## one rival per frame looks where it is flying, at half of the ramps
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	var s := SphereMesh.new()
	s.radial_segments = 32
	s.rings = 16
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var t := PlaneMesh.new()
	t.size = Vector2(2, 1)
	t.center_offset = Vector3(0, 0, 0.5)
	_add(_balls, s, load("res://rivals/rival_ball.gdshader"), NAMES.size())
	_add(_glow, q, load("res://rivals/rival_glow.gdshader"), NAMES.size())
	_trail_mat = _add(_trail, t, load("res://rivals/rival_trail.gdshader"), NAMES.size() * TRAIL)
	for i in NAMES.size():
		var r := Rival.new()
		r.i = i
		_r.append(r)
		_balls.set_instance_color(i, COLOURS[i].srgb_to_linear())
		_glow.set_instance_color(i, COLOURS[i].srgb_to_linear())
		for j in TRAIL: _trail.set_instance_color(i * TRAIL + j, COLOURS[i].srgb_to_linear())
		list.append({"name": NAMES[i], "colour": COLOURS[i], "gap": 0.0, "pos": Vector3.ZERO, "ahead": false})
	ghost = Ghost.new()
	add_child(ghost)
	Game.run_started.connect(_on_run_started)
	Game.origin_shifted.connect(_on_origin_shifted)
	Game.landed.connect(_on_landed)


func _add(mm: MultiMesh, mesh: Mesh, shader: Shader, count: int) -> ShaderMaterial:
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var m := ShaderMaterial.new()
	m.shader = shader
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -9000, Vector3.ONE * 18000)
	add_child(node)
	return m


func _on_run_started() -> void:
	var b: BallSim = Game.ball
	_avg = b.vel
	_pace = maxf(b.vel.length(), 40.0)
	_route.clear()
	for r: Rival in _r:
		r.lead = START_LEAD[r.i]
		r.side = SIDE[r.i]
		_place(r, _anchor(r, 0.0), b.vel)
		r.show = 1.0
		r.ahead = r.lead > 0.0
		r.pass_wait = 2.0


func _place(r: Rival, p: Vector3, v: Vector3) -> void:
	r.pos = p
	r.vel = v
	r.ramp = null
	r.target = null
	r.meet = null
	r.left = 0.0
	r.show = 0.0
	r.seg_pos = p
	r.seg_time = Game.time
	for j in TRAIL: _trail.set_instance_transform(r.i * TRAIL + j, Transform3D(Vector3(-99, -99, 0), Vector3.UP, Vector3.BACK, p))


func _on_origin_shifted(o: Vector3) -> void:
	for r: Rival in _r:
		r.pos -= o
		r.seg_pos -= o
	for k in _trail.instance_count:
		var t := _trail.get_instance_transform(k)
		t.origin -= o
		_trail.set_instance_transform(k, t)


## The race answers to how you ride: a rough landing lets them gain, a silk one pulls you away.
func _on_landed(quality: float, _s: float, _p: Vector3, _n: Vector3, air: float) -> void:
	if air < 0.35: return
	var d := -0.14 if quality > 0.9 else (-0.05 if quality > 0.6 else 0.28)
	for r: Rival in _r: r.lead += d


## Where a rival wants to be in `t` seconds.
func _anchor(r: Rival, t: float) -> Vector3:
	var b: BallSim = Game.ball
	var f := Vector3(-_avg.z, 0.0, _avg.x).normalized()
	return b.pos + (_avg * r.lead).limit_length(130.0) + _avg * t + f * r.side


func tick(dt: float, _real_dt: float) -> void:
	var on: bool = Game.settings.rivals
	if visible != on:
		visible = on
		if on: _on_run_started()
	ghost.tick(dt, on)
	if not on or dt <= 0.0: return
	var b: BallSim = Game.ball
	var sp := b.vel.length()
	_avg += (b.vel - _avg) * (1.0 - exp(-dt / 2.5))
	_pace += (maxf(sp, 25.0) - _pace) * (1.0 - exp(-dt / 12.0))
	_planned = false
	_turn = (_turn + 1) % (_r.size() * 2)
	_look_ahead(_r[_turn >> 1], _turn & 1, maxf(0.12, dt * 13.0))
	_collect(b.pos)
	_remember(b.ramp)
	_remember(Game.world.landing.ramp)
	# Where the pack rides, in seconds ahead of you: in front of a cold ball, behind a hot one. Slowing down lets them by.
	var pack: float = 0.62 - 0.55 * Game.heat + 1.2 * clampf((_pace - sp) / _pace, -0.4, 0.4)
	var now: float = Game.time
	var front := 0
	for r: Rival in _r:
		var goal := clampf(pack + SPREAD[r.i] + 0.22 * sin(now * 0.31 + r.i * 1.9), LEAD_MIN, LEAD_MAX)
		r.lead += (goal - r.lead) * (1.0 - exp(-dt / 3.5))
		_move(r, dt)
		_keep_apart(r, b.pos, dt)
		_draw(r, now, dt)
		_rank(r, b, dt)
		if r.ahead: front += 1
	place = front + 1
	_trail_mat.set_shader_parameter("now", now)


## Look at one chunk of the world per frame.
func _collect(you: Vector3) -> void:
	var chunks: Array = Game.world._list
	if _walk >= chunks.size():
		_walk = 0
		var old := _pool
		_pool = _next_pool
		_next_pool = old
		_next_pool.clear()
		return
	var c: Object = chunks[_walk]
	_walk += 1
	var at := Vector3(c.base.x - Game.off_x, c.base.y - Game.off_y, c.base.z - Game.off_z)
	if not c.aabb.grow(420.0).has_point(you + _avg - at): return
	c.place(at)
	for m: Ramp in c.ramps:
		if m.origin.distance_squared_to(you + _avg) < 480.0 * 480.0: _next_pool.append(m)


func _remember(m: Ramp) -> void:
	if m == null or _route.has(m): return
	_route.append(m)
	if _route.size() > 5: _route.pop_front()


func _rank(r: Rival, b: BallSim, dt: float) -> void:
	var gap := (r.pos - b.pos).dot(_avg.normalized())
	var d := list[r.i]
	d.gap = gap
	d.pos = r.pos
	r.pass_wait -= dt
	if r.pass_wait <= 0.0 and (gap > HYSTERESIS if not r.ahead else gap < -HYSTERESIS):
		r.ahead = not r.ahead
		r.pass_wait = 2.2
		d.ahead = r.ahead
		Game.rival_passed.emit(NAMES[r.i], not r.ahead)
	d.ahead = r.ahead


func _move(r: Rival, dt: float) -> void:
	if r.ramp: _slide(r, dt)
	else: _fly(r, dt)
	r.show = minf(1.0, r.show + dt * 2.5)
	var w := r.spin.length()
	if w > 0.01: r.rot = (Quaternion(r.spin / w, w * dt) * r.rot).normalized()
	if r.pos.distance_squared_to(Game.ball.pos) > 600.0 * 600.0:
		# Lost: it comes back from behind you, where the camera never looks.
		_place(r, Game.ball.pos - _avg.normalized() * 95.0 + Vector3(-_avg.z, 0.0, _avg.x).normalized() * r.side + Vector3.UP * 4.0, _avg)
		r.lead = minf(r.lead, -0.6)
		r.ahead = false
		r.pass_wait = 1.0


## Balls never touch: a sideways nudge that grows as two of them come close.
func _keep_apart(r: Rival, you: Vector3, dt: float) -> void:
	_nudge(r, you, 6.0, dt)
	for o in _r:
		if o != r and r.pos.distance_squared_to(o.pos) < 64.0: _nudge(r, o.pos, APART, dt * 1.6)


func _nudge(r: Rival, from: Vector3, room: float, dt: float) -> void:
	var d := r.pos - from
	var far := d.length()
	if far > room * 2.0: return
	var side := Vector3(-_avg.z, 0.0, _avg.x).normalized()
	var way := 1.0 if d.dot(side) + 0.01 * SIDE[r.i] >= 0.0 else -1.0
	r.pos += side * way * (room * 2.0 - far) / room * 14.0 * dt
	if far < room: r.pos += side * way * (room - far) * (1.0 - exp(-dt * 20.0))


## Which surface will this rival meet in the next `t` seconds of flight?
func _look_ahead(r: Rival, half: int, t: float) -> void:
	if r.ramp: return
	if half == 0: r.meet = null
	elif r.meet: return
	var a := r.pos
	var b := a + r.vel * t + r.acc * (0.5 * t * t)
	if half == 0:
		for m in _route:
			if _meets(r, m, a, b): return
	for j in range(half, _pool.size(), 2):
		var m := _pool[j]
		if m.origin.distance_squared_to(a) < 90000.0 and _meets(r, m, a, b): return


func _meets(r: Rival, m: Ramp, a: Vector3, b: Vector3) -> bool:
	var q := m.to_local(b)
	if not m.inside(q, 2.0): return false
	var h1 := b.y - m.height(q.x, q.y)
	if absf(h1) > 60.0: return false
	var q0 := m.to_local(a)
	var h0 := a.y - m.height(q0.x, q0.y)
	if (h0 >= 0.0 and h1 >= 1.5) or (h0 < 0.0 and h1 <= -2.5): return false
	r.meet = m
	r.above = h0 >= 0.0
	return true


## Ramps are solid for rivals too: from above it lands, from below it stays under.
func _touch(r: Rival) -> bool:
	var m := r.meet
	var q := m.to_local(r.pos)
	if not m.inside(q): return false
	var h := r.pos.y - m.height(q.x, q.y)
	var n := m.normal(q.x, q.y)
	if r.above:
		if h > 1.0 / n.y or h < -3.0 or r.vel.dot(n) > 0.0: return false      # deeper than that it came in past the edge
		r.pos.y += 1.0 / n.y - h
		var speed := r.vel.length()
		r.vel = (r.vel - n * r.vel.dot(n)).normalized() * speed
		r.ramp = m
		r.target = null
		r.meet = null
		r.tries = 0
		r.exit_s = minf(maxf(m.length * _rng.randf_range(0.82, 0.99), q.x + 10.0), m.length)
		r.want_lat = _rng.randf_range(-0.45, 0.45) * m.half_width * (1.0 if m.k > 0.0 else 0.2)
		return true
	if h < -2.0 or h > 2.0: return false
	r.pos.y -= h + 2.0
	r.vel -= n * maxf(r.vel.dot(n), 0.0)
	r.target = null
	r.left = 0.0
	return false


func _fly(r: Rival, dt: float) -> void:
	r.pos += r.vel * dt + r.acc * (0.5 * dt * dt)
	r.vel += r.acc * dt
	r.left -= dt
	if r.meet and _touch(r): return
	if r.left > 0.0: return
	if r.target:
		var q := r.target.to_local(r.pos)
		if r.target.inside(q, 1.0) and absf(r.pos.y - r.target.height(q.x, q.y) - 1.0) < 5.0:
			r.ramp = r.target
			r.target = null
			r.tries = 0
			r.exit_s = r.ramp.length * _rng.randf_range(0.82, 0.99)
			r.want_lat = _rng.randf_range(-0.45, 0.45) * r.ramp.half_width * (1.0 if r.ramp.k > 0.0 else 0.2)
			return
	_plan(r)


func _slide(r: Rival, dt: float) -> void:
	var m := r.ramp
	var q := m.to_local(r.pos)
	var h := m.height(q.x, q.y)
	if q.x > r.exit_s or q.x < -2.0 or absf(q.y) > m.half_width or absf(r.pos.y - h) > 8.0:
		r.vel += m.normal(clampf(q.x, 0.0, m.length), q.y) * _rng.randf_range(2.0, 7.0)
		r.ramp = null
		r.meet = m                 # it may still come down on the last metres
		r.above = true
		_plan(r)
		return
	var n := m.normal(q.x, q.y)
	var speed := r.vel.length()
	var to := _anchor(r, 0.0) - r.pos
	if to.y < -45.0 and absf(r.want_lat) < m.half_width: r.want_lat = (m.half_width + 6.0) * (1.0 if q.y > 0.0 else -1.0)   # left far above: off over the side
	var goal := _avg.length() + clampf(to.dot(_avg.normalized()) / 1.4, -45.0, 60.0)
	speed += clampf((goal - speed) * 1.2, -20.0, 45.0) * dt
	speed = maxf(speed, 24.0)
	var along := m.dir_flat(q.x)
	var right := Vector3(-along.z, 0.0, along.x)
	var want := along + right * clampf((r.want_lat - q.y) * 0.06, -0.5, 0.5)
	want = (want - n * want.dot(n)).normalized()
	var dir := r.vel.normalized()
	dir = (dir + (want - dir) * (1.0 - exp(-dt * 7.0)))
	dir = (dir - n * dir.dot(n)).normalized()
	r.vel = dir * speed
	r.pos += r.vel * dt
	q = m.to_local(r.pos)
	r.pos.y = lerpf(r.pos.y, m.height(q.x, q.y) + 1.0 / n.y, 1.0 - exp(-dt * 60.0))
	r.spin = n.cross(r.vel)


## Choose the next landing. Every arc is a constant force the player could also use: gravity plus some air steering.
func _plan(r: Rival) -> void:
	r.target = null
	r.left = 0.0
	r.acc = Vector3(0.0, -GRAVITY, 0.0)
	if _planned: return
	_planned = true
	var p := r.pos
	var v := r.vel
	var best := 9.0
	var g := GRAVITY * (1.7 if p.y > _anchor(r, 0.0).y + 25.0 else 1.0)   # dive when behind
	r.tries += 1
	var near := p + v * 1.4 + Vector3(0.0, -20.0, 0.0)
	var all := _route.size() + _pool.size()
	var first := _rng.randi() % maxi(all, 1)
	var tested := 0
	for n in all:
		var j := (first + n) % all
		var m: Ramp = _route[j] if j < _route.size() else _pool[j - _route.size()]
		if m.origin.y > p.y + 40.0 or m.origin.distance_squared_to(near) > 230.0 * 230.0: continue
		tested += 1
		if tested > 5: break       # the rest get their turn in the next frames
		for k in 2:
			var s := m.length * (0.05 + 0.34 * (k + _rng.randf()))
			var lat := _rng.randf_range(-0.4, 0.4) * m.half_width * (1.0 if m.k > 0.0 else 0.2)
			var to := m.point(s, lat) + Vector3.UP
			var disc := v.y * v.y - 2.0 * g * (to.y - p.y)
			if disc < 0.0: continue
			var t := (v.y + sqrt(disc)) / g
			if t < 0.35 or t > 4.5: continue
			var a := (to - p - v * t) * (2.0 / (t * t))
			a.y = -g
			var push := Vector2(a.x, a.z).length()
			if push > 36.0: continue
			var v1 := v + a * t
			var dir := v1.normalized()
			var cost := push / 28.0 + (1.0 - dir.dot(m.dir_flat(s))) * 1.3 - dir.dot(m.normal(s, lat))
			var aim := _anchor(r, t)
			cost += minf(aim.distance_to(to) / 60.0, 2.2) + clampf((aim.y - to.y) / 16.0, 0.0, 7.0)
			if cost < best:
				best = cost
				r.target = m
				r.acc = a
				r.left = t
	if r.target: return
	# Nothing good below: steer through the air towards the anchor and look again soon.
	var want := (_anchor(r, 1.6) - p - v * 1.6) * (2.0 / (1.6 * 1.6))
	var flat := Vector2(want.x, want.z).limit_length(26.0 + 0.2 * _avg.length())
	r.acc = Vector3(flat.x, clampf(want.y, -46.0, 34.0 if v.y < _avg.y - 6.0 else -2.0), flat.y)
	r.left = 0.12


func _draw(r: Rival, now: float, dt: float) -> void:
	_balls.set_instance_transform(r.i, Transform3D(Basis(r.rot), r.pos))
	_balls.set_instance_custom_data(r.i, Color(r.show, 0, 0, 0))
	_glow.set_instance_transform(r.i, Transform3D(Basis.IDENTITY, r.pos))
	_glow.set_instance_custom_data(r.i, Color(r.show, 0, 0, 0))
	# Trail: only the newest piece moves. The first column carries (time at the start, time at the end, width).
	var x := Vector3(r.seg_time, now, r.show)
	_trail.set_instance_transform(r.i * TRAIL + r.seg, Transform3D(x, Vector3.UP, r.pos - r.seg_pos, r.seg_pos))
	if now - r.seg_time > TRAIL_STEP:
		r.seg = (r.seg + 1) % TRAIL
		r.seg_pos = r.pos
		r.seg_time = now
