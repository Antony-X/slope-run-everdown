shader_type spatial;
// The whole sky on one far triangle pair, drawn only where no ramp covers it.
render_mode skip_vertex_transform, cull_disabled, unshaded, shadows_disabled, fog_disabled;
global uniform vec4 g_up : source_color;
global uniform vec4 g_mid : source_color;
global uniform vec4 g_down : source_color;
global uniform vec4 g_face : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;
global uniform float g_time;
global uniform float g_heat;
varying vec3 dir;

#include "res://sky/sky_lib.gdshaderinc"
// Round points about `px` pixels wide wherever they stand on the screen: dx and dy are how d changes from pixel to pixel.
float stars(vec3 d, vec3 dx, vec3 dy, float cells, float px, float density) {
	vec3 id = floor(d * cells);
	vec3 h = fract(sin(vec3(dot(id, vec3(127.1, 311.7, 74.7)), dot(id, vec3(269.5, 183.3, 246.1)), dot(id, vec3(113.5, 271.9, 124.6)))) * 43758.5453);
	vec3 s = normalize(id + 0.15 + 0.7 * h);
	if (floor(s * cells) != id || h.x * h.y > density) return 0.0;
	float size = fract(h.z * 17.0);
	float r = px * (0.5 + 0.5 * size * size);
	float twinkle = 0.75 + 0.25 * sin(g_time * (1.0 + 3.0 * h.y) + h.x * 40.0);
	vec3 D = s - d;
	float a = dot(dx, dx), b = dot(dx, dy), c = dot(dy, dy), u = dot(D, dx), v = dot(D, dy);
	float away = length(vec2(c * u - b * v, a * v - b * u)) / max(a * c - b * b, 1e-20);
	return (1.0 - smoothstep(r * 0.4, r * 1.3, away)) * (0.25 + size * size) * twinkle;
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0);
	vec4 v = INV_PROJECTION_MATRIX * vec4(VERTEX.xy * 2.0, 1.0, 1.0);
	dir = mat3(INV_VIEW_MATRIX) * (v.xyz / v.w);
}

void fragment() {
	vec3 d = normalize(dir);
	vec3 dx = dFdx(d), dy = dFdy(d);
	float px = 1.7 * max(VIEWPORT_SIZE.y / 900.0, 0.8);
	vec3 c = sky(d);
	if (g_up.a > 0.01) {
		float a = stars(d, dx, dy, 70.0, px, 0.16) + stars(d.zxy, dx.zxy, dy.zxy, 38.0, px * 1.4, 0.08) * 1.3;
		c += mix(vec3(0.8, 0.88, 1.0), g_edge.rgb, 0.3) * a * g_up.a * smoothstep(-0.25, 0.15, d.y);
	}
	// The sun's disc, with a soft rim.
	float s = dot(d, SUN);
	// Between regions it grows from a point instead of hanging there as a pale ghost.
	float k = smoothstep(0.0, 0.6, g_mid.a), power = max(g_mid.a, 0.6);
	if (k > 0.01) c += (g_edge.rgb * 0.5 + 0.5) * power * power * smoothstep(1.0 - 0.0070 * k * k, 1.0 - 0.0052 * k * k, s) * 1.6;
	ALBEDO = c;
}
