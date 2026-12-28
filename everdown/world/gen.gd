extends RefCounted
## Pure functions of (seed, true cell). No state, safe on worker threads. Positions are relative to a chunk, so they stay exact.
## The field is a river: every ramp starts near its cell's anchor and is bent so its lip throws you at an anchor one layer down.
const CX := 245                ## metres between anchors
const CY := 140                ## metres between layers
const NX := 3                  ## cells per chunk sideways
const NY := 2                  ## layers per chunk
const W := CX * NX
const H := CY * NY
const MAX := 38                ## most ramps in one chunk
const FLIGHT := 130.0          ## metres of designed air between a lip and the next entry
const FALL := 68.0             ## metres the ball falls in that air at about 65 m/s, faster lands further down the ramp
const HOP := 335.0
const INTO := 55.0             ## metres after the entry where a normal flight comes down
const DROP_EVERY := 2          ## a Drop sits on every 2nd region border
const DROP_ABOVE := 330.0      ## metres without ramps before the border
const DROP_BELOW := 200.0


## The road of the first seconds: true positions, more important than everything else. World sets it before any chunk is made.
static var road: Array[Ramp] = []
static var road_cell := Vector3i(1 << 20, 0, 0)     ## this cell's ramp starts where the road ends
static var road_end := Vector3.ZERO
static var road_heading := 0.0


static func rng_for(c: Vector3i, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4i(c.x, c.y, c.z, Game.world_seed + salt))
	return rng


## Metres until (< 0: past) the border of the Drop this depth belongs to, or INF when it is not in one.
static func drop_border(depth: float) -> float:
	var n := roundi(depth / Regions.DEPTH)
	if n < 1 or (n - 1) % DROP_EVERY != 0: return INF
	var left := n * Regions.DEPTH - depth
	return left if left < DROP_ABOVE and left > -DROP_BELOW else INF


## Which way the river flows here, radians. Slow waves, so neighbours agree and routes stay readable.
static func flow(x: float, y: float, z: float) -> float:
	var p := float(Game.world_seed % 1000) * 0.77
	return _wave(x, y, z, p) - _wave(0.0, -200.0, -600.0, p)


static func _wave(x: float, y: float, z: float, p: float) -> float:
	return 1.1 * sin(x / 1100.0 + y / 1500.0 + p) + 1.1 * sin(z / 1300.0 - y / 1200.0 + p * 1.7) + 0.4 * sin((x + z) / 900.0 + p * 2.3)


static func anchor(c: Vector3i, base: Vector3i, cache: Dictionary) -> Vector3:
	var key := Vector4i(c.x, c.y, c.z, 1)
	var got: Variant = cache.get(key)
	if got != null: return got
	if c == road_cell: return road_end - Vector3(base.x * CX, base.y * CY, base.z * CX)
	var rng := rng_for(c, 1)
	var at := Vector3(
		(float(c.x - base.x) + fposmod(c.y * 0.7549, 1.0) + rng.randf_range(-0.2, 0.2)) * CX,
		float(c.y - base.y) * CY + rng.randf_range(-12.0, 12.0),
		(float(c.z - base.z) + fposmod(c.y * 0.5698, 1.0) + rng.randf_range(-0.2, 0.2)) * CX)
	cache[key] = at
	return at


## Entry direction of the main ramp of a cell. Strong bends (bend = +-1) come in at an angle.
static func head(c: Vector3i, base: Vector3i, cache: Dictionary) -> float:
	if c == road_cell: return road_heading
	var key := Vector4i(c.x, c.y, c.z, 2)
	var got: Variant = cache.get(key)
	if got != null: return got
	var a := anchor(c, base, cache)
	var rng := rng_for(c, 5)
	var h := flow(float(base.x) * CX + a.x, float(c.y) * CY, float(base.z) * CX + a.z) + rng.randf_range(-0.15, 0.15)
	h += 0.42 * bend(c)
	cache[key] = h
	return h


static func bend(c: Vector3i) -> float:
	var x := rng_for(c, 6).randf()
	return -1.0 if x < 0.08 else (1.0 if x > 0.92 else 0.0)


static func dir(h: float) -> Vector3:
	return Vector3(sin(h), 0.0, -cos(h))


static func bearing(d: Vector3) -> float:
	return atan2(d.x, -d.z)


## Bend a ramp that starts at `from` with heading `h` so that the straight flight after its lip passes over `to`.
static func aim(r: Ramp, from: Vector3, h: float, to: Vector3, max_turn: float) -> void:
	var d := to - from
	var dist := Vector2(d.x, d.z).length()
	var delta := clampf(angle_difference(h, bearing(d)), -max_turn, max_turn)
	var air := maxf(40.0, dist - r.length)
	r.origin = from
	r.heading = h
	r.curvature = delta * (r.length + air) / (r.length * 0.5 + air) / r.length


