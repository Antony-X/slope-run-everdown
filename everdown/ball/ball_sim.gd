class_name BallSim
extends RefCounted
## The ball's physics. A pure function of state, input and ramps: no nodes, so rivals, bots and tests can run it too.
## On a ramp the ball is held to the exact surface and its speed comes from the energy sum, so height turns into speed
## and back without loss, at any frame rate. In the air it is a plain throw that you can still steer.
const RADIUS := 1.0
const GRAVITY := 22.0
const DIVE := 2.7                   ## gravity while holding in the air
const STICK := 42.0                 ## m/s^2 of extra hold over crests, more than that and the ball flies
const DRAG := 0.00115               ## sets the cruise speed at heat 0
const JUMP := 9.0                   ## m/s from a fully loaded release
const LOAD_TIME := 0.95             ## seconds to load fully
const LEAK_AFTER := 1.8             ## held longer than this, the load leaks away
const COYOTE := 0.16                ## seconds after the lip in which letting go still launches
const REFUND_TIME := 0.15
const MIN_SPEED := 74.0             ## below this a soft push from behind sets in
const FREE_TURN := 1.35             ## rad/s (77 degrees) of turning that costs nothing
const LIP_TIME := 0.25              ## letting go this close to the edge, or just after it, gives the full kick
const KICK := 10.5                  ## m/s of extra speed for a full release at the lip, an early one only hops
const WIDE := 0.9                   ## radians away from the way down after which turning further gets weaker
const WIDEST := 1.4                 ## and where it stops: like on skis you can cross the slope, but never climb it
const RISE := 13.0                  ## m/s, a full jump. Anything above it, thrown up by a side wall, bends into forward speed
const DIG := 16.0                   ## m/s^2 lost while an over-held ball leaks its load and digs in

var pos := Vector3.ZERO
var vel := Vector3(0, -5, -34)
var spin := Vector3.ZERO            ## rad/s, world space
var rot := Quaternion.IDENTITY
var grounded := false
var ramp: Ramp = null
var normal := Vector3.UP            ## last surface normal
var stream := Vector3.ZERO          ## which way the world runs down here, flat. main.gd sets it, ZERO switches the river off
var sl := Vector2.ZERO              ## (s, lat) of the contact point on the current ramp
var air_time := 0.0
var ground_time := 0.0
var load := 0.0                     ## 0..1, how loaded the ball is (hold on a ramp)
var slip := 0.0                     ## m/s the contact point skids after a landing, 0 while rolling
var turning := 0.0                  ## rad/s the velocity turns right now, + is right (for camera lean and sound)
var silks := 0                      ## perfect landings so far
var steep := 0.0                    ## 0..1 how much the last landing hit (sine of the angle)
# Set by step(), read by main.gd right after it.
var ev_released := 0.0              ## > 0 on the step the player let go, the power 0..1
var ev_landed := false
var ev_quality := 0.0
var ev_impact := 0.0
var ev_air := 0.0
var ev_launched := false

var _held := 0.0                    ## seconds of loading on this ramp
var _dive := 0.0                    ## seconds of diving, runs back while not diving
var _work := 0.0                    ## how much the player did in this flight: seconds of steering or diving, a release counts as one
var _push := 0.0                    ## speed still to be handed out (landing refund, boosts)
var _push_rate := 0.0
var _hands_off := 0.0               ## 0..1, how long the player has not steered
var _told := false                  ## the current flight has been announced with ev_launched
var _rolling := false
# Result of _find_hit().
var _hr: Ramp
var _hn := Vector3.UP
var _hq := Vector2.ZERO
var _hd := 0.0
var _hside := false


## The fastest turn right now, rad/s. The controls use it too, so the mouse maps exactly onto the turn.
## In the air only the flat part of the speed counts, so a long fall still steers strongly.
func max_turn() -> float:
	return turn_rate(vel.length(), true) if grounded else turn_rate(sqrt(vel.x * vel.x + vel.z * vel.z), false)


static func turn_rate(sp: float, on_ground: bool) -> float:
	return (3.0 if on_ground else 2.6) / (1.0 + sp / 95.0)


## Extra speed handed out smoothly over the next moment.
func boost(amount: float) -> void:
	_push += amount
	_push_rate = maxf(_push_rate, _push / REFUND_TIME)


