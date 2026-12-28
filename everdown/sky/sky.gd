extends Node3D
## Sky, light, fog and glow. Every frame it writes the shader globals that all other parts read.

## What the colours in Regions do not say: stars, sun, clouds in the abyss, aurora, glow, exposure, abyss brightness,
## and how much of the horizon's colour reaches down into the abyss.
const LOOK: Array[Array] = [
	[1.0, 0.0, 0.80, 0.0, 0.75, 1.00, 1.0, 0.0],     # Neon Reef
	[0.0, 0.9, 0.38, 0.0, 0.35, 0.74, 0.8, 0.45],     # Sunrise
	[0.3, 0.6, 0.70, 0.0, 0.65, 1.00, 1.0, 0.0],     # The Deep
	[0.5, 0.0, 1.00, 0.0, 0.75, 1.00, 0.8, 0.0],     # Ember Fall
	[1.0, 0.0, 1.00, 1.0, 0.70, 0.95, 0.4, 0.0],     # Aurora
]
const COLOURS: Array[String] = ["up", "mid", "down", "face", "line", "edge", "alt"]
const HAZE := 1.45             ## overall thickness of the air
const CLEAR: Array[float] = [1.0, 0.85, 1.0, 1.0, 1.0]    ## thinner air where pale haze would turn the ramps to mud
const BLEND := 4.5            ## seconds for one region to turn into the next

var env := Environment.new()
var _col: Array[Color] = []             ## the look right now
var _look: Array[float] = []
var _haze := 0.002
var _old_col: Array[Color] = []         ## the look when the last blend began
var _old_look: Array[float] = []
var _old_haze := 0.002
var _region := 0
var _t := 1.0                           ## 0..1 through the blend
var _heat := 0.0
var _land_pos := Vector3.ZERO
var _land_time := -100.0
var _land_quality := 0.0


func _ready() -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 0.85
	env.glow_hdr_scale = 1.0
	env.glow_hdr_luminance_cap = 6.0
	env.glow_bloom = 0.0
	for i in 7:
		env.set_glow_level(i, [0.0, 0.6, 0.8, 0.7, 0.4, 0.0, 0.0][i])
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.custom_aabb = AABB(Vector3.ONE * -20000.0, Vector3.ONE * 40000.0)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := ShaderMaterial.new()
	m.shader = load("res://sky/sky.gdshader")
	quad.material_override = m
	add_child(quad)

	get_viewport().use_debanding = true
	Game.landed.connect(_on_landed)
	Game.origin_shifted.connect(func(o: Vector3) -> void: _land_pos -= o)
	Game.run_started.connect(func() -> void: _land_time = -100.0)
	show_region(Game.region)
	_write()


func _on_landed(quality: float, _speed: float, pos: Vector3, _normal: Vector3, _air: float) -> void:
	_land_pos = pos
	_land_time = Game.time
	_land_quality = quality


func tick(_dt: float, real_dt: float) -> void:
	_blend(real_dt)
	_heat += (Game.heat - _heat) * (1.0 - exp(-real_dt * 4.0))
	_write()


## Jumps straight to a region's look.
func show_region(index: int) -> void:
	_region = index
	var pal: Dictionary = Regions.LIST[index % Regions.LIST.size()]
	_col.clear()
	for n in COLOURS: _col.append(pal[n])
	_look.assign(LOOK[index % LOOK.size()])
	_haze = pal.haze * HAZE * CLEAR[index % CLEAR.size()]
	_t = 1.0


## Eases from the old look into the current region's look.
func _blend(real_dt: float) -> void:
	if Game.region != _region:
		_region = Game.region
		_old_col = _col.duplicate()
		_old_look = _look.duplicate()
		_old_haze = _haze
		_t = 0.0
	if _t >= 1.0: return
	_t = minf(_t + real_dt / BLEND, 1.0)
	var w := smoothstep(0.0, 1.0, _t)
	var pal: Dictionary = Game.pal()
	var look: Array = LOOK[_region % LOOK.size()]
	for i in COLOURS.size():
		_col[i] = _old_col[i].lerp(pal[COLOURS[i]], w)
	for i in _look.size():
		_look[i] = lerpf(_old_look[i], look[i], w)
	_haze = lerpf(_old_haze, pal.haze * HAZE * CLEAR[_region % CLEAR.size()], w)


## The shaders get linear light. The alpha of the first four colours carries stars, sun, clouds and aurora.
func _linear(i: int) -> Color:
	var c := _col[i].srgb_to_linear()
	if i == 2: c = c.lerp(_col[1].srgb_to_linear(), _look[7]) * _look[6]
	c.a = _look[i] if i < 4 else 1.0
	return c


func _write() -> void:
	RenderingServer.global_shader_parameter_set(&"g_up", _linear(0))
	RenderingServer.global_shader_parameter_set(&"g_mid", _linear(1))
	RenderingServer.global_shader_parameter_set(&"g_down", _linear(2))
	RenderingServer.global_shader_parameter_set(&"g_face", _linear(3))
	RenderingServer.global_shader_parameter_set(&"g_line", _linear(4))
	RenderingServer.global_shader_parameter_set(&"g_edge", _linear(5))
	RenderingServer.global_shader_parameter_set(&"g_alt", _linear(6))
	RenderingServer.global_shader_parameter_set(&"g_haze", _haze)
	RenderingServer.global_shader_parameter_set(&"g_heat", _heat)
	RenderingServer.global_shader_parameter_set(&"g_speed", Game.speed())
	RenderingServer.global_shader_parameter_set(&"g_time", Game.time)
	RenderingServer.global_shader_parameter_set(&"g_ball", Game.ball.pos if Game.ball else Vector3.ZERO)
	RenderingServer.global_shader_parameter_set(&"g_land_pos", _land_pos)
	RenderingServer.global_shader_parameter_set(&"g_land_time", _land_time)
	RenderingServer.global_shader_parameter_set(&"g_land_quality", _land_quality)
	env.glow_intensity = _look[4] * (1.0 + _heat * 0.06)
	env.tonemap_exposure = _look[5]
