extends Node3D
## Third person camera. The angles are smoothed first, then the camera is placed so that the ball sits at a chosen
## spot of the screen. So the ball can never jitter or lag, whatever the springs, the ramps or the rumble do.
## Every spring is an exact critically damped step: no overshoot, same path at 60 and 360 frames a second.

const BALL_Y := -0.40            ## where the ball sits: 0 = middle of the screen, -1 = bottom edge
const FOV_SLOW := 78.0
const FOV_FAST := 108.0
const DIST_SLOW := 7.6
const DIST_FAST := 8.8
const LOOK_DOWN := 0.10          ## rad, added below the direction of travel
const FUTURE: Array[float] = [0.0, 0.15, 0.34]   ## seconds ahead, where ramps are checked
const ALONG: Array[float] = [0.35, 0.7, 1.0]     ## places on the line from the ball to the camera

var cam := Camera3D.new()
# Springs: x = value, y = speed of the value.
var _yaw := Vector2.ZERO
var _pitch := Vector2(-0.3, 0.0)
var _roll := Vector2.ZERO
var _fov := Vector2(FOV_SLOW, 0.0)
var _dist := Vector2(DIST_SLOW, 0.0)
var _air := Vector2.ZERO         ## 0 on a ramp, 1 when looking at the landing point
var _lift := Vector2.ZERO        ## rad, orbit up (+) or down (-) to keep ramps out of the way
var _tight := Vector2.ZERO       ## 0..1, move in when there is no free angle
var _slow := Vector2.ZERO        ## 0..1, slow motion look
var _rumble := Vector2.ZERO
var _hold := Vector2.ZERO        ## m, how much the camera is lifted off the surface under it
var _lag := Vector3.ZERO         ## the camera body has a little weight: it floats up at launch, dips at landing
var _lag_v := Vector3.ZERO
var _last_vel := Vector3.ZERO
var _yaw_goal := 0.0
var _air_pitch := -0.4


func _ready() -> void:
	cam.near = 0.1
	cam.far = 6000.0
	cam.fov = FOV_SLOW
	add_child(cam)
	cam.current = true
	Game.cam = cam
	Game.run_started.connect(_snap)
	Game.origin_shifted.connect(func(o: Vector3) -> void: cam.position -= o)
	Game.released.connect(func(p: float) -> void:
		_dist.y += 9.0 * p
		_fov.y += 45.0 * p)
	Game.boosted.connect(func(a: float) -> void:
		_dist.y += 6.0 * clampf(a, 0.0, 1.0)
		_fov.y += 40.0 * clampf(a, 0.0, 1.0))


func _snap() -> void:
	var v: Vector3 = Game.ball.vel
	_yaw_goal = atan2(-v.x, -v.z)
	_yaw = Vector2(_yaw_goal, 0.0)
	_pitch = Vector2(-LOOK_DOWN + _soft_pitch(v), 0.0)
	_dist = Vector2(DIST_SLOW + 5.0, 0.0)      # starts wide and glides in
	_fov = Vector2(FOV_SLOW, 0.0)
	_roll = Vector2.ZERO
	_air = Vector2.ZERO
	_lift = Vector2.ZERO
	_tight = Vector2.ZERO
	_rumble = Vector2.ZERO
	_hold = Vector2.ZERO
	_lag = Vector3.ZERO
	_lag_v = Vector3.ZERO
	_last_vel = v
	tick(0.0, 0.0)


## Exact critically damped spring. w = stiffness in 1/s, about 90 % there after 4 / w seconds.
static func _spring(s: Vector2, goal: float, w: float, dt: float) -> Vector2:
	var x := s.x - goal
	var c := s.y + w * x
	var e := exp(-w * dt)
	return Vector2(goal + (x + c * dt) * e, (s.y - w * c * dt) * e)


## Slope of a direction in radians, squeezed so that a vertical fall still shows the horizon side of the world.
static func _soft_pitch(v: Vector3) -> float:
	return 0.95 * tanh(atan2(v.y, maxf(Vector2(v.x, v.z).length(), 0.01)) / 0.95)