func shift(o: Vector3) -> void:
	pos -= o


func step(dt: float, steer: float, heavy: bool, heat: float, ramps: Array, gravity := 1.0, assist := true) -> void:
	ev_landed = false
	ev_launched = false
	ev_released = 0.0
	_hands_off = move_toward(_hands_off, 1.0 if absf(steer) < 0.04 else 0.0, dt * (2.5 if absf(steer) < 0.04 else 12.0))
	_load(dt, heavy)
	_speed(dt, heat)
	if grounded:
		_roll(dt, steer, GRAVITY * gravity, ramps, assist)
	else:
		_fly(dt, steer, heavy, GRAVITY * gravity, ramps)
	_spin(dt)


## Keeps the ball on its way down: `way` is the way down here. Free inside WIDE, no further turn away at WIDEST, led back past it.
func _downhill(w: float, way: Vector3) -> float:
	if stream == Vector3.ZERO: return w
	var off := atan2(way.x * vel.z - way.z * vel.x, way.x * vel.x + way.z * vel.z)     # + is right of the way down
	var a := absf(off)
	if a < WIDE: return w
	if w * off > 0.0: w *= 1.0 - smoothstep(WIDE, WIDEST, a)
	return w - signf(off) * 2.2 * smoothstep(WIDEST - 0.1, WIDEST + 0.5, a)


## Hold to load, let go to launch. Also works just after the lip.
func _load(dt: float, heavy: bool) -> void:
	if heavy:
		if grounded:
			_held += dt
			load = smoothstep(0.0, 1.0, _held / LOAD_TIME) if _held < LEAK_AFTER else maxf(0.0, load - dt * 0.9)
		elif air_time > COYOTE:
			if load > 0.0: vel *= 1.0 - 0.4 * dt      # held past the edge: the kick is wasted and costs a little speed
			load = maxf(0.0, load - dt * 5.0)
			_held = 0.0
		return
	if load > 0.12 and (grounded or air_time <= COYOTE):
		ev_released = load
		var kick := 1.0 if _at_lip() else 0.0
		vel += (normal + Vector3.UP * 0.35).normalized() * JUMP * lerpf(0.8, 1.15, kick) * load
		boost(KICK * kick * load)
		_work = 1.0
		if grounded: _leave(true)
		elif not _told:
			_told = true
			ev_launched = true
	load = 0.0
	_held = 0.0


## True in the last moment before the end of the ramp and for a moment after it.
func _at_lip() -> bool:
	if not grounded: return true
	var along := vel.dot(ramp.dir_flat(sl.x))
	return along > 1.0 and ramp.length - sl.x < along * LIP_TIME


## Drag, the push from behind when slow, and speed owed from landings.
func _speed(dt: float, heat: float) -> void:
	var sp := vel.length()
	if sp < 0.01: return
	var over := maxf(0.0, sp - 165.0)
	var gain := -sp * sp * DRAG * (sp / 105.0) / (1.0 + heat * 0.5) - over * over * 0.004
	if grounded or absf(vel.y) < sp * 0.8:
		var climbing := grounded and vel.dot(ramp.dir_flat(sl.x)) < 0.0
		gain += clampf(((24.0 if climbing else MIN_SPEED) - sp) * 0.9, 0.0, 22.0)
	if grounded and _held > LEAK_AFTER:
		gain -= DIG * smoothstep(40.0, 70.0, sp)
	if grounded and ramp.kind == 3.0:
		gain += 26.0
	gain *= dt
	if _push > 0.0:
		var p := minf(_push, _push_rate * dt)
		_push -= p
		gain += p
		if _push <= 0.0: _push_rate = 0.0
	vel *= maxf(0.0, 1.0 + gain / sp)


