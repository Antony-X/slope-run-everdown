shader_type spatial;
// Every platform: dark glass with thin lines, bright edges and light that runs with the ball. One unshaded pass.
render_mode skip_vertex_transform, cull_disabled, unshaded, shadows_disabled, fog_disabled;
#include "res://world/ramp_shape.gdshaderinc"
global uniform vec4 g_up : source_color;
global uniform vec4 g_mid : source_color;
global uniform vec4 g_down : source_color;
global uniform vec4 g_face : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;
global uniform float g_time;
global uniform float g_heat;
global uniform vec4 g_line : source_color;
global uniform float g_haze;
global uniform float g_land_time;
global uniform float g_land_quality;
global uniform vec3 g_ball;
global uniform vec3 g_land_pos;
#include "res://sky/sky_lib.gdshaderinc"

const float CELL = 2.5;                 // metres between lines
const float THICK = 13.0;               // metres, how deep the sides of a platform go
const vec3 GOLD = vec3(1.0, 0.62, 0.12);

varying vec2 sl;                        // metres along, metres across
varying vec3 wp;
varying vec3 wn;
varying vec2 skirt;                     // 1 on the sides, metres below the top
varying flat vec4 ramp;                 // length, half width, kind, random number
varying flat vec4 roof;                 // the roof of a tunnel: height, half width inside, height inside, metres until complete
varying flat float stretch;             // metres on the surface per metre forward

void vertex() {
	RampP p = ramp_params(MODEL_MATRIX);
	float s = VERTEX.z * p.len, lat = VERTEX.x * p.hw;
	roof = COLOR;
	vec3 n;
	wp = ramp_point(p, s, lat, n);
	float up = 0.0;
	if (roof.x > 0.0) {
		up = roof_height(roof, p.hw, s, lat);
		wp.y += up;
		float hs = n.z / n.y + roof.x * ds(s / roof.w) / roof.w, hl = -n.x / n.y - 0.2 * roof.x * lat / (p.hw * p.hw) * ss(s / roof.w);
		n = normalize(vec3(-hl, 1.0, hs));
	}
	wp.y += VERTEX.y * (THICK + up);
	skirt = vec2(UV.x, -VERTEX.y * (THICK + up));
	wn = UV.x > 0.5 ? vec3(UV2.x, 0.0, UV2.y) : n;
	stretch = sqrt(1.0 + p.g0 * p.g0);
	sl = vec2(s * stretch, lat);            // metres on the surface, so the squares are square
	ramp = vec4(p.len * stretch, p.hw, INSTANCE_CUSTOM.y, INSTANCE_CUSTOM.z);
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = mat3(VIEW_MATRIX) * wn;
}

// A repeating line, `w` wide in units of x. Never thinner than a pixel: it gets fainter instead, so nothing shimmers.
float grid(float x, float w, float px) {
	float draw = clamp(w, px, 0.5);
	float d = abs(fract(x - 0.5) - 0.5) * 2.0;
	float l = 1.0 - smoothstep(draw - px * 1.2, draw + px * 1.2, d);
	return mix(l * w / draw, w, clamp(px * 2.5 - 0.6, 0.0, 1.0));
}

// A line of width w metres at distance x from its middle, at least a pixel and a bit wide.
float rim(float x, float w, float px) {
	float draw = max(w, px * 1.1);
	return (1.0 - smoothstep(draw - px * 0.5, draw + px, x)) * mix(1.0, w / draw, 0.55);
}

