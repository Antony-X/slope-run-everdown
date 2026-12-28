shader_type spatial;
// A dark tower beside the track with thin lines, brightest around its roof. It melts into the sky below and far away.
render_mode unshaded, shadows_disabled, fog_disabled;
global uniform vec4 g_up : source_color;
global uniform vec4 g_mid : source_color;
global uniform vec4 g_down : source_color;
global uniform vec4 g_face : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;
global uniform vec4 g_line : source_color;
global uniform float g_time;
global uniform float g_haze;
#include "res://sky/sky_lib.gdshaderinc"

varying vec3 lp;          // metres from the middle
varying vec3 wp;
varying flat vec4 box;    // size, and one number per box

void vertex() {
	box = INSTANCE_CUSTOM;
	lp = VERTEX * box.xyz;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Metres to the nearest edge of the face this point lies on.
float to_edge() {
	vec3 e = box.xyz * 0.5 - abs(lp);
	return max(min(e.x, e.y), min(max(e.x, e.y), e.z));
}

void fragment() {
	vec3 to = wp - CAMERA_POSITION_WORLD;
	float dist = length(to), e = to_edge(), px = fwidth(e) + 1e-4;
	float w = max(0.12, px);
	float line = (1.0 - smoothstep(w - px * 0.5, w + px, e)) * (0.12 / w);
	float down = box.y * 0.5 - lp.y;
	// Floors every 6 metres. They fade before they get thinner than a pixel.
	float fy = fwidth(down) / 6.0 + 1e-5;
	float d = abs(fract(down / 6.0) - 0.5) * 12.0;
	float level = smoothstep(6.0 - 0.16 - fy * 6.0, 6.0, d) * (1.0 - smoothstep(0.05, 0.22, fy)) * step(0.5, down);
	float high = exp(-down * 0.018);
	vec3 c = g_face.rgb * 0.8 + sky_soft(reflect(to / dist, vec3(0.0, 1.0, 0.0))) * 0.03;
	c += g_line.rgb * (line * 0.95 + level * 0.16) * (0.15 + 0.85 * high) + g_edge.rgb * exp(-down * 0.5) * 0.05;
	float f = 1.0 - exp(-pow(dist * g_haze * 1.15, 1.4));
	f = max(f, smoothstep(60.0, 330.0, down));
	ALBEDO = mix(c, sky(to / dist), f);
}