## Choose the lip so that the flight arrives just above the entry at `to`.
static func fit_lip(r: Ramp, to: Vector3) -> void:
	r.g1 = clampf(2.0 * (r.origin.y - to.y - FALL) / r.length - r.g0, -0.02, 0.36)


## The ramps of a cell that really stand there: a proposal is dropped when it crosses or crowds a more important one,
## so no two ramps ever make a trap. This depends only on the seed and the cell. Use one cache per chunk.
static func cell_ramps(c: Vector3i, base: Vector3i, cache: Dictionary, out: Array[Ramp]) -> void:
	var mine := anchor(c, base, cache)
	for me: Array in entries(c, base, cache):
		var ok := true
		if absi(c.x) < 6 and absi(c.z) < 9 and c.y > -9 and c.y < 5:
			for f in _road(base, cache):
				if near(me[0], f) and conflict(me[0], f): ok = false
			if ok and c != road_cell:                # its first ramp was moved to the end of the road
				var first: Ramp = entries(road_cell, base, cache)[0][0]
				if near(me[0], first) and conflict(me[0], first): ok = false
		for y in range(-1, 2):
			for x in range(-3, 4):
				for z in range(-3, 4):
					if not ok: break
					if absi(x) == 3 and absi(z) == 3: continue
					var off := anchor(c + Vector3i(x, y, z), base, cache) - mine
					if off.x * off.x + off.z * off.z > 560.0 * 560.0: continue
					for o: Array in entries(c + Vector3i(x, y, z), base, cache):
						if o[1] <= me[1]: continue
						var d: Vector3 = o[2] - me[2]
						if Vector2(d.x, d.z).length() > o[3] + me[3] or absf(d.y) > o[4] + me[4] + 15.0: continue
						if not near(me[0], o[0]): continue
						if conflict(me[0], o[0]):
							ok = false
							break
		if ok: out.append(me[0])


static func _road(base: Vector3i, cache: Dictionary) -> Array:
	var got: Variant = cache.get("road")
	if got != null: return got
	var out := []
	for f in road:
		var r := Ramp.new()
		r.origin = f.origin - Vector3(base.x * CX, base.y * CY, base.z * CX)
		r.heading = f.heading; r.curvature = f.curvature; r.length = f.length
		r.g0 = f.g0; r.g1 = f.g1; r.half_width = f.half_width; r.k = f.k; r.bank = f.bank
		out.append(r.setup())
	cache["road"] = out
	return out


## [ramp, importance, centre, flat radius, half height] of every proposal of a cell.
static func entries(c: Vector3i, base: Vector3i, cache: Dictionary) -> Array:
	var got: Variant = cache.get(c)
	if got != null: return got
	var ramps: Array[Ramp] = []
	propose(c, base, cache, ramps)
	var out := []
	var rng := rng_for(c, 3)
	for r in ramps:
		var mid := r.centre()
		var a := r.point(0.0, 0.0) - mid
		var b := r.point(r.length, 0.0) - mid
		var flat := maxf(Vector2(a.x, a.z).length(), Vector2(b.x, b.z).length()) + r.half_width + 5.0
		out.append([r, rng.randf() + (9.0 if c == road_cell else 0.0) + (0.0 if r != ramps[0] else 1.0), mid, flat, maxf(absf(a.y), absf(b.y)) + absf(r.profile(r.half_width))])
	cache[c] = out
	return out


