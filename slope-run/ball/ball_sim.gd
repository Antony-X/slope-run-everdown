class_name BallSim
extends RefCounted
## The ball's physics. It rolls down on its own and always gains speed. You move it sideways.
## Keys push it with a little weight behind it. The mouse moves it by exact metres.
const RADIUS := 1.0
const GRAVITY := 12.0               ## m/s^2 against the falling track: a slow, floating fall
const SIDE := 27.0                  ## m/s sideways with a key held, more when the ball is faster
const GRIP := 8.5                   ## 1/s, how quickly it answers
const AIR_GRIP := 7.0
const TILT := 42.0                  ## a slope to the side pulls, m/s for a tilt of 1
const MOUSE_RATE := 28.0            ## 1/s, how quickly the asked metres are handed over
const EDGE := 0.5                   ## metres past the edge that still hold the ball, in the player's favour
const HANG := 0.75                  ## s, off the side the ball hangs before it really falls
const CATCH := 5.0                  ## metres under an edge from which it still gets back up
const STICK := 50.0                 ## m/s^2, the track may drop away this fast before the ball flies

var pos := Vector3.ZERO
var vel := Vector3(0, -30, -30)
var spin := Vector3.ZERO            ## rad/s, world space
var rot := Quaternion.IDENTITY
var grounded := false
var ramp: Ramp = null
var normal := Vector3.UP
var sl := Vector2.ZERO
var air_time := 0.0
var owed := 0.0                     ## metres the mouse asked for and the ball has not moved yet
var load := 0.0                     ## unused here, the shared ball shader asks for it
var hit_wall := false               ## touched the red wall of a tunnel
var ev_landed := false
var ev_launched := false
var ev_impact := 0.0
var ev_air := 0.0
var ev_saved := false               ## came back over an edge from below
var _slide := 0.0                   ## sideways speed from keys and slopes
var _tilt := Vector2(-1.0, 0.0)     ## slope of the track under the ball
var _dip := 0.0                     ## metres the ball is still under its true height after a catch, fades out
var _beside := false                ## left over the side, not over the end
var _rolling := false


func shift(o: Vector3) -> void:
	pos -= o


## Height of the ball's centre over the track, straight up.
static func lift(a: Vector2) -> float:
	return RADIUS * sqrt(1.0 + a.x * a.x + a.y * a.y)


func step(dt: float, steer: float, ramps: Array) -> void:
	ev_landed = false
	ev_launched = false
	ev_saved = false
	var f := -vel.z
	_sideways(dt, steer, f)
	if grounded: _roll(dt, f, ramps)
	else: _fly(dt, f, ramps)
	_spin(dt)


func _sideways(dt: float, steer: float, f: float) -> void:
	var want := steer * SIDE * (1.0 + f / 250.0)
	if grounded: want -= _tilt.y * TILT
	_slide = lerpf(_slide, want, 1.0 - exp(-dt * (GRIP if grounded else AIR_GRIP)))
	var m := clampf(owed * MOUSE_RATE, -90.0, 90.0)
	owed -= m * dt
	vel.x = _slide + m


func _roll(dt: float, f: float, ramps: Array) -> void:
	var goal := lerpf(ramp.v0, ramp.v1, clampf(sl.x / ramp.length, 0.0, 1.0))
	f += (goal - f) * (1.0 - exp(-dt * (4.5 if ramp.kind == 3.0 else 2.6)))
	vel.z = -f
	pos.x += vel.x * dt
	pos.z -= f * dt
	var y := pos.y + _dip + vel.y * dt
	# The highest track the ball can roll onto from here.
	var on: Ramp = null
	var best := y - 0.6
	for r: Ramp in ramps:
		var q := r.to_local(pos)
		if q.x < 0.0 or q.x > r.length or absf(q.y) > r.half_width + (EDGE if r.tube == null else 0.0) or not r.solid(q.x, q.y): continue
		var h := r.height(q.x, q.y) + lift(r.slope(q.x, q.y))
		if h > best and h < y + 0.8:
			best = h
			on = r
	if on == null and ramp.tube != null and sl.x < ramp.length - 1.0: on = ramp       # its walls hold the ball, see _walls
	if on == null:
		var q := ramp.to_local(pos)
		_beside = q.x < ramp.length and q.x > 0.0
		_leave(y)
		return
	var q := on.to_local(pos)
	if on.tube != null:
		q = _walls(on, q)
	var a := on.slope(q.x, q.y)
	if (a.x - _tilt.x) * f + (a.y - _tilt.y) * vel.x < -STICK * dt and on == ramp and on.pipe == 0.0 and on.top <= 0.0:    # the track drops away: a crest
		_beside = false
		_leave(y)
		return
	_dip *= exp(-dt * 13.0)
	_rest_on(on, q)


