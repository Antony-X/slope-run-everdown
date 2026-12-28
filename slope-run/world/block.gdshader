shader_type spatial;
// A red block: the only red thing in the game. It stays clear in the distance, so you always see it in time.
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
	float w = max(0.16, px * 1.2);
	float line = 1.0 - smoothstep(w - px * 0.5, w + px, e);
	vec3 red = vec3(1.0, 0.012, 0.035);
	vec3 c = red * (0.20 + 0.34 * exp(-e * 1.1) + 0.10 * smoothstep(-2.0, 3.5, lp.y));
	c += mix(red, vec3(1.0, 0.45, 0.4), 0.35) * line * 2.1;
	if (box.w > 0.5) {                                  // the moving ones carry stripes
		float x = fract((lp.x + lp.y) / 1.8);
		float s = fwidth((lp.x + lp.y) / 1.8);
		c += red * 0.42 * smoothstep(0.0, s + 0.02, x) * (1.0 - smoothstep(0.5, 0.52 + s, x));
	}
	float f = 1.0 - exp(-pow(dist * g_haze * 0.55, 1.4));
	ALBEDO = mix(c, sky(to / dist), f);
}