func _roll(dt: float, steer: float, g: float, ramps: Array, assist: bool) -> void:
	var sp := vel.length()
	var w := max_turn() * steer
	if ramp.k < 0.0: w = _surf(w, steer, sp)
	var scrub := maxf(0.0, absf(w) - FREE_TURN) * 0.2
	if assist: w += _guide(sp, g) * (1.0 - absf(steer))
	w = _downhill(w, ramp.dir_flat(sl.x))
	turning = w
	vel = vel.rotated(normal, -w * dt) * (1.0 - scrub * dt)
	sp = vel.length()
	var v1 := vel + (normal * normal.y - Vector3.UP) * (g * dt)
	var p1 := pos + (vel + v1) * (0.5 * dt)
	var y0 := pos.y

	# The contact point, not the centre, is what touches the surface.
	var foot := p1 - normal * RADIUS
	var q := ramp.to_local(foot)
	if q.x > ramp.length or q.x < -0.6:
		_take_off(p1, v1, g, dt, q.x > ramp.length)
		return
	var n: Vector3
	var d: float
	if absf(q.y) <= ramp.half_width:
		n = ramp.normal(q.x, q.y)
		d = (foot.y - ramp.height(q.x, q.y)) * n.y
	else:                              # rolling over the rounded side edge
		var c := p1 - ramp.point(q.x, signf(q.y) * ramp.half_width)
		n = c.normalized()
		d = c.length() - RADIUS
		if n.y < 0.3 or d > 0.6:
			_take_off(p1, v1, g, dt, true)
			return
	var out := v1.dot(n)
	if out > (g * n.y + STICK) * dt and out > 0.0:
		_take_off(p1, v1, g, dt, false)
		return
	d = clampf(d, -0.03 - 14.0 * dt, 0.03 + 14.0 * dt)
	pos = p1 - n * d
	v1 -= n * out
	var e := sp * sp + 2.0 * g * (y0 - pos.y)
	vel = v1.normalized() * sqrt(e) if e > 36.0 else v1
	normal = n
	sl = q
	ground_time += dt

	if _find_hit(pos - vel * dt, pos, ramps, ramp): _touch(dt)


## Steering into the face of a ridge rides it: the ball climbs to a line below the top and holds it there against
## gravity, instead of shooting over the top. Steering away, or a jump, leaves the face at once.
func _surf(w: float, steer: float, sp: float) -> float:
	var face := smoothstep(Ramp.ROUND * 0.6, Ramp.ROUND * 1.6, absf(sl.y))
	var dir := ramp.dir_flat(sl.x)
	var along := absf(vel.dot(dir))
	if face <= 0.0 or along < sp * 0.4: return w
	var up := dir.cross(Vector3.UP) * -signf(sl.y)
	var into := signf(up.dot(vel.cross(Vector3.UP)))   # +1 when steering right points up the face
	if steer * into <= 0.0: return w
	var room := absf(sl.y) - ramp.half_width * 0.3
	var climb := clampf(room * 1.8 / sp, 0.0, 0.4)
	var bend := ramp.curvature * vel.dot(dir) * into   # follow the ramp round its curve
	var limit := (climb - atan2(vel.dot(up), along)) * 9.0 + bend
	return lerpf(w, minf(absf(w), maxf(limit, -1.5) * (absf(steer) if limit < 0.0 else 1.0)) * into, face)


## Keeps a hands-off ball on a pleasant line: round the bend with the ramp, easing to the middle of a trough,
## or carving along the face of a ridge. Any steering takes over at once.
func _guide(sp: float, g: float) -> float:
	var dir := ramp.dir_flat(sl.x)
	var along := vel.dot(dir)
	var side := dir.cross(Vector3.UP)          # points right
	if along < 0.0 and sp < 60.0:              # climbing the ramp the wrong way and running out of speed: come about
		return -signf(vel.dot(side)) * 2.0 * smoothstep(60.0, 28.0, sp) * _hands_off
	var fit := smoothstep(0.45, 0.8, absf(along) / maxf(sp, 1.0))
	if fit <= 0.0: return 0.0
	var tilt := normal.dot(side)
	var w := ramp.curvature * along * sqrt(1.0 - tilt * tilt)
	var sgn := signf(along)
	var off := atan2(vel.dot(side) * sgn, absf(along))  # heading to the right of the ramp's line
	if sgn < 0.0: off = -off
	if ramp.k >= 0.0:
		var want := clampf(-sl.y * 0.035, -0.4, 0.4) * sgn
		w += clampf((want - off) * 2.2, -0.8, 0.8) * _hands_off
	else:
		w -= clampf(g * normal.y * tilt * sgn / maxf(sp, 15.0), -0.8, 0.8) * 0.8
		w -= clampf(off, -0.5, 0.5) * 1.2 * _hands_off
	return w * fit


