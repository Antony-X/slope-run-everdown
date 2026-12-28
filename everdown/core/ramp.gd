class_name Ramp
extends RefCounted
## One ramp as pure maths. The ball collides with this formula and the shader draws the same formula,
## so there are no seams, no bumps and no mesh colliders.
##
## A ramp is a height field over an arc on the map:
##   s   = metres along the arc, 0..length
##   lat = metres sideways from the centre line, + is right, -half_width..half_width
##   height(s, lat) = origin.y - drop(s) + profile(lat)
## heading 0 points to -Z, and a positive curvature turns right. |curvature| is kept >= MIN_CURV so one formula covers all.

const MIN_CURV := 1.0 / 3000.0
const ROUND := 3.0            ## metres, how rounded the top of a ridge is

var id := 0                   ## the same ramp always has the same id
var origin := Vector3.ZERO    ## start of the centre line, render space (moved by World when the origin shifts)
var heading := 0.0            ## radians at s = 0
var curvature := MIN_CURV     ## 1 / radius in metres
var length := 150.0
var g0 := 0.5                 ## downhill gradient at the start (0.5 = 0.5 m down per metre)
var g1 := 0.2                 ## downhill gradient at the end, negative = a launch lip
var half_width := 14.0
var k := 0.02                 ## > 0 trough: +k*lat^2.  < 0 ridge: slopes down at gradient -k on both sides
var bank := 0.0               ## sideways tilt gradient, + raises the right side
var hue := 0.0                ## 0..1, colour choice for the shader
var kind := 0.0               ## 0 trough, 1 ridge, 2 catch ramp, 3 boost, 4 landmark
var born := -100.0            ## Game.time when it appeared (catch ramps grow in)

var _r := 3000.0
var _sg := 1.0
var _f := Vector3.FORWARD
var _rt := Vector3.RIGHT


func setup() -> Ramp:
	if absf(curvature) < MIN_CURV:
		curvature = MIN_CURV if curvature >= 0.0 else -MIN_CURV
	_r = 1.0 / curvature
	_sg = signf(curvature)
	_f = Vector3(sin(heading), 0.0, -cos(heading))
	_rt = Vector3(cos(heading), 0.0, sin(heading))
	return self


## Render-space point -> Vector2(s, lat).
func to_local(p: Vector3) -> Vector2:
	var dx := p.x - origin.x
	var dz := p.z - origin.z
	var x := dx * _f.x + dz * _f.z
	var z := dx * _rt.x + dz * _rt.z
	var a := _sg * x
	var b := _sg * (_r - z)
	return Vector2(atan2(a, b) / curvature, _r - _sg * sqrt(a * a + b * b))


func drop(s: float) -> float:
	return g0 * s + 0.5 * (g1 - g0) * s * s / length


func profile(lat: float) -> float:
	if k >= 0.0:
		return k * lat * lat + bank * lat
	return k * (sqrt(lat * lat + ROUND * ROUND) - ROUND) + bank * lat


func height(s: float, lat: float) -> float:
	return origin.y - drop(s) + profile(lat)


## Surface point in render space.
func point(s: float, lat: float) -> Vector3:
	var th := curvature * s
	var q := _r - lat
	return origin + _f * (q * sin(th)) + _rt * (_r - q * cos(th)) + Vector3(0.0, -drop(s) + profile(lat), 0.0)


## Unit direction along the ramp at s, flat (no slope).
func dir_flat(s: float) -> Vector3:
	var th := curvature * s
	return _f * cos(th) + _rt * sin(th)


## Exact unit surface normal (points up).
func normal(s: float, lat: float) -> Vector3:
	var th := curvature * s
	var f := _f * cos(th) + _rt * sin(th)
	var r := _rt * cos(th) - _f * sin(th)
	var ds := -(g0 + (g1 - g0) * s / length) / maxf(0.2, 1.0 - curvature * lat)
	var dl := bank + (2.0 * k * lat if k >= 0.0 else k * lat / sqrt(lat * lat + ROUND * ROUND))
	return (Vector3.UP - f * ds - r * dl).normalized()


func inside(sl: Vector2, margin := 0.0) -> bool:
	return sl.x >= -margin and sl.x <= length + margin and absf(sl.y) <= half_width + margin


## Middle of the ramp, for broad checks.
func centre() -> Vector3:
	return point(length * 0.5, 0.0)


## 20 floats for a MultiMesh buffer (transform + colour + custom data). `base` is subtracted from the origin.
func pack(base := Vector3.ZERO) -> PackedFloat32Array:
	var o := origin - base
	# The shader reads the transform columns as raw parameters, see world/ramp.gdshader.
	# Rows of the 3x4 transform: column 0 = (heading, curvature, length), 1 = (g0, g1, half_width), 2 = (k, bank, hue).
	return PackedFloat32Array([
		heading, g0, k, o.x,
		curvature, g1, bank, o.y,
		length, half_width, hue, o.z,
		0.0, 0.0, 0.0, 1.0,
		born, kind, float(id & 0xffff) / 65535.0, 0.0])
