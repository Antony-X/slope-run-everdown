extends Node3D
## The ball breaks: shards of blue glass that fly from where it hit.
const SHARDS := 150
var broken := false
var _mm := MultiMesh.new()
var _mat := ShaderMaterial.new()
var _node := MultiMeshInstance3D.new()
var _until := -1.0


func _ready() -> void:
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = _shard_mesh()
	_mm.instance_count = 1
	_mm.set_instance_transform(0, Transform3D(Basis(Vector3(1, 0, -100), Vector3(-1, 1, 2), Vector3.ZERO), Vector3.ZERO))
	_mat.shader = load("res://world/shatter.gdshader")
	_mat.render_priority = 2
	_node.multimesh = _mm
	_node.material_override = _mat
	_node.custom_aabb = AABB(Vector3.ONE * -9000.0, Vector3.ONE * 18000.0)
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_node)
	Game.smashed.connect(_on_smashed)
	Game.run_started.connect(_whole)
	Game.revived.connect(_whole)


func _whole() -> void:
	broken = false
	get_parent().parts.ball_view.visible = true


func _on_smashed(pos: Vector3, _speed: float, _clean: bool) -> void:
	broken = true
	get_parent().parts.ball_view.visible = false
	_until = Game.time + 2.0
	_mm.set_instance_transform(0, Transform3D(Basis(Vector3(1, 0, Game.time), Vector3(-1.3, 1.3, 2.6), Vector3(0, 0, randf() * 50.0)), pos - Vector3(0, 1.3, 0)))
	_mm.set_instance_color(0, Color(Game.ball.vel.x * 0.4, 7.0, 13.0, 0.0))
	_mm.set_instance_custom_data(0, Color(1.3, 1.0, 0, 0))


func tick(_dt: float, _real_dt: float) -> void:
	_node.visible = Game.time < _until or Engine.get_frames_drawn() < 5
	if _node.visible: _mat.set_shader_parameter(&"now", Game.time)


## All shards of one pane plus its flash. UV = home in the pane, UV2 = (random, 0 centre .. 1 rim, -1 = flash).
func _shard_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for i in SHARDS:
		var home := Vector2((float(i % 15) + rng.randf()) / 15.0, (float(i / 15) + rng.randf()) / 10.0)
		var n := rng.randi_range(3, 5)
		var id := (i + 0.5) / SHARDS
		var pts: Array[Vector3] = []
		var turn := rng.randf() * TAU
		for j in n:
			var an := turn + (j + rng.randf_range(-0.28, 0.28)) * TAU / n
			pts.append(Vector3(cos(an), sin(an), 0.0) * rng.randf_range(0.5, 1.0))
		for j in n:
			for p: Vector3 in [Vector3.ZERO, pts[j], pts[(j + 1) % n]]:
				v.append(p)
				uv.append(home)
				uv2.append(Vector2(id, 0.0 if p == Vector3.ZERO else 1.0))
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		v.append(Vector3(q.x, q.y, 0.0))
		uv.append(q * 0.5 + Vector2(0.5, 0.5))
		uv2.append(Vector2(0.0, -1.0))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
