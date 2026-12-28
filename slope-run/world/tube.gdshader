shader_type spatial;
// The inside of a tunnel: an arch with ribs that rush past. Red walls break the ball.
render_mode skip_vertex_transform, cull_disabled, unshaded, shadows_disabled, fog_disabled;
#include "res://world/ramp_shape.gdshaderinc"
global uniform vec4 g_up : source_color;
global uniform vec4 g_mid : source_color;
global uniform vec4 g_down : source_color;
global uniform vec4 g_face : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;
global uniform vec4 g_line : source_color;
global uniform float g_time;
global uniform float g_haze;
global uniform vec3 g_ball;
#include "res://sky/sky_lib.gdshaderinc"

varying vec3 at;                // metres along, across, up
varying float around;           // 0..1
varying vec3 wp;
varying flat vec4 roof;
varying flat vec4 more;         // length, half width outside, red, slope

void vertex() {
	mat4 m = MODEL_MATRIX;
	roof = vec4(m[1].x, m[1].y, m[1].z, max(m[2].x, 0.01));
	more = vec4(m[0].x, m[0].y, m[2].y, m[0].z);
	float a = VERTEX.x * PI, s = VERTEX.z * more.x;
	vec2 c = vec2(-cos(a), sin(a));
	vec2 e = sign(c) * pow(abs(c), vec2(0.625));
	at = vec3(s, e.x * roof.y, max(e.y, 0.0) * roof.z);
	around = VERTEX.x;
	wp = m[3].xyz + vec3(at.y, at.z - more.w * s, -s);
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
}

void fragment() {
	float over = roof_height(roof, more.y, at.x, at.y) - at.z;
	if (over < 0.0) discard;
	vec3 to = wp - CAMERA_POSITION_WORLD;
	float dist = length(to);
	vec3 V = to / dist;
	float s = at.x * sqrt(1.0 + more.w * more.w), len = more.x * sqrt(1.0 + more.w * more.w);
	float ps = length(vec2(dFdx(s), dFdy(s))) + 1e-4;
	float d = abs(fract(s / 10.0) - 0.5) * 10.0;                              // a rib every 10 metres
	float rib = smoothstep(5.0 - 0.22 - ps, 5.0 - 0.22 + ps, d) * (1.0 - smoothstep(1.5, 5.0, ps));
	float pa = length(vec2(dFdx(around), dFdy(around))) + 1e-5;
	float q = abs(fract(around * 10.0) - 0.5);
	float along = smoothstep(0.5 - 0.02 - pa * 10.0, 0.5 - 0.02 + pa * 10.0, q) * (1.0 - smoothstep(0.02, 0.08, pa));
	float run = exp(-abs(fract((s - g_time * 150.0) / 60.0) - 0.5) * 9.0);     // light that runs ahead
	vec3 wall = more.z > 0.5 ? vec3(1.0, 0.012, 0.035) : g_edge.rgb;
	float low = more.z > 0.5 ? 1.0 - smoothstep(2.9, 3.3, at.z) : 0.0;
	vec3 c = g_face.rgb * 0.8 + g_line.rgb * along * 0.35;
	c += mix(g_edge.rgb, wall, low) * rib * (0.55 + run * 1.5);
	c += vec3(1.0, 0.012, 0.035) * low * (0.42 + 0.25 * exp(-at.z));
	float mouth = over / max(length(vec2(dFdx(over), dFdy(over))), 1e-4) * ps;
	c += mix(g_edge.rgb, vec3(1.0, 0.25, 0.22), low) * (exp(-max(mouth, 0.0) * 6.0) + exp(-(len - s) * 3.0)) * 0.9;
	vec3 b = wp - g_ball;
	c += vec3(0.03, 0.45, 0.95) * 0.25 / pow(1.0 + dot(b, b) * 0.10, 1.6);
	float f = 1.0 - exp(-pow(dist * g_haze, 1.4));
	ALBEDO = clamp(mix(c, sky(V), f), 0.0, 12.0);
}
