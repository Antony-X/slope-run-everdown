shader_type spatial;
// The whole ribbon is made here from a short history of the ball, so the mesh never changes.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

const int N = 96;
global uniform vec4 g_alt : source_color;
uniform vec4 pts[N];   // xyz = place, w = game time it was there
uniform vec4 ups[N];   // xyz = surface up, w = strength 0..1
uniform float now = 0.0;
uniform float life = 0.7;
uniform float width = 0.8;
uniform float heat = 0.0;
uniform float flash = 0.0;
uniform float gain = 1.0;
uniform vec3 ball = vec3(0.0);

varying float v_age;
varying float v_side;
varying float v_power;
varying float v_near;
varying float v_head;
varying vec3 v_ray;

vec4 spline(vec4 a, vec4 b, vec4 c, vec4 d, float t) {
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t);
}

void vertex() {
	float u = UV.y * float(N - 1);
	int i = min(int(u), N - 2);
	float f = u - float(i);
	int ia = max(i - 1, 0);
	int id = min(i + 2, N - 1);
	vec4 p = spline(pts[ia], pts[i], pts[i + 1], pts[id], f);
	vec4 ahead = spline(pts[ia], pts[i], pts[i + 1], pts[id], min(f + 0.25, 1.0));
	vec4 back = spline(pts[ia], pts[i], pts[i + 1], pts[id], max(f - 0.25, 0.0));
	vec4 up = mix(ups[i], ups[i + 1], f);
	vec3 dir = back.xyz - ahead.xyz;
	dir = dot(dir, dir) > 1e-8 ? normalize(dir) : vec3(0.0, 0.0, -1.0);
	vec3 side = cross(dir, up.xyz);
	side = dot(side, side) > 1e-6 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	v_age = clamp((now - p.w) / life, 0.0, 1.0);
	v_side = UV.x * 2.0 - 1.0;
	v_power = up.w;
	// The light gathers behind the ball: it starts as a thin glow at its outline, opens over some metres, then thins out to a thread.
	float back_m = distance(p.xyz, pts[0].xyz);
	v_head = mix(0.30, 1.0, smoothstep(0.8, 6.5, back_m));
	float w = width * mix(0.30, 1.0, smoothstep(0.5, 6.5, back_m)) * mix(1.0, 0.12, v_age * v_age) * (0.6 + 0.4 * up.w);
	vec3 at = p.xyz + side * v_side * w + up.xyz * (0.022 * w * w); // the rim follows the hollow of the ramp
	vec4 v = VIEW_MATRIX * vec4(at, 1.0);
	v_near = smoothstep(1.5, 5.5, -v.z);
	v_ray = v.xyz;
	VERTEX = v.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float x = min(abs(v_side), 1.0);
	float h = clamp(heat / 5.0, 0.0, 1.0);
	float fade = pow(1.0 - v_age, 1.8);
	// Never draw over the ball: the light comes out from behind its outline.
	vec3 ray = normalize(v_ray);
	vec3 bv = (VIEW_MATRIX * vec4(ball, 1.0)).xyz;
	fade *= smoothstep(0.95, 1.75, length(bv - ray * dot(bv, ray)));
	float soft = 1.0 - x * x;
	float core = exp(-x * x * 90.0);
	float body = exp(-x * x * 7.0) * soft * soft;
	float rail = exp(-pow((x - 0.62) / 0.16, 2.0)) * soft;
	vec3 cyan = mix(vec3(0.0, 0.42, 1.0), vec3(0.12, 0.62, 1.0), h);
	vec3 tail = mix(vec3(0.0, 0.22, 0.95), g_alt.rgb, smoothstep(0.2, 0.8, h));
	vec3 col = mix(cyan, tail, smoothstep(0.0, 0.75, v_age));
	vec3 white = vec3(0.85, 0.95, 1.0);
	vec3 c = col * body * (0.42 + h * 0.14) + mix(col, white, (0.05 + h * 0.3) * (1.0 - v_age)) * core * (0.80 + h * 0.55) + col * rail * (0.05 + h * 0.10);
	ALBEDO = c * 1.5 * fade * v_power * v_near * v_head * gain * (1.0 + flash * 1.5);
}
