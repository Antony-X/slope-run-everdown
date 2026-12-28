shader_type spatial;
// Every ramp: dark glass with thin lines, bright edges and light that runs with the ball. One unshaded pass.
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
global uniform float g_speed;
global uniform float g_land_time;
global uniform float g_land_quality;
global uniform vec3 g_ball;
global uniform vec3 g_land_pos;

const float CELL = 4.0;                 // metres between lines
const float UNROLL = 0.55;              // seconds a catch ramp takes to unroll

global uniform vec3 g_target;           // where the ramp starts that the ball is about to land on
global uniform float g_target_on;       // 0..1, fades in
varying flat float chosen;
varying vec2 sl;                        // metres along, metres across
varying vec3 wp;
varying vec3 wn;
varying vec3 along;                     // direction of rolling
varying flat vec4 ramp;                 // length, half width, hue, kind
varying flat vec2 life;                 // age in seconds, random number per ramp

// --- The sky as a function of direction. Kept identical in world/ramp.gdshader and sky/sky.gdshader, so far ramps melt into it.
// The alpha of the colours carries the region's character: g_up.a stars, g_mid.a sun, g_down.a clouds, g_face.a aurora.
const vec3 SUN = vec3(-0.327, 0.150, -0.933);

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float clouds(vec2 p) {
	float n = vnoise(p) * 0.55;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.1 + 3.7;
	n += vnoise(p) * 0.3;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.2 + 1.3;
	n += vnoise(p) * 0.15;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.3 + 5.1;
	return n + (vnoise(p) - 0.5) * 0.09;
}

// Gradient, sun and the light in the abyss. Cheap, used for reflections.
vec3 sky_soft(vec3 d) {
	float y = d.y;
	vec3 c = y > 0.0 ? mix(g_mid.rgb, g_up.rgb, pow(smoothstep(0.0, 0.75, y), 0.7)) : mix(g_mid.rgb, g_down.rgb, pow(smoothstep(0.0, 0.8, -y), 0.8));
	float s = max(dot(d, SUN), 0.0);
	float s2 = s * s, s6 = s2 * s2 * s2;
	return c + g_edge.rgb * g_mid.a * (s6 * 0.30 + pow(s, 90.0) * 0.6);
}

// Everything except the stars and the sun's disc.
vec3 sky(vec3 d) {
	vec3 c = sky_soft(d);
	// Long soft rays around the sun, turning slowly.
	if (g_mid.a > 0.01) {
		vec2 a = vec2(dot(d, vec3(0.9437, 0.0, -0.3308)), dot(d, vec3(0.0496, 0.9887, 0.1415)));
		float r = length(a) + 1e-4, s = max(dot(d, SUN), 0.0);
		float ray = vnoise(a / r * 5.0 + g_time * 0.05) * vnoise(a / r * 11.0 - g_time * 0.07 + 9.0);
		c += g_edge.rgb * g_mid.a * ray * s * s * smoothstep(0.1, 0.35, r) * 0.42;
	}
	// Slow light drifting in the abyss, seen as a floor of cloud far below.
	float down = smoothstep(0.02, 0.45, -d.y);
	vec2 p = d.xz / (abs(d.y) + 0.35);
	float n = clouds(p * 3.2 + vec2(g_time * 0.018, -g_time * 0.011));
	c *= 1.0 + down * g_down.a * (n - 0.54) * 1.9;
	c += mix(g_edge.rgb * 0.4, g_alt.rgb, g_up.a * (1.0 - g_mid.a)) * down * g_down.a * 0.16 * smoothstep(0.52, 0.85, n);
	// Curtains of light.
	float up = smoothstep(0.03, 0.22, d.y) * (1.0 - smoothstep(0.42, 0.95, d.y));
	if (g_face.a * up > 0.001) {
		float w = vnoise(p * 1.1 + g_time * 0.03) * 2.4;
		float r = abs(sin(p.x * 1.7 + w + p.y * 0.6));
		float band = pow(1.0 - r, 3.0);
		float rays = 0.55 + 0.45 * vnoise(vec2((p.x * 1.7 + w) * 9.0, p.y * 1.5 + g_time * 0.12));
		c += mix(g_edge.rgb, g_alt.rgb, smoothstep(0.12, 0.6, d.y)) * band * rays * up * g_face.a;
	}
	return c;
}
// --- end of the shared sky

