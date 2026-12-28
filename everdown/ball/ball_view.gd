extends Node3D
## Draws the ball, its contact with the ramp and its trail. Reads Game.ball, changes nothing.
const TrailScript := preload("res://ball/trail.gd")
const TAU_12 := TAU / 6.0        ## seams repeat about this often around the ball

var _ball := MeshInstance3D.new()
var _mat := ShaderMaterial.new()
var _contact := MeshInstance3D.new()
var _cmat := ShaderMaterial.new()
var _trail := TrailScript.new()
var _squash := 0.0               ## + flattens toward the ramp, a spring
var _squash_v := 0.0
var _load := 0.0
var _flash := 0.0
var _n := Vector3.UP             ## smoothed surface up
var _dir := Vector3.FORWARD
var _gap := 1000.0               ## metres of air under the ball
var _under := Vector3.UP         ## normal of the ramp there
var _frame := 1.0 / 240.0        ## smoothed real frame time, for the blur


func _ready() -> void:
	var m := SphereMesh.new()
	m.radius = 1.0; m.height = 2.0; m.radial_segments = 128; m.rings = 64
	_mat.shader = preload("res://ball/ball.gdshader")
	_ball.mesh = m
	_ball.material_override = _mat
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ball)
	var p := PlaneMesh.new()
	p.size = Vector2(8, 8); p.subdivide_width = 24; p.subdivide_depth = 24
	_cmat.shader = preload("res://ball/contact.gdshader")
	_contact.mesh = p
	_contact.material_override = _cmat
	_contact.extra_cull_margin = 4.0
	add_child(_contact)
	add_child(_trail)
	Game.landed.connect(_on_landed)
	Game.released.connect(_on_released)
	Game.run_started.connect(_reset)
	Game.origin_shifted.connect(_trail.shift)


func _reset() -> void:
	_squash = 0.0; _squash_v = 0.0; _load = 0.0; _flash = 0.0
	_trail.clear()


func _on_landed(quality: float, _speed: float, _pos: Vector3, _normal: Vector3, _air: float) -> void:
	var hit: float = Game.ball.ev_impact
	_squash_v += clampf(hit * 0.075, 0.4, 4.4)
	if quality > 0.9: _flash = maxf(_flash, 0.35)


func _on_released(power: float) -> void:
	_squash_v -= 1.5 + power * 3.5
	_flash = maxf(_flash, 0.35 + power * 0.65)


func tick(dt: float, real_dt: float) -> void:
	var b: BallSim = Game.ball
	if b == null: return
	var speed := b.vel.length()
	if speed > 0.5: _dir = b.vel / speed
	_n = _n.lerp(b.normal, 1.0 - exp(-dt * (40.0 if b.grounded else 5.0))).normalized()
	_load = lerpf(_load, b.load, 1.0 - exp(-dt * 30.0))
	_flash *= exp(-dt * 9.0)
	_step_spring(dt)

	# Shape: flat along the surface normal, a little long along the flight, same volume.
	var sn := clampf(1.0 - _squash - _load * 0.13, 0.72, 1.22)
	var sv := 1.0 + clampf((speed - 40.0) / 100.0, 0.0, 1.0) * 0.045
	var c := pow(sn * sv, -0.3)
	var flat := _dir - _n * _dir.dot(_n)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else _n.cross(Vector3.RIGHT).normalized()
	var side := flat.cross(_n)
	var frame := Basis(side, _n, -flat)
	var shape := frame * Basis.from_scale(Vector3(c, c * sn, c * sv)) * frame.transposed()
	# Its lowest point stays where the round ball's would be. Also in the air, so nothing jumps at a launch.
	var at := b.pos - _n * (1.0 - c * sn)
	_ball.transform = Transform3D(shape, at)

	# Blur of the seams: a half open shutter, much wider once they would start to strobe.
	if real_dt > 0.0: _frame = lerpf(_frame, clampf(real_dt, 1.0 / 400.0, 1.0 / 30.0), 0.05)
	var w := b.spin.length()
	var step := w * _frame * Game.time_scale
	var arc := step * (0.60 + 2.9 * smoothstep(0.26, 0.6, step / TAU_12))
	_mat.set_shader_parameter(&"inv_rot", Basis(b.rot).transposed())
	_mat.set_shader_parameter(&"spin_axis", b.spin / w if w > 0.01 else Vector3.RIGHT)
	_mat.set_shader_parameter(&"arc", minf(arc, TAU_12 * 1.45))
	_mat.set_shader_parameter(&"load", _load)
	_mat.set_shader_parameter(&"heat", Game.heat)
	_mat.set_shader_parameter(&"flash", _flash)
	_mat.set_shader_parameter(&"gtime", fmod(Game.time, 1000.0))
	_mat.set_shader_parameter(&"travel", flat)
	_ground(b, at)
	_trail.tick(dt, b, _gap, _under, speed, _flash)


func _step_spring(dt: float) -> void:
	var left := dt
	while left > 0.0:
		var h := minf(left, 1.0 / 240.0)
		_squash_v += (-900.0 * _squash - 26.0 * _squash_v) * h
		_squash += _squash_v * h
		left -= h


## Finds the ramp under the ball and lays the contact shadow on it.
func _ground(b: BallSim, at: Vector3) -> void:
	var r: Ramp = b.ramp
	if not b.grounded and Game.world and Game.world.landing.ok and Game.world.landing.ramp: r = Game.world.landing.ramp
	var on := false
	if r:
		var q := r.to_local(b.pos)
		if r.inside(q):
			var n := r.normal(q.x, q.y)
			var gap := (b.pos.y - r.height(q.x, q.y)) * n.y - BallSim.RADIUS
			if gap > -1.0 and gap < 40.0:
				on = true
				gap = maxf(gap, 0.0)
				_gap = gap; _under = n
				var f := r.dir_flat(q.x)
				f = (f - n * f.dot(n)).normalized()
				_contact.transform = Transform3D(Basis(f.cross(n), n, -f), b.pos - n * (gap + BallSim.RADIUS))
				var kk := 2.0 * r.k if r.k >= 0.0 else r.k * 9.0 / pow(q.y * q.y + 9.0, 1.5)
				_cmat.set_shader_parameter(&"bend", Vector2(kk, -(r.g1 - r.g0) / r.length))
				_cmat.set_shader_parameter(&"height", gap)
				_cmat.set_shader_parameter(&"heat", Game.heat)
				_cmat.set_shader_parameter(&"load", _load)
				_cmat.set_shader_parameter(&"flash", _flash)
				_mat.set_shader_parameter(&"ground_n", n)
				_mat.set_shader_parameter(&"ground_h", (at - _contact.position).dot(n))
				_mat.set_shader_parameter(&"ground_on", 1.0 - smoothstep(4.0, 40.0, gap))
	if not on:
		_gap = 1000.0
		_under = Game.world.landing.normal if Game.world and Game.world.landing.ok and Game.world.landing.time < 0.6 else _n
		# stays in the scene but invisible, so its pipeline is ready at the first landing
		_contact.position = b.pos
		_cmat.set_shader_parameter(&"height", 1000.0)
		_mat.set_shader_parameter(&"ground_on", 0.0)