func tick(dt: float, real_dt: float) -> void:
	var b: BallSim = Game.ball
	var v := b.vel
	var sp := v.length()
	var fast := smoothstep(30.0, 130.0, sp)

	_aim(b, v, sp, dt)

	# Slow motion runs on wall time, so it glides in even though the game crawls.
	_slow = _spring(_slow, smoothstep(0.0, 0.6, 1.0 - Game.time_scale), 6.0, real_dt)
	var fov_goal := lerpf(FOV_SLOW, FOV_FAST, fast) - 4.0 * b.load
	_fov = _spring(_fov, fov_goal, 3.5, dt)
	_dist = _spring(_dist, lerpf(DIST_SLOW, DIST_FAST, fast) * (1.0 - 0.12 * b.load), 4.5, dt)
	cam.fov = clampf((_fov.x - 12.0 * _slow.x) * Game.settings.fov, 50.0, 125.0)
	var dist := _dist.x * (1.0 - 0.12 * _slow.x) * (1.0 - 0.4 * _tight.x)

	# Weight of the camera: every change of the ball's velocity pushes it the other way, softly.
	var dv := (v - _last_vel).limit_length(28.0)
	_last_vel = v
	_lag_v -= Vector3(dv.x * 0.22, dv.y * 0.6, dv.z * 0.22)
	const W := 6.5
	var c := (_lag_v + _lag * W) * dt
	var e := exp(-W * dt)
	_lag_v = (_lag_v - c * W) * e
	_lag = (_lag + c) * e

	# Rumble turns the view around the ball, so the world shivers and the ball stays put.
	_rumble = _spring(_rumble, smoothstep(110.0, 140.0, sp), 6.0, dt)
	var rum: float = _rumble.x * 0.0016 * Game.settings.shake
	var t := Game.time * TAU
	var rum_a := rum * (sin(t * 17.0) + 0.6 * sin(t * 27.3 + 1.0))
	var rum_b := rum * (sin(t * 19.7 + 2.0) + 0.6 * sin(t * 31.1))

	var pitch := _pitch.x - _lift.x * 0.6     # the rest of the swing moves the ball a little on the screen
	var view := Basis(Vector3.UP, _yaw.x + rum_a) * Basis(Vector3.RIGHT, clampf(pitch + rum_b, -1.45, 0.6))
	view = view * Basis(Vector3.FORWARD, _roll.x + rum_a)
	var ray := Vector3(0.0, BALL_Y * tan(deg_to_rad(cam.fov * 0.5)), -1.0).normalized().rotated(Vector3.RIGHT, -_lift.x * 0.4)
	var off := _lag / sqrt(1.0 + _lag.length_squared() / 2.6) - view * ray * dist
	_avoid(b, v, off, dt)
	# Last guard: the camera stays above the surface the ball rolls on. Sprung, so touching down on the flank of a
	# ridge lifts the camera quickly but never in a single frame.
	var at := b.pos + off
	_hold = _spring(_hold, _below(b, at), 34.0, dt)
	at.y += maxf(_hold.x, 0.0)
	cam.transform = Transform3D(view, at)


## Heading, pitch and roll.
func _aim(b: BallSim, v: Vector3, sp: float, dt: float) -> void:
	# Heading: the lead cancels the lag of the spring and looks a touch into the turn the moment you steer.
	if Vector2(v.x, v.z).length() > 4.0:
		_yaw_goal = atan2(-v.x, -v.z)
	var lead := Game.steer * BallSim.turn_rate(sp, b.grounded) * 0.28
	var goal := _yaw.x + wrapf(_yaw_goal - lead - _yaw.x, -PI, PI)
	# Small turns follow at once, a sudden change of direction (a glancing landing) is swung through softly.
	_yaw = _spring(_yaw, goal, 8.5 / (1.0 + 1.1 * maxf(absf(goal - _yaw.x) - 0.15, 0.0)), dt)
	if absf(_yaw.x) > PI:
		_yaw.x = wrapf(_yaw.x, -PI, PI)

	# Pitch: along the travel on a ramp. In the air look to the landing point, and just before touching down
	# start turning to the way the ball will leave it.
	var land: Dictionary = Game.world.landing
	var ok: bool = not b.grounded and land.ok
	var travel := _soft_pitch(v) - LOOK_DOWN
	if ok:
		var to: Vector3 = land.pos - b.pos
		var n: Vector3 = land.normal
		var after := _soft_pitch(v - n * v.dot(n)) - LOOK_DOWN
		var chord := maxf(_soft_pitch(to) - 0.02, -0.95) if to.length_squared() > 9.0 else after
		_air_pitch = lerpf(after, chord, smoothstep(0.05, 0.7, float(land.time)))
	_air = _spring(_air, 0.75 if ok else 0.0, 7.0, dt)
	_pitch = _spring(_pitch, lerpf(travel, _air_pitch, _air.x), 5.0, dt)

	# Roll: lean into the turn, and part of the way along with a banked face.
	var lean := 0.10 * Game.steer
	if b.grounded:
		var right := Vector3(cos(_yaw.x), 0.0, -sin(_yaw.x))
		lean += 0.32 * atan2(b.normal.dot(right), maxf(b.normal.y, 0.2))
	_roll = _spring(_roll, 0.26 * tanh(lean / 0.26), 5.0, dt)


