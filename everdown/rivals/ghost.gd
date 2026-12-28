extends Node3D
## Records this run and replays the best one from the same start as a faint outline ball.
const RATE := 0.1                 ## seconds between samples
const MAX := 6000                 ## ten minutes
const MAGIC := 0x45564731

var active := false
var gap := 0.0                    ## metres, + = the ghost is deeper than the player
var ahead := false
var _file := ""
var _rec_p := PackedVector3Array()   ## this run, relative to its start
var _rec_v := PackedVector3Array()
var _n := 0
var _p := PackedVector3Array()       ## the best run
var _v := PackedVector3Array()
var _best_start := PackedFloat64Array([0.0, 0.0, 0.0])
var _start := PackedFloat64Array([0.0, 0.0, 0.0])
var _t := 0.0
var _mesh := MeshInstance3D.new()
var _mat := ShaderMaterial.new()
var _rot := Quaternion.IDENTITY
var _task := -1


func _ready() -> void:
	_rec_p.resize(MAX)
	_rec_v.resize(MAX)
	var s := SphereMesh.new()
	s.radial_segments = 32
	s.rings = 16
	_mat.shader = load("res://rivals/ghost.gdshader")
	_mesh.mesh = s
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_file = load("res://score/score.gd").save_dir() + "ghost_%d.bin" % Game.world_seed
	_load()
	Game.run_started.connect(_on_run_started)


func _on_run_started() -> void:
	_finish(false)
	var b: BallSim = Game.ball
	_start = PackedFloat64Array([Game.off_x + b.pos.x, Game.off_y + b.pos.y, Game.off_z + b.pos.z])
	_n = 0
	_t = 0.0
	active = _p.size() > 20
	for i in 3:
		if absf(_start[i] - _best_start[i]) > 1.0: active = false


## Start-relative position of the ball. GDScript floats are 64 bit, so this stays exact far away.
func _relative(p: Vector3) -> Vector3:
	return Vector3(Game.off_x + p.x - _start[0], Game.off_y + p.y - _start[1], Game.off_z + p.z - _start[2])


func tick(dt: float, on: bool) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if dt <= 0.0: return
	var b: BallSim = Game.ball
	if _t >= _n * RATE and _n < MAX:
		_rec_p[_n] = _relative(b.pos)
		_rec_v[_n] = b.vel
		_n += 1
	_t += dt
	var k := _t / RATE
	var i := int(k)
	if not active or i + 1 >= _p.size():
		_mesh.visible = false
		active = false
		gap = 0.0
		return
	# Hermite curve through position and velocity, so ten samples a second still look perfectly smooth.
	var u := k - i
	var u2 := u * u
	var u3 := u2 * u
	var q := _p[i] * (2.0 * u3 - 3.0 * u2 + 1.0) + _p[i + 1] * (3.0 * u2 - 2.0 * u3) \
		+ _v[i] * ((u3 - 2.0 * u2 + u) * RATE) + _v[i + 1] * ((u3 - u2) * RATE)
	var pos := Vector3(q.x + _start[0] - Game.off_x, q.y + _start[1] - Game.off_y, q.z + _start[2] - Game.off_z)
	gap = b.pos.y - pos.y
	ahead = gap > 0.0
	_mesh.visible = on
	var v := _v[i].lerp(_v[i + 1], u)
	var axis := Vector3.UP.cross(v)
	var w := axis.length()
	if w > 0.1: _rot = (Quaternion(axis / w, w * dt) * _rot).normalized()
	_mesh.transform = Transform3D(Basis(_rot), pos)
	_mat.set_shader_parameter("show", smoothstep(4.0, 14.0, pos.distance_to(b.pos)) * 0.8)


## Keep this run if it got down faster than the best one over the stretch both covered.
func _finish(now: bool) -> void:
	if _n < 200: return
	var depth := -_rec_p[_n - 1].y
	if _p.size() > 20 and _best_start == _start:
		var old_depth := -_p[_p.size() - 1].y
		var d := minf(depth, old_depth)
		if depth < old_depth * 0.5 or _time_to(_rec_p, _n, d) >= _time_to(_p, _p.size(), d): return
	_p = _rec_p.slice(0, _n)
	_v = _rec_v.slice(0, _n)
	_best_start = _start.duplicate()
	if now:
		_write(_file, _p, _v, _best_start)
	elif _task == -1:
		_task = WorkerThreadPool.add_task(_write.bind(_file, _p, _v, _best_start))


func _time_to(p: PackedVector3Array, n: int, depth: float) -> int:
	var lo := 0
	var hi := n - 1
	while lo < hi:
		var mid := (lo + hi) >> 1
		if -p[mid].y < depth: lo = mid + 1
		else: hi = mid
	return lo


static func _write(file: String, p: PackedVector3Array, v: PackedVector3Array, start: PackedFloat64Array) -> void:
	var f := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if f == null: return
	f.store_32(MAGIC)
	f.store_var(start)
	f.store_var(p)
	f.store_var(v)
	f.close()
	DirAccess.rename_absolute(file + ".tmp", file)


func _load() -> void:
	if not FileAccess.file_exists(_file): return
	var f := FileAccess.open(_file, FileAccess.READ)
	if f == null or f.get_32() != MAGIC: return
	var s = f.get_var()
	var p = f.get_var()
	var v = f.get_var()
	if s is PackedFloat64Array and s.size() == 3 and p is PackedVector3Array and v is PackedVector3Array and p.size() == v.size():
		_best_start = s
		_p = p
		_v = v


func _exit_tree() -> void:
	if _task != -1: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_finish(true)
