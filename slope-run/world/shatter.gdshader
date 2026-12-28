shader_type spatial;
// One instance is one broken pane: about 150 shards and a flash, all moved here from the start time.
// col0 = (right.x, right.z, start time), col1 = (lat0, lat1, height), col2 = (k, bank, seed), origin = gate centre.
// COLOR = (velocity of the ball, lat of the hit), CUSTOM = (height of the hit, share of the shards, 0, 0).
render_mode unshaded, cull_disabled, skip_vertex_transform, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;
const vec4 g_alt = vec4(0.0, 0.40, 1.0, 1.0);
const vec4 g_edge = vec4(0.10, 0.66, 1.0, 1.0);
uniform float now = 0.0;
const float LIFE = 1.9;
varying vec3 nrm;
varying vec2 rim;             // x = 0 centre .. 1 rim, y = flash flag
varying flat vec3 shade;      // tint, fade, glint seed

float h1(float n) { return fract(sin(n * 127.1) * 43758.5453); }
float prof(float k, float bank, float l) {
	return (k >= 0.0 ? k * l * l : k * (sqrt(l * l + 9.0) - 3.0)) + bank * l;
}
vec3 spin(vec3 p, vec3 ax, float an) {
	float c = cos(an), s = sin(an);
	return p * c + cross(ax, p) * s + ax * dot(ax, p) * (1.0 - c);
}
void vertex() {
	vec3 a = MODEL_MATRIX[0].xyz, b = MODEL_MATRIX[1].xyz, c = MODEL_MATRIX[2].xyz, o = MODEL_MATRIX[3].xyz;
	vec3 rt = vec3(a.x, 0.0, a.y), V = COLOR.rgb;
	float t = now - a.z, hit_l = COLOR.a, hit_h = INSTANCE_CUSTOM.x;
	float r = UV2.x, sd = h1(r * 91.7 + c.z);
	rim = vec2(UV2.y, 0.0);
	vec3 w; nrm = vec3(0.0, 1.0, 0.0); shade = vec3(0.0);
	bool dead = t < 0.0 || t > LIFE;
	vec3 hit = o + rt * hit_l + vec3(0.0, prof(c.x, c.y, hit_l) + hit_h, 0.0);
	if (UV2.y < -0.5) {                       // the flash, a quad that faces the camera and flies with the ball
		rim = vec2(0.0, 1.0);
		shade = vec3(0.0, exp(-t * 19.0), 0.0);
		vec3 q = (VIEW_MATRIX * vec4(hit + V * t * 0.96, 1.0)).xyz;
		q.xy += VERTEX.xy * (5.0 + 26.0 * t);
		q *= 0.2;                               // same picture, but in front of the ramp, so the ramp does not cut it
		VERTEX = (dead || t > 0.4) ? vec3(0.0, 0.0, 1e6) : q;
		nrm = vec3(UV * 2.0 - 1.0, 0.0);
	} else {
		float pull = h1(r * 17.3 + 4.0);
		float lat = mix(b.x, b.y, UV.x), h = UV.y * b.z;
		lat = mix(lat, clamp(hit_l, b.x, b.y), pull * pull * 0.75);
		vec2 away = vec2(lat - hit_l, h - hit_h);
		float d = length(away);
		float tt = max(t - d / 110.0, 0.0);
		float near = exp(-d * 0.10);
		float r2 = h1(r * 53.1 + c.z), r3 = h1(r * 211.9 + c.z * 3.0);
		vec3 vel = V * mix(0.42, 1.0, near) * (0.84 + 0.30 * r2);
		vel += (rt * away.x + vec3(0.0, away.y, 0.0)) / max(d, 0.4) * (3.0 + 13.0 * r3 * near + 3.0 * r2);
		vel.y += 3.0 + 9.0 * r3;
		float run = (1.0 - exp(-0.35 * tt)) / 0.35;
		w = o + rt * lat + vec3(0.0, prof(c.x, c.y, lat) + h, 0.0) + vel * run + vec3(0.0, -11.0 * tt * tt, 0.0);
		float size = mix(0.16, 0.85, r2 * r2) * mix(0.75, 1.5, smoothstep(0.0, 9.0, d));
		size *= min(1.0, 0.35 + (b.y - b.x) * 0.16);
		size *= 1.0 - smoothstep(LIFE * 0.55, LIFE, t);
		vec3 ax = normalize(vec3(h1(r * 7.7) - 0.5, h1(r * 3.1) - 0.5, h1(r * 9.9) - 0.5) + 0.001);
		float an = tt * (5.0 + 17.0 * r3);
		w += spin((rt * VERTEX.x + vec3(0.0, VERTEX.y, 0.0)) * size, ax, an);
		nrm = spin(vec3(a.y, 0.0, -a.x), ax, an);
		if (dead || sd > INSTANCE_CUSTOM.y) VERTEX = vec3(0.0, 0.0, 1e6);
		else VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
		shade = vec3(h1(r * 31.0), 1.0 - smoothstep(LIFE * 0.6, LIFE, t), exp(-tt * 3.0));
	}
	NORMAL = mat3(VIEW_MATRIX) * nrm;
}
void fragment() {
	if (rim.y > 0.5) {
		float d = length(nrm.xy);
		float core = exp(-d * d * 24.0), ring = exp(-abs(d - 0.62) * 18.0) * 0.12;
		float ray = pow(max(0.0, 1.0 - d), 3.0) * 0.45;
		float i = (core + ring + ray) * shade.y * step(d, 1.0) * smoothstep(1.0, 0.8, d);
		ALBEDO = mix(g_alt.rgb, vec3(1.0), clamp(core * 1.4, 0.0, 1.0)) * 2.4;
		ALPHA = clamp(i * 0.65, 0.0, 0.36);
	} else {
		vec3 n = normalize(nrm), v = normalize(mat3(INV_VIEW_MATRIX) * VERTEX);
		vec3 rf = reflect(v, n);
		float gl = pow(abs(dot(rf, normalize(vec3(0.3, 0.85, 0.42)))), 22.0) + pow(abs(dot(rf, normalize(vec3(-0.7, 0.2, -0.6)))), 30.0) * 0.7;
		float e = smoothstep(0.62, 0.98, rim.x);
		vec3 tint = mix(g_alt.rgb, mix(g_edge.rgb, vec3(1.0), 0.3), step(0.62, shade.x));
		vec3 col = tint * (0.55 + e * 1.7 + shade.z * 1.1) + vec3(1.0) * gl * 4.0;
		float a = clamp(0.20 + e * 0.6 + gl + shade.z * 0.22, 0.0, 1.0);
		ALBEDO = col;
		ALPHA = a * shade.y * smoothstep(1.5, 5.0, -VERTEX.z);
	}
}