## +1 when the ball is above the ramp, -1 when it is below.
func _side(b: BallSim, r: Ramp, at: Vector2) -> float:
	if r == b.ramp and b.air_time < 0.8:
		return 1.0
	return _above(r, at, b.pos.y)


static func _above(r: Ramp, at: Vector2, y: float) -> float:
	return 1.0 if y > r.height(clampf(at.x, 0.0, r.length), clampf(at.y, -r.half_width, r.half_width)) else -1.0


## True when the ball reaches the start of the ramp too low and will pass beneath it.
static func _under_edge(r: Ramp, from: Vector2, to: Vector2, fall: float, y: float) -> bool:
	if from.x >= 0.0 or to.x <= 0.0:
		return false
	return y + fall * from.x / (from.x - to.x) < r.height(0.0, clampf(to.y, -r.half_width, r.half_width))


## Looks a moment ahead for ramps that would come between the ball and the camera, and swings around them early.
func _avoid(b: BallSim, v: Vector3, off: Vector3, dt: float) -> void:
	var up := 0.0
	var down := 0.0
	var now := false             # something is in the way already, not just soon
	var flat := maxf(Vector2(off.x, off.z).length(), off.length() * 0.35)
	var reach := 14.0 + v.length() * 0.34
	for r: Ramp in Game.world.ramps_near(b.pos):
		var at := r.to_local(b.pos)
		if not r.inside(at, reach):
			continue
		var own: bool = r == b.ramp and b.grounded
		var side := _side(b, r, at)
		for f in FUTURE:
			if own and f > 0.0:
				break
			var p := b.pos + v * f
			if not b.grounded:
				p.y -= 11.0 * f * f
			if f > 0.0:
				var next := r.to_local(p)
				var then := _above(r, next, p.y)
				if then != side and r.inside(next, 2.0) and not _under_edge(r, at, next, p.y - b.pos.y, b.pos.y):
					break                   # it will land there, so this guess of the future ends here
				side = then
			for a in ALONG:
				var q := p + off * a
				var l := r.to_local(q)
				if not r.inside(l, 0.8):
					continue
				var miss := 0.4 + 1.1 * a - (q.y - r.height(l.x, l.y)) * side
				if miss > 0.0:
					now = now or f == 0.0
					if side > 0.0: up = maxf(up, miss / (a * flat))
					else: down = maxf(down, miss / (a * flat))
	# `up` and `down` are what is missing with the lift already applied.
	var goal := 0.0
	if up > 0.0: goal = maxf(_lift.x, 0.0) + up
	elif down > 0.0: goal = minf(_lift.x, 0.0) - down
	goal = clampf(goal, -0.6, 0.7)
	_lift = _spring(_lift, goal, 3.5 if absf(goal) <= absf(_lift.x) else 18.0 if now else 9.0, dt)
	var stuck := (up > 0.0 and down > 0.0) or (now and down > 0.35)
	_tight = _spring(_tight, 1.0 if stuck else 0.0, 9.0 if stuck else 4.0, dt)


## Metres the camera is too low over the surface the ball rolls on, 0 when it is fine.
func _below(b: BallSim, p: Vector3) -> float:
	var r: Ramp = b.ramp
	if r == null or b.air_time > 0.8:
		return 0.0
	var l := r.to_local(p)
	return maxf(r.height(l.x, l.y) + 0.8 - p.y, 0.0) if r.inside(l, 0.5) else 0.0