func _take_off(p1: Vector3, v1: Vector3, g: float, dt: float, clean: bool) -> void:
	pos = p1
	vel = v1 - normal * (normal.y * g * dt)
	_leave(clean)


func _leave(tell: bool) -> void:
	grounded = false
	air_time = 0.0
	ground_time = 0.0
	_rolling = false
	_told = tell
	ev_launched = tell


func _fly(dt: float, steer: float, heavy: bool, g: float, ramps: Array) -> void:
	air_time += dt
	if not _told and air_time > 0.09:
		_told = true
		ev_launched = true
	var extra := 0.0
	if heavy:
		extra = g * (DIVE - 1.0) * smoothstep(COYOTE * 0.4, COYOTE * 1.6, air_time)
		_dive += dt
	else:
		_dive = maxf(0.0, _dive - dt * 0.7)
	_work += dt * (absf(steer) + float(heavy))
	g += extra
	var w := _downhill(max_turn() * steer, stream)
	turning = w
	vel = vel.rotated(Vector3.UP, -w * dt)
	var p0 := pos
	pos += vel * dt - Vector3.UP * (0.5 * g * dt * dt)
	vel.y -= g * dt
	if vel.y > RISE:
		var sp := vel.length()
		vel.y = lerpf(vel.y, RISE, 1.0 - exp(-dt * 7.0))
		var flat := sqrt(vel.x * vel.x + vel.z * vel.z)
		if flat > 1.0:
			var k := sqrt(maxf(0.0, sp * sp - vel.y * vel.y)) / flat
			vel.x *= k
			vel.z *= k
	if extra > 0.0 and vel.y < 0.0:              # a dive starts with a burst; held on, it only bends the path and then brakes
		vel *= 1.0 - (smoothstep(0.25, 0.7, _dive) + 0.45 * smoothstep(0.9, 1.8, _dive)) * extra * dt * -vel.y / maxf(vel.length_squared(), 100.0)
	if _find_hit(p0, pos, ramps, null): _touch(dt)
	else: _under(p0, dt, ramps)


## The underside is solid too: a ball that comes from below slides along it and never pops up through a ramp.
func _under(p0: Vector3, dt: float, ramps: Array) -> void:
	for r: Ramp in ramps:
		var q := r.to_local(pos)
		if q.x < 0.0 or q.x > r.length or absf(q.y) > r.half_width: continue
		var gap := pos.y - r.height(q.x, q.y)
		if gap < -3.0 * RADIUS or gap > RADIUS: continue
		var q0 := r.to_local(p0)
		if p0.y - r.height(q0.x, clampf(q0.y, -r.half_width, r.half_width)) > 0.0: continue
		var n := r.normal(q.x, q.y)
		var deep := RADIUS + gap * n.y
		if deep <= 0.0: continue
		var vn := maxf(0.0, vel.dot(n))
		pos -= n * minf(deep, vn * dt + 0.05)
		if vn > 0.0:
			var sp := vel.length()
			vel -= n * vn
			vel *= sp / maxf(vel.length(), 1.0) if vn < sp * 0.5 else 1.0
		return


## Finds the ramp whose top side was crossed on the way from p0 to p1. Coming from below never counts.
func _find_hit(p0: Vector3, p1: Vector3, ramps: Array, skip: Ramp) -> bool:
	var found := false
	var best := -1e9
	for r: Ramp in ramps:
		if r == skip: continue
		var o := r.origin
		var dx := p1.x - o.x
		var dz := p1.z - o.z
		var hw := r.half_width
		var reach := r.length + hw + 2.0
		if dx * dx + dz * dz > reach * reach: continue
		var dy := p1.y - o.y
		var side := (absf(r.k) * (hw if r.k > 0.0 else 1.0) + absf(r.bank)) * hw
		if dy > side + maxf(0.0, -r.g1) * r.length * 0.5 + 3.0: continue
		if dy < -maxf(r.g0, r.g1) * r.length - side - 3.0 - absf(p1.y - p0.y): continue
		var q := r.to_local(p1)
		if q.x < -0.5 or q.x > r.length: continue
		var e := absf(q.y) - hw
		if e > RADIUS: continue
		var lat := clampf(q.y, -hw, hw)
		var h := r.height(q.x, lat)
		var gap := p1.y - h
		if gap > 1.9 * RADIUS or h < best: continue
		var n := r.normal(q.x, lat)
		var d := gap * n.y - RADIUS
		if d >= 0.0: continue
		var q0 := r.to_local(p0)
		var gap0 := p0.y - r.height(q0.x, clampf(q0.y, -hw, hw))
		if gap0 <= 0.0: continue       # the centre was under the surface: pass through
		var clip := false
		if e > 0.0:                    # touching only the rounded side edge
			var c := p1 - r.point(q.x, lat)
			d = c.length() - RADIUS
			if d >= 0.0: continue
			n = c.normalized()
			clip = n.dot(r.normal(q.x, lat)) < 0.85
			if n.y < 0.05: continue
		if vel.dot(n) >= 0.0: continue
		if d < -0.05 and gap0 * n.y < RADIUS: d = maxf(d, -0.05)   # was already half in: ease out, no pop
		found = true
		best = h
		_hr = r
		_hn = n
		_hq = q
		_hd = d
		_hside = clip
	return found