func _leave(y: float) -> void:
	pos.y = y - _dip
	grounded = false
	air_time = 0.0
	_rolling = false
	ev_launched = true


## Inside a tunnel the walls hold the ball, or break it where they are red.
func _walls(r: Ramp, q: Vector2) -> Vector2:
	var most := r.tube.room(q.x)
	if absf(q.y) <= most: return q
	if r.tube.red and q.x > r.tube.rise * 0.3:
		hit_wall = true
		return q
	pos.x += signf(q.y) * most - q.y
	q.y = signf(q.y) * most
	if vel.x * q.y > 0.0:
		_slide = 0.0
		owed = 0.0
		vel.x = 0.0
	return q


func _rest_on(r: Ramp, q: Vector2) -> void:
	ramp = r
	sl = q
	_tilt = r.slope(q.x, q.y)
	normal = r.normal(q.x, q.y)
	pos.y = r.height(q.x, q.y) + lift(_tilt) - _dip
	vel.y = -vel.z * _tilt.x + vel.x * _tilt.y


func _fly(dt: float, f: float, ramps: Array) -> void:
	air_time += dt
	var g := GRAVITY
	if _beside: g *= lerpf(0.12, 1.0, smoothstep(0.15, HANG, air_time))
	var p0 := pos
	pos += vel * dt - Vector3.UP * (0.5 * g * dt * dt)
	vel.y -= g * dt
	for r: Ramp in ramps:
		var q := r.to_local(pos)
		if q.x < -0.4 or q.x > r.length: continue
		var out := absf(q.y) - r.half_width - EDGE
		if out > 0.0:
			_help_back(dt, f, r, q, out)
			continue
		if not r.solid(q.x, q.y): continue
		var a := r.slope(q.x, q.y)
		var y := r.height(q.x, q.y) + lift(a)
		if pos.y > y:
			if _beside and pos.y < y + 2.5:          # back over the track: settle on it, no floating
				var up := vel.y - a.x * f - a.y * vel.x
				vel.y -= maxf(up, 0.0) * (1.0 - exp(-dt * 25.0)) + 45.0 * dt
			continue
		var q0 := r.to_local(p0)
		var under := r.height(q0.x, q0.y) + lift(a) - p0.y
		if under > (1.7 if q.x > 0.0 or r.top <= 0.0 else 0.5): continue        # it is below this one, not on it
		if r.tube != null: q = _walls(r, q)
		ev_impact = maxf(0.0, -vel.dot(r.normal(q.x, q.y)))
		ev_air = air_time
		ev_landed = true
		ev_saved = _beside
		grounded = true
		air_time = 0.0
		_dip = clampf(y - pos.y, 0.0, 1.7) if under > 0.05 else 0.0
		_rest_on(r, q)
		return


## Beside the track and steering back: the ball rises just enough to roll over the edge again.
func _help_back(dt: float, f: float, r: Ramp, q: Vector2, out: float) -> void:
	if r.top > 0.0 or out > 18.0 or vel.x * q.y > -2.0 * absf(q.y): return
	var lat := signf(q.y) * r.half_width
	var a := r.slope(q.x, lat)
	var h := pos.y - r.height(q.x, lat) - lift(a)
	if h > 0.0 or h < -CATCH: return
	var t := maxf(out / absf(vel.x), 0.02)
	var up := vel.y - a.x * f
	vel.y += clampf(clampf((0.1 - h) / t, 0.0, 26.0) - up, 0.0, 340.0 * dt)


## Rolling matches the ground exactly. After a landing the old spin slips into the new one. In the air it just keeps going.
func _spin(dt: float) -> void:
	if grounded:
		var want := normal.cross(vel) / RADIUS
		if _rolling: spin = want
		else:
			spin = spin.lerp(want, 1.0 - exp(-dt * 16.0)).move_toward(want, dt * 45.0)
			_rolling = (want - spin).length() < 0.05
	var a := spin.length()
	if a > 0.001: rot = (Quaternion(spin / a, a * dt) * rot).normalized()