static func propose(c: Vector3i, base: Vector3i, cache: Dictionary, out: Array[Ramp]) -> void:
	var a := anchor(c, base, cache)
	var ty := float(c.y) * CY
	if drop_border(-ty) != INF: return
	var tx := float(base.x) * CX + a.x
	var tz := float(base.z) * CX + a.z
	var rng := rng_for(c, 2)
	var pal: Dictionary = Regions.LIST[posmod(floori(-ty / Regions.DEPTH), Regions.LIST.size())]
	var h := head(c, base, cache)
	var curve := bend(c) if c != road_cell else 0.0
	var on := h - 0.42 * curve
	# The entry one layer down that fits best.
	var want := a + dir(on) * HOP
	var sx := fposmod((c.y - 1) * 0.7549, 1.0)
	var sz := fposmod((c.y - 1) * 0.5698, 1.0)
	var mx := base.x + roundi(want.x / CX - sx)
	var mz := base.z + roundi(want.z / CX - sz)
	var best := want + Vector3(0, -CY, 0)
	var next := c
	var score := INF
	for x in range(mx - 1, mx + 2):
		for z in range(mz - 1, mz + 2):
			var b := anchor(Vector3i(x, c.y - 1, z), base, cache)
			var d := b - a
			var s := absf(Vector2(d.x, d.z).length() - HOP) + 170.0 * absf(angle_difference(on, bearing(d)))
			if s < score:
				score = s
				best = b
				next = Vector3i(x, c.y - 1, z)
	var r := Ramp.new()
	r.id = hash(c)
	var to := best - a
	var dist := Vector2(to.x, to.z).length()
	r.length = clampf(dist - FLIGHT, 150.0, 285.0)
	r.g0 = rng.randf_range(0.48, 0.56)
	r.hue = rng.randf()
	r.half_width = rng.randf_range(24.0, 30.0)
	r.k = rng.randf_range(0.008, 0.013)
	var tilt := 55.0
	var luck := rng.randf() if c != road_cell else 1.0
	var ridge := 0.10 + 0.22 * float(pal.ridge)
	if luck < ridge:                       # a long surf ridge: two wide steep faces
		r.kind = 1.0
		r.half_width = rng.randf_range(26.0, 31.0)
		r.k = -rng.randf_range(0.8, 1.1)
		r.g0 = 0.54
		tilt = 0.0
	elif curve != 0.0:              # a strongly banked bend that still ends at the next entry
		r.half_width = rng.randf_range(27.0, 32.0)
		tilt = 85.0
	elif luck < ridge + 0.17:              # a wide shallow bowl
		r.half_width = rng.randf_range(33.0, 37.0)
		r.k = 0.0045
	elif luck < ridge + 0.28:              # a narrow fast chute that pushes
		r.kind = 3.0
		r.half_width = rng.randf_range(14.0, 16.0)
		r.k = 0.032
		r.g0 = 0.6
	elif luck < ridge + 0.34:              # a giant
		r.kind = 4.0
		r.half_width = 46.0
		r.k = 0.0055
	var down := best + dir(head(next, base, cache)) * INTO if next != c else best
	aim(r, a, h, down, 0.8)
	fit_lip(r, best)
	r.bank = clampf(-r.curvature * tilt, -0.36, 0.36)
	out.append(r.setup())
	# The second choice: beside the main line and a little lower, so a flight that drifts sideways still finds a road.
	if c != road_cell:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var q := Ramp.new()
		q.id = hash([c, 1])
		q.length = r.length * rng.randf_range(0.7, 0.95)
		q.origin = a + dir(h) * 60.0 + dir(h + PI * 0.5) * side * (r.half_width + rng.randf_range(38.0, 60.0)) + Vector3.DOWN * rng.randf_range(20.0, 42.0)
		q.heading = h + side * rng.randf_range(0.0, 0.25)
		q.curvature = r.curvature * 0.7
		q.g0 = 0.54
		q.g1 = rng.randf_range(0.1, 0.25)
		q.hue = rng.randf()
		if rng.randf() < 0.3:
			q.kind = 1.0
			q.half_width = rng.randf_range(16.0, 22.0)
			q.k = -rng.randf_range(0.6, 0.9)
		else:
			q.half_width = rng.randf_range(20.0, 27.0)
			q.k = rng.randf_range(0.009, 0.018)
			q.bank = clampf(-q.curvature * 55.0, -0.2, 0.2)
		out.append(q.setup())


## Quick flat test: can the outlines touch at all? Three discs along each ramp are enough to rule most pairs out.
static func near(a: Ramp, b: Ramp) -> bool:
	var la := a.length / 6.0
	var lb := b.length / 6.0
	var reach := sqrt(la * la + a.half_width * a.half_width) + sqrt(lb * lb + b.half_width * b.half_width) + 16.0
	reach *= reach
	var p := [b.point(lb, 0.0), b.point(lb * 3.0, 0.0), b.point(lb * 5.0, 0.0)]
	for i in 3:
		var q := a.point(la * (i * 2 + 1), 0.0)
		for j in 3:
			var d: Vector3 = p[j] - q
			if d.x * d.x + d.z * d.z < reach: return true
	return false


static func conflict(a: Ramp, b: Ramp) -> bool:
	return _cuts(a, b) or _cuts(b, a)


## True when some of a runs through b, or passes it with too little height for a ball to fit.
static func _cuts(a: Ramp, b: Ramp) -> bool:
	var above := false
	var below := false
	for i in 15:
		for j in 5:
			var p := a.point(a.length * i / 14.0, a.half_width * (j * 0.5 - 1.0))
			var q := b.to_local(p)
			if q.x < -8.0 or q.x > b.length + 8.0 or absf(q.y) > b.half_width + 6.0: continue
			var d := p.y - b.height(clampf(q.x, 0.0, b.length), clampf(q.y, -b.half_width, b.half_width))
			if absf(d) < 14.0: return true
			if d > 0.0: above = true
			else: below = true
	return above and below
