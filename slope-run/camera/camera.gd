extends Node3D
## Looks straight down the track, always the same way, so left is always left. It follows the ball sideways and up and down
## through stiff springs without overshoot, and moves back and widens with speed.
const PITCH := -0.785 - 0.15          ## rad. The track goes down at 0.785, so you look a little onto it
const BACK := Vector3(0.0, 0.707, 0.707) * 8.0 + Vector3(0.0, 0.707, -0.707) * 4.0     ## behind the ball along the slope, and over it
var cam := Camera3D.new()
var _x := Vector2.ZERO              ## springs: value, speed of the value
var _y := Vector2.ZERO
var _fov := Vector2(68.0, 0.0)
var _roll := Vector2.ZERO
var _slow := Vector2.ZERO
var _far := Vector2.ZERO
var _shake := 0.0
var _low := Vector2.ZERO            ## 1 in a tunnel: the camera comes down under its roof


func _ready() -> void:
	cam.near = 0.1
	cam.far = 6000.0
	add_child(cam)
	cam.current = true
	Game.cam = cam
	Game.run_started.connect(_snap)
	Game.revived.connect(_snap)
	Game.origin_shifted.connect(func(o: Vector3) -> void:
		_x.x -= o.x
		cam.position -= o)
	Game.landed.connect(func(_q: float, _s: float, _p: Vector3, _n: Vector3, air: float) -> void: _y.y -= 5.0 * clampf(air, 0.0, 1.2))
	Game.smashed.connect(func(_p: Vector3, _s: float, _c: bool) -> void: _shake = 1.0)
	Game.boosted.connect(func(_a: float) -> void: _fov.y += 130.0)


func _snap() -> void:
	var b: BallSim = Game.ball
	_x = Vector2(b.pos.x, 0.0)
	_y = Vector2.ZERO
	_roll = Vector2.ZERO
	_shake = 0.0
	_fov = Vector2(68.0, 0.0)
	_far = Vector2(0.0, 0.0)
	tick(0.0, 0.0)


## Exact critically damped spring. w = stiffness in 1/s, about 90 % there after 4 / w seconds.
static func _spring(s: Vector2, goal: float, w: float, dt: float) -> Vector2:
	var x := s.x - goal
	var c := s.y + w * x
	var e := exp(-w * dt)
	return Vector2(goal + (x + c * dt) * e, (s.y - w * c * dt) * e)


func tick(dt: float, real_dt: float) -> void:
	var b: BallSim = Game.ball
	if Game.dead and not get_parent().parts.shards.broken:
		# The ball falls away and the camera stays with the track, looking after it.
		var to := b.pos - cam.position
		var look := Basis.looking_at(to.normalized(), Vector3.UP)
		cam.basis = cam.basis.slerp(look, 1.0 - exp(-real_dt * 5.0))
		cam.position += Vector3(0.0, -8.0, -16.0) * dt * exp(-real_dt)
		return
	var sp := b.vel.length()
	var fast := smoothstep(50.0, 185.0, sp)
	_slow = _spring(_slow, smoothstep(0.0, 0.6, 1.0 - Game.time_scale), 6.0, real_dt)
	_fov = _spring(_fov, lerpf(68.0, 98.0, fast), 3.0, dt)
	cam.fov = clampf((_fov.x - 9.0 * _slow.x) * Game.settings.fov, 50.0, 120.0)
	var x := b.pos.x + b.vel.x * 0.05
	if Game.world.inside: x = clampf(b.pos.x, Game.world.inside_x - 3.0, Game.world.inside_x + 3.0)        # never through a wall
	_x = _spring(_x, x, 15.0, dt)
	_y = _spring(_y, clampf((-b.vel.y + b.vel.z) * 0.05, -0.8, 1.4) if not b.grounded else 0.0, 9.0, dt)
	_far = _spring(_far, fast * 1.6, 3.0, dt)
	_roll = _spring(_roll, clampf(-b.vel.x * 0.0022, -0.07, 0.07) + (b.ramp.bank * 0.35 if b.grounded else 0.0), 7.0, dt)
	_shake *= exp(-real_dt * 9.0)
	var s := _shake * 0.05 * float(Game.settings.shake)
	var t := Time.get_ticks_msec() * 0.001
	_low = _spring(_low, 1.0 if Game.world.inside else 0.0, 11.0, dt)
	var off := BACK * (1.0 + _far.x * 0.12) - Vector3(0.0, 0.707, -0.707) * 1.3 * _low.x
	cam.transform = Transform3D(Basis(Vector3.FORWARD, _roll.x + s * sin(t * 71.0)) * Basis(Vector3.RIGHT, PITCH + s * sin(t * 93.0 + 1.0)),
		Vector3(_x.x, b.pos.y + off.y + _y.x, b.pos.z + off.z))