## The ball meets a ramp: a seam, a side edge or a landing.
func _touch(_dt: float) -> void:
	pos -= _hn * _hd
	var sp := vel.length()
	var vn := -vel.dot(_hn)
	vel += _hn * vn
	if _hside:                                   # clipped an edge: slide off it, keep the speed
		boost((sp - vel.length()) * 0.8)
		return
	var sine := clampf(vn / maxf(sp, 1.0), 0.0, 1.0)
	var flight := air_time
	var seam := grounded or not _told
	grounded = true
	ramp = _hr
	normal = _hn
	sl = _hq
	air_time = 0.0
	ground_time = 0.0
	_held = 0.0
	load = 0.0
	var work := _work
	_work = 0.0
	if (seam or flight < 0.3) and sine < 0.3:                      # rolled onto the next ramp or a tiny hop: nothing is lost
		vel = vel.normalized() * sp
		return
	var angle := rad_to_deg(asin(sine))
	# Graded against what was possible: the longer the flight, the harder it is to meet the slope.
	if _hr.kind == 2.0: angle += 5.0      # a rescue ramp already fits the fall, so on its own it is only clean
	else: angle -= 9.0 * smoothstep(0.8, 2.4, flight)
	angle += 5.0 * smoothstep(1.3, 2.4, _dive)   # still diving after so long: it comes down heavy
	var quality := clampf(1.0 - (angle - 4.0) / 48.0, 0.0, 1.0)
	# Silk is earned: a real flight that the player shaped, met within `limit` degrees. A fast ball flies flatter, so it has to match closer.
	var limit := 4.8 if _hr.kind == 2.0 else lerpf(9.0, lerpf(24.5, 17.5, smoothstep(100.0, 135.0, sp)), smoothstep(0.8, 2.2, flight))
	limit -= 5.0 * smoothstep(1.3, 2.4, _dive)
	var off := rad_to_deg(asin(sine))
	var silk := smoothstep(0.1, 0.3, work) * smoothstep(0.4, 0.8, flight) * (1.0 - smoothstep(limit - 0.5, limit + 0.5, off))
	quality = lerpf(minf(quality, 0.88), 1.0 - 0.06 * clampf(off / maxf(limit, 1.0), 0.0, 1.0), silk)
	_told = false
	_rolling = false
	steep = sine
	ev_landed = true
	ev_quality = quality
	if quality > 0.9: silks += 1
	ev_impact = vn
	ev_air = flight
	boost((sp - vel.length()) * lerpf(0.5, 1.0, smoothstep(0.0, 0.85, quality)) + (7.0 if quality > 0.9 else 0.0))


## Rolling matches the ground exactly. After a landing the old spin slips into the new one. In the air it just keeps going.
func _spin(dt: float) -> void:
	if grounded:
		var want := normal.cross(vel) / RADIUS
		if _rolling:
			spin = want
			slip = 0.0
		else:
			spin = spin.lerp(want, 1.0 - exp(-dt * 16.0)).move_toward(want, dt * 45.0)
			slip = (want - spin).length() * RADIUS
			_rolling = slip < 0.05
	else:
		slip = 0.0
	var a := spin.length()
	if a > 0.001: rot = (Quaternion(spin / a, a * dt) * rot).normalized()