void fragment() {
	vec3 to = wp - CAMERA_POSITION_WORLD;
	float dist = length(to);
	vec3 V = to / dist;
	vec3 N = normalize(wn);
	float len = ramp.x, hw = ramp.y, kind = ramp.z;
	bool strip = kind > 2.5 && kind < 3.5, best = kind > 4.5;
	vec3 glow = best ? GOLD : g_edge.rgb;
	float far = exp(-dist * dist * 0.000003);
	vec3 c;
	float mouth = 100.0;                                // metres from the open mouth of a tunnel
	if (roof.x > 0.0) {
		float s = sl.x / stretch, a = abs(sl.y), h = roof_height(roof, hw, s, sl.y);
		float q = pow(a / roof.y, 3.2) + pow(max(h, 0.0) / roof.z, 3.2) - 1.0;      // 0 along the edge of the mouth, below 0 in the opening
		if (skirt.x < 0.5 && q < -0.025) discard;       // a little too far in, so no gap shows beside the inside wall
		if (skirt.x > 0.5 && a < roof.y) discard;          // the ends are open
		mouth = max(q, 0.0) / max(length(vec2(dFdx(q), dFdy(q))), 1e-5) * length(vec2(dFdx(sl.y), dFdy(sl.y)));
	}
	if (skirt.x > 0.5) {
		// The sides: a bright rim that sinks into the dark.
		float px = fwidth(skirt.y) + 1e-4;
		c = g_face.rgb * 0.8 + glow * (exp(-skirt.y * 1.4) * 0.30 + rim(skirt.y, 0.10, px) * 1.2) * mix(0.12, 1.0, smoothstep(6.0, 45.0, dist));
		c += g_line.rgb * grid(skirt.y / CELL, 0.03, px * 2.0 / CELL) * 0.30 * exp(-skirt.y * 0.14);
		c = mix(c, sky_soft(V) * 0.4, smoothstep(THICK * 0.45, THICK, skirt.y) * 0.8);
	} else {
		float under = step(0.0, dot(N, V));
		N = mix(N, -N, under);
		vec2 px = vec2(length(vec2(dFdx(sl.x), dFdy(sl.x))), length(vec2(dFdx(sl.y), dFdy(sl.y)))) + 1e-4;
		float side = hw - abs(sl.y), tip = len - sl.x;
		float fres = 1.0 - abs(dot(N, V));
		fres *= fres * fres;
		c = g_face.rgb * 0.95 + sky_soft(reflect(V, N)) * (0.05 + 0.42 * fres);
		// Squares, with light that runs ahead of the ball.
		float line = max(grid(sl.x / CELL, 0.034, px.x * 2.0 / CELL), grid((sl.y + hw) / CELL, 0.034, px.y * 2.0 / CELL));
		float run = fract((sl.x - g_time * 70.0) / 110.0 + ramp.w * 7.0);
		run = exp((run - 1.0) * 9.0) * smoothstep(1.0, 0.985, run) * (0.4 + g_heat * 0.25);
		c += g_line.rgb * line * (0.55 + run * 2.0) * (0.35 + 0.65 * far);
		float edge = max(rim(side, 0.2, px.y), max(rim(tip, 0.24, px.x), max(rim(sl.x, 0.16, px.x), rim(mouth, 0.13, px.y))));
		float close = mix(0.55, 1.0, smoothstep(6.0, 50.0, dist));
		c += glow * edge * (1.5 + run * 2.0) * (0.3 + 0.7 * far) * close;
		c += glow * (exp(-side * 0.8) * 0.10 + exp(-tip * 0.5) * 0.10) * close;
		if (strip) {
			float x = (sl.x + abs(sl.y) * 0.7 - g_time * 60.0) / 9.0;
			float a = fract(x), w = max(px.x, px.y) / 9.0 * 2.0;
			float arrow = smoothstep(0.0, w + 0.02, a) * (1.0 - smoothstep(0.24, 0.26 + w, a));
			arrow = mix(arrow, 0.24, clamp(w * 2.0 - 0.4, 0.0, 1.0)) * smoothstep(1.0, 2.5, side);
			c += mix(g_edge.rgb, vec3(1.0), 0.25) * arrow * 0.75;
		}
		// The ball lights the squares around it and shades the spot it stands on.
		vec3 b = wp - g_ball;
		float bd = dot(b, b);
		c *= 1.0 - 0.75 * exp(-dot(b.xz, b.xz) * 0.9) * exp(-abs(b.y) * 0.25);
		c += vec3(0.03, 0.45, 0.95) * 0.20 / pow(1.0 + bd * 0.16, 1.7) * (1.0 + 7.0 * line);
		// Rings of light run out from every landing.
		float age = g_time - g_land_time;
		if (age < 1.2) {
			float d = distance(wp, g_land_pos), front = 1.5 + 130.0 * age - 32.0 * age * age;
			float w = 0.07 + age * 0.09 + max(px.x, px.y);
			float ring = exp(-pow((d - front) / w, 2.0));
			float trail = exp(-max(front - d, 0.0) * 0.12) * step(d, front);
			c += (mix(g_edge.rgb, vec3(1.0), 0.15) * ring + g_line.rgb * line * trail * 3.0 + glow * edge * trail * 2.0) * exp(-age * 2.8) * g_land_quality * g_land_quality;
		}
	}
	float f = 1.0 - exp(-pow(dist * g_haze, 1.4));
	ALBEDO = clamp(mix(c, sky(V), f), 0.0, 12.0);
}
