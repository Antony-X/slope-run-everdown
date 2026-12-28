extends MeshInstance3D
## Ribbon of light behind the ball. A fixed strip mesh, the shader bends it along a short history of points.
const N := 96                    ## same as in trail.gdshader
const EVERY := 1.0 / 120.0       ## game seconds between stored points

var _pts := PackedVector4Array()
var _ups := PackedVector4Array()
var _mat := ShaderMaterial.new()
var _clock := 0.0                ## own game clock, stays small so the shader keeps its precision
var _since := 0.0
var _lift := -0.92
var _up := Vector3.UP
var _fresh := true


func _ready() -> void:
	_pts.resize(N); _ups.resize(N)
	var m := PlaneMesh.new()
	m.size = Vector2(1, 1); m.subdivide_width = 1; m.subdivide_depth = (N - 1) * 3 - 1
	_mat.shader = preload("res://ball/trail.gdshader")
	mesh = m
	material_override = _mat
	custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func clear() -> void:
	_fresh = true


func shift(o: Vector3) -> void:
	var o4 := Vector4(o.x, o.y, o.z, 0.0)
	for i in N: _pts[i] -= o4


## gap = metres of air under the ball, ground = normal of the ramp there.
func tick(dt: float, b: BallSim, gap: float, ground: Vector3, speed: float, flash: float) -> void:
	_clock += dt
	_since += dt
	if _clock > 600.0:
		for i in N: _pts[i].w -= _clock
		_clock = 0.0
	# On a ramp the ribbon lies exactly on the surface. In the air it hangs a little higher and already turns to the surface
	# it will land on, so it runs onto the ramp in one smooth line and never cuts through it.
	if b.grounded:
		_lift = -0.93
		_up = b.normal
	else:
		_lift = lerpf(_lift, -0.93 if gap < 6.0 else -0.78, 1.0 - exp(-dt * 10.0))
		_up = _up.lerp(ground, 1.0 - exp(-dt * 11.0)).normalized()
	var p := b.pos + _up * _lift
	var power := clampf(speed / 90.0, 0.0, 1.0)
	var head := Vector4(p.x, p.y, p.z, _clock)
	var up := Vector4(_up.x, _up.y, _up.z, power)
	if _fresh:
		_fresh = false
		_pts.fill(head); _ups.fill(up)
	elif _since >= EVERY:
		_since = fmod(_since, EVERY)
		for i in range(N - 1, 0, -1):
			_pts[i] = _pts[i - 1]
			_ups[i] = _ups[i - 1]
	_pts[0] = head
	_ups[0] = up
	var heat: float = Game.heat
	_mat.set_shader_parameter(&"pts", _pts)
	_mat.set_shader_parameter(&"ups", _ups)
	_mat.set_shader_parameter(&"now", _clock)
	_mat.set_shader_parameter(&"ball", b.pos)
	_mat.set_shader_parameter(&"heat", heat)
	_mat.set_shader_parameter(&"flash", flash)
	_mat.set_shader_parameter(&"width", 0.80 + heat * 0.09)
	_mat.set_shader_parameter(&"life", 0.48 + heat * 0.05)