void vertex() {
	RampP p = ramp_params(MODEL_MATRIX);
	float kind = INSTANCE_CUSTOM.y;
	float s = VERTEX.z * p.len, lat = VERTEX.x * p.hw;
	life = vec2(g_time - INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.z);
	ramp = vec4(p.len, p.hw, p.hue, kind);
	vec3 n;
	if (kind > 1.5 && kind < 2.5 && life.x < UNROLL) {
		// A catch ramp unrolls like a carpet: what lies beyond the front is still curled up.
		float t = clamp(life.x / UNROLL, 0.0, 1.0);
		float front = p.len * (1.0 - (1.0 - t) * (1.0 - t));
		float rest = max(s - front, 0.0), r = 3.0 + 4.0 * (1.0 - t);
		wp = ramp_point(p, min(s, front), lat, n);
		float a = p.heading + p.curv * front;
		vec3 f = vec3(sin(a), 0.0, -cos(a));
		f = normalize(f - n * dot(f, n));
		wp += f * r * sin(rest / r) + n * r * (1.0 - cos(rest / r));
	} else {
		wp = ramp_point(p, s, lat, n);
	}
	sl = vec2(s, lat);
	chosen = g_target_on * step(distance(MODEL_MATRIX[3].xyz, g_target), 1.5);
	wn = n;
	float th = p.heading + p.curv * s;
	along = vec3(sin(th), 0.0, -cos(th));
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = mat3(VIEW_MATRIX) * n;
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
	float under = step(0.0, dot(N, V));
	N = mix(N, -N, under);
	vec2 px = vec2(length(vec2(dFdx(sl.x), dFdy(sl.x))), length(vec2(dFdx(sl.y), dFdy(sl.y)))) + 1e-4;
	float len = ramp.x, hw = ramp.y, kind = ramp.w;
	bool is_catch = kind > 1.5 && kind < 2.5, is_boost = kind > 2.5 && kind < 3.5;

	vec3 glow = ramp.z > 0.74 || is_catch || kind > 3.5 ? g_alt.rgb : g_edge.rgb;
	float side = hw - abs(sl.y);                          // metres to the long edges
	float tip = len - sl.x;                               // metres to the exit

	// Glass.
	float fres = 1.0 - abs(dot(N, V));
	fres *= fres * fres;
	vec3 c = g_face.rgb * (0.75 + 0.6 * max(dot(N, SUN), 0.0)) + sky_soft(reflect(V, N)) * (0.07 + 0.5 * fres) * (1.0 - 0.5 * g_mid.a);
	c = mix(c, c * 0.6 + g_down.rgb * 0.03, under);

	// Lines, with light running down them toward the exit.
	float line = max(grid(sl.x / CELL, 0.022, px.x * 2.0 / CELL), grid(sl.y / CELL, 0.022, px.y * 2.0 / CELL));
	float run = fract((sl.x - g_time * 55.0) / 90.0 + life.y * 7.0);
	run = exp((run - 1.0) * 9.0) * smoothstep(1.0, 0.985, run) * (0.5 + g_heat * 0.35) * (1.0 - under * 0.6);
	float far = exp(-dist * dist * 0.000004);    // detail quietens beyond about 400 m
	float quiet = (1.0 - 0.45 * under) * (1.0 + g_heat * 0.08);                     // you can only land on top, so undersides stay calm
	c += g_line.rgb * line * (0.42 + run * 2.2) * (0.35 + 0.65 * far) * quiet;

	// Small lights set deep in the glass. They slide under the surface as the view moves.
	if (dist < 160.0 && under < 0.5) {
		vec3 F = normalize(along - N * dot(along, N)), R = cross(F, N), T = refract(V, N, 0.7);
		vec2 q = (sl + vec2(dot(T, F), dot(T, R)) * (2.6 / max(-dot(T, N), 0.3))) / CELL;
		float w = max(length(vec2(dFdx(q.x), dFdy(q.x))), length(vec2(dFdx(q.y), dFdy(q.y)))) + 1e-4;
		float size = max(0.03, w), r = length(fract(q) - 0.5);
		float spark = hash2(floor(q) + life.y * 91.0);
		float dot_light = exp(-r * r / (size * size)) * 0.0009 / (size * size) + 0.10 * exp(-r * r * 40.0);
		c += mix(g_line.rgb, glow, spark) * dot_light * (0.05 + pow(spark, 4.0) * 1.2 + run * 2.5) * (1.0 - smoothstep(60.0, 160.0, dist)) * smoothstep(0.0, 2.0, side);
	}

	// Edges: the sides are thin, the exit is a little stronger.
	float edge = max(rim(side, 0.16, px.y), rim(tip, 0.28, px.x));
	edge = max(edge, rim(sl.x, 0.1, px.x) * 0.6);
	// The ramp you are about to land on stands out from all the others.
	// Close to the eye the light calms down, or the glow of a wide edge would flood the picture.
	float close = smoothstep(8.0, 70.0, dist);
	float lit = (1.0 + chosen * 1.6 * close) * mix(0.45, 1.0, close);
	c += glow * edge * (1.35 + run * 2.5) * mix(0.25 + 0.75 * far, 1.0, chosen) * quiet * lit;
	c += glow * (exp(-side * 0.55) * 0.10 + exp(-tip * 0.35) * 0.16) * (1.0 + run * 2.0) * quiet * lit;
	c += g_line.rgb * line * chosen * 0.7 * (1.0 - under) * close;

	// Arrows on catch and boost ramps.
	if (is_catch || is_boost) {
		float x = (sl.x - abs(sl.y) * -0.6 - g_time * (is_boost ? 40.0 : 18.0)) / 12.0;
		float a = fract(x), w = max(px.x, px.y) / 12.0 * 2.0;
		float arrow = smoothstep(0.0, w + 0.02, a) * (1.0 - smoothstep(0.14, 0.16 + w, a));
		arrow = mix(arrow, 0.15, clamp(w * 2.0 - 0.4, 0.0, 1.0)) * smoothstep(0.0, 3.0, side);
		arrow *= mix(is_boost ? 0.25 : 0.06, 1.0, smoothstep(12.0, 70.0, dist));      // a signal from afar, calm glass once you ride it
		float fresh = is_catch ? exp(-life.x * 2.4) : 0.0;
		c += glow * (0.02 + arrow * (0.16 + 0.6 * fresh) + 0.20 * fresh);
	}

	// The ball lights the ramp around it and shades the spot it stands on.
	vec3 b = wp - g_ball;
	float bd = dot(b, b);
	c *= 1.0 - 0.75 * exp(-dot(b.xz, b.xz) * 0.9) * exp(-abs(b.y) * 0.25);
	c += g_edge.rgb * 0.24 / pow(1.0 + bd * 0.16, 1.7) * (1.0 + 7.0 * line) * (0.75 + g_heat * 0.12);

	// Rings of light run out over the ramps from every landing, crisp and bright when it was clean.
	float age = g_time - g_land_time;
	if (age < 1.4) {
		float d = distance(wp, g_land_pos), front = 1.5 + 130.0 * age - 32.0 * age * age;
		float w = 0.07 + age * 0.09 + max(px.x, px.y);
		float ring = exp(-pow((d - front) / w, 2.0));
		float trail = exp(-max(front - d, 0.0) * 0.12) * step(d, front);
		float power = exp(-age * 2.6) * g_land_quality * g_land_quality;
		c += (mix(g_edge.rgb, vec3(1.0), 0.15) * ring * 1.1 + g_edge.rgb * trail * 0.02 + g_line.rgb * line * trail * 3.0 + glow * edge * trail * 2.0) * power;
	}

	// Distance melts everything into the sky behind it.
	float f = 1.0 - exp(-pow(dist * g_haze * (1.0 - 0.45 * chosen), 1.4));     // the air is clearer toward the landing ramp
	f = max(f, smoothstep(140.0, 250.0, to.y));           // ramps left behind above fade out before they are removed
	ALBEDO = clamp(mix(c, sky(V), f), 0.0, 12.0);
}
