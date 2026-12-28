class_name Ramp
extends RefCounted
## One piece of track as pure maths. The ball collides with this formula and world/ramp.gdshader draws the same one.
##   s   = metres forward (towards -Z), 0..length        lat = metres to the right of its middle line, -half_width..half_width
##   middle line: x = origin.x + bend * S(s / length)
##   height     = origin.y - g0 * s + bank * lat + pipe * E(s) * lat^2 + kick at the end + the roof of a tunnel
## S = smoothstep, E = eases a half pipe in and out. Keep it the same as world/ramp_shape.gdshaderinc.
var id := 0
var piece := 0                ## which part of the course it belongs to
var stage := 0
var origin := Vector3.ZERO    ## middle of the near edge, render space
var length := 60.0
var half_width := 10.0
var g0 := 1.0                 ## metres down per metre forward
var bank := 0.0               ## sideways tilt, + raises the right side
var bend := 0.0               ## metres the middle line has moved sideways at the end
var pipe := 0.0               ## 1/m, how much the sides curl up
var ease := 0.0               ## metres over which that comes and goes
var kick := 0.0               ## metres the end curls up, a jump
var klen := 1.0               ## over this many metres
var kind := 0.0               ## 0 plain, 3 speed strip, 5 the place of your best run
var v0 := 40.0                ## m/s forward the ball settles at, start and end
var v1 := 40.0
var trap := false             ## a dead end, never continue a run here
# A tunnel is a floor and a roof. The roof starts as two legs that rise out of the track, with the mouth between them.
var top := 0.0                ## > 0: this is a roof, that many metres over the floor
var win := 0.0                ## half the width of the inside
var hin := 0.0                ## height of the inside
var rise := 1.0               ## metres until the roof has its full height
var red := false              ## the inner walls are red
var tube: Ramp = null         ## floor -> its roof
var floor_ramp: Ramp = null   ## roof -> its floor
# Always the same here, but the shared effects ask for them.
var g1 := 1.0
var k := 0.0


static func smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func smooth_slope(t: float) -> float:
	return 6.0 * t * (1.0 - t) if t > 0.0 and t < 1.0 else 0.0


func middle(s: float) -> float:
	return origin.x + (bend * smooth(s / length) if bend != 0.0 else 0.0)


func to_local(p: Vector3) -> Vector2:
	var s := origin.z - p.z
	return Vector2(s, p.x - (middle(s) if bend != 0.0 else origin.x))


func height(s: float, lat: float) -> float:
	var y := origin.y - g0 * s + bank * lat
	if pipe != 0.0: y += pipe * lat * lat * smooth(s / ease) * smooth((length - s) / ease)
	if kick != 0.0 and s > length - klen:
		var t := (s - length + klen) / klen
		y += kick * t * t
	if top > 0.0: y += dome(lat) * smooth(s / rise)
	return y


## Height of the finished roof over the floor.
func dome(lat: float) -> float:
	var u := lat / half_width
	return top * (1.0 - 0.10 * u * u)


## Height of the inside of the tunnel at lat, 0 at its walls.
func inner(lat: float) -> float:
	var u := absf(lat) / win
	return hin * pow(1.0 - pow(u, 3.2), 0.3125) if u < 1.0 else 0.0


## How far from the middle the ball can go inside the tunnel. It closes in softly at the mouth.
func room(s: float) -> float:
	return win - 1.0 * smooth(s / (rise * 0.6))


## (d height / d s, d height / d lat)
func slope(s: float, lat: float) -> Vector2:
	var a := Vector2(-g0, bank)
	if pipe != 0.0:
		var e0 := smooth(s / ease)
		var e1 := smooth((length - s) / ease)
		a.y += 2.0 * pipe * lat * e0 * e1
		a.x += pipe * lat * lat * (smooth_slope(s / ease) * e1 - e0 * smooth_slope((length - s) / ease)) / ease
	if kick != 0.0 and s > length - klen: a.x += 2.0 * kick * (s - length + klen) / (klen * klen)
	if top > 0.0:
		a.x += dome(lat) * smooth_slope(s / rise) / rise
		a.y -= 0.2 * top * lat / (half_width * half_width) * smooth(s / rise)
	return a


## Is there anything to stand on at this place?
func solid(s: float, lat: float) -> bool:
	return top <= 0.0 or absf(lat) >= win or (s > rise * 0.5 and dome(lat) * smooth(s / rise) >= inner(lat))


func point(s: float, lat: float) -> Vector3:
	return Vector3(middle(s) + lat, height(s, lat), origin.z - s)


func dir_flat(_s: float) -> Vector3:
	return Vector3.FORWARD


func normal(s: float, lat: float) -> Vector3:
	var a := slope(s, lat)
	if bend != 0.0: a.x -= a.y * bend * smooth_slope(s / length) / length
	return Vector3(-a.y, 1.0, a.x).normalized()


func inside(q: Vector2, margin := 0.0) -> bool:
	return q.x >= -margin and q.x <= length + margin and absf(q.y) <= half_width + margin
