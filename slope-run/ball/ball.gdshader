shader_type spatial;
// Dark glass and metal ball with glowing seams. The mesh never rotates: the pattern does (inv_rot), so squash and roll stay independent.
render_mode unshaded, cull_back;

global uniform vec4 g_up : source_color;
global uniform vec4 g_mid : source_color;
global uniform vec4 g_down : source_color;
global uniform vec4 g_face : source_color;
global uniform vec4 g_line : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;

uniform mat3 inv_rot;              // world -> ball
uniform vec3 spin_axis = vec3(1.0, 0.0, 0.0);
uniform float arc = 0.0;           // radians the seams sweep in one frame, already widened for blur
uniform float load = 0.0;
uniform float heat = 0.0;          // 0..5
uniform float flash = 0.0;
uniform float gtime = 0.0;
uniform vec3 ground_n = vec3(0.0, 1.0, 0.0);
uniform float ground_h = 1.0;      // centre height above the ramp
uniform float ground_on = 1.0;     // 0 = nothing below
uniform vec3 travel = vec3(0.0, 0.0, -1.0);

const vec3 CYAN = vec3(0.0, 0.40, 1.0);
const int TAPS = 18;

varying vec3 v_q;
varying vec3 v_n;
varying vec3 v_w;

void vertex() {
	v_q = VERTEX;
	v_n = MODEL_NORMAL_MATRIX * NORMAL;
	v_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec3 turn(vec3 p, vec3 a, float t) {
	float c = cos(t);
	return p * c + cross(a, p) * sin(t) + a * dot(a, p) * (1.0 - c);
}

// Twelve plates. Returns distance to the nearest seam, distance to the plate centre, and across = direction over the seam.
vec2 plates(vec3 p, out vec3 across, out vec3 centre) {
	const float A = 0.525731;
	const float B = 0.850651;
	vec3 s = vec3(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0, p.z < 0.0 ? -1.0 : 1.0);
	vec3 q = p * s;
	vec3 f[6] = vec3[6](vec3(0.0, A, B), vec3(A, B, 0.0), vec3(B, 0.0, A), vec3(0.0, -A, B), vec3(-A, B, 0.0), vec3(B, 0.0, -A));
	float d1 = -2.0;
	float d2 = -2.0;
	vec3 c1 = f[0];
	vec3 c2 = f[1];
	for (int i = 0; i < 6; i++) {
		float d = dot(q, f[i]);
		if (d > d1) { d2 = d1; c2 = c1; d1 = d; c1 = f[i]; }
		else if (d > d2) { d2 = d; c2 = f[i]; }
	}
	vec3 e = c1 - c2;
	across = e / length(e) * s;
	centre = c1 * s;
	return vec2((d1 - d2) / length(e), acos(min(d1, 1.0)));
}

float line(float d, float w, float aa) { return 1.0 - smoothstep(w - aa, w + aa, d); }

// Light of the pattern at one point of the ball: seams, plus an iris on two opposite plates so the roll always reads.
vec2 light_at(vec3 p, float w, float aa) {
	vec3 x;
	vec3 c;
	vec2 d = plates(p, x, c);
	float seam = line(d.x, w, aa);
	float halo = exp(-d.x * 15.0);
	float pole = step(0.99, abs(dot(c, vec3(0.0, 0.525731, 0.850651))));
	float ring = line(abs(d.y - 0.27), w * 0.8, aa) * pole;
	return vec2(max(seam, ring), halo + pole * exp(-abs(d.y - 0.27) * 16.0) * 0.8);
}

vec3 sky(vec3 d) {
	return d.y > 0.0 ? mix(g_mid.rgb, g_up.rgb, pow(d.y, 0.6)) : mix(g_mid.rgb, g_down.rgb, pow(-d.y, 0.6));
}

void fragment() {
	vec3 q = normalize(v_q);
	vec3 n = normalize(v_n);
	vec3 view = normalize(CAMERA_POSITION_WORLD - v_w);
	float px = fwidth(dot(q, view)) + length(fwidth(q));

	// Seam light, swept over the arc of this frame.
	vec3 p0 = inv_rot * q;
	vec3 axis = inv_rot * spin_axis;
	vec3 rd = refract(-view, n, 1.0 / 1.35);
	float b = dot(q, rd);
	float aa = clamp(px * 0.7, 0.006, 0.05) + arc / float(TAPS) * 0.55;
	float w = 0.036;
	vec3 glow = vec3(0.0); // x crisp, y halo, z deep walls
	// Points on two shells under the glass: gives the seams real depth.
	float t1 = -b - sqrt(max(b * b - (1.0 - 0.88 * 0.88), 0.0));
	float t2 = -b - sqrt(max(b * b - (1.0 - 0.74 * 0.74), 0.0));
	vec3 p1 = inv_rot * normalize(q + rd * t1);
	vec3 p2 = inv_rot * normalize(q + rd * t2);
	int taps = arc < 0.01 ? 1 : TAPS;
	// The shutter opens and closes softly, so a streak has no hard ends.
	float sum = 0.0;
	float sum_deep = 0.0;
	for (int i = 0; i < taps; i++) {
		float k = taps == 1 ? 0.0 : (float(i) + 0.5) / float(TAPS) * 2.0 - 1.0;
		float a = k * 0.5 * arc;
		float open = 1.0 - k * k * 0.92;
		glow.xy += light_at(turn(p0, axis, a), w, aa) * open;
		sum += open;
		if ((i & 1) == 0) {
			glow.z += light_at(turn(p1, axis, a), w * 0.8, aa + 0.02).x * 0.7 * open;
			glow.z += light_at(turn(p2, axis, a), w * 0.7, aa + 0.035).x * 0.4 * open;
			sum_deep += open;
		}
	}
	glow.xy /= sum;
	glow.z /= sum_deep;
	// Smeared light is spread thin: give some of it back so fast bands still burn.
	float smear = smoothstep(0.03, 0.5, arc);
	glow.x = pow(glow.x, 1.0 + smear * 0.7) * (1.0 + smear * 0.8);
	glow.y *= 1.0 - smear * 0.5;

	// Engraved plates: the surface dips toward each seam. Fades out when the seams are a blur.
	vec3 across;
	vec3 centre;
	vec2 pl = plates(p0, across, centre);
	float dip = exp(-pow(pl.x / 0.06, 2.0)) * (1.0 - smear);
	vec3 bump = transpose(inv_rot) * across;
	vec3 nb = normalize(n - (bump - n * dot(bump, n)) * dip * 0.55);
	float plate_tone = fract(dot(centre, vec3(3.17, 5.31, 7.77))) * (1.0 - smear) + 0.5 * smear;

	// Colours by heat: calm cyan, bright cyan, white-hot with sparks of the region's second colour.
	float h = clamp(heat / 5.0, 0.0, 1.0);
	vec3 seam_col = mix(CYAN, vec3(0.10, 0.66, 1.0), smoothstep(0.2, 0.8, h));
	seam_col = mix(seam_col, vec3(1.0, 0.96, 0.9), smoothstep(0.7, 1.0, h));
	// The colour sparks run along the seams, and turn into bands around the spin axis when the ball is a blur.
	float wave = mix(sin(dot(p0, vec3(3.1, 2.0, -2.6)) + gtime * 5.0), sin(dot(p0, axis) * 5.0 + 1.0) * 0.8, smear);
	seam_col = mix(seam_col, g_alt.rgb * 1.6, smoothstep(0.3, 0.9, wave) * smoothstep(0.3, 0.9, h) * 0.75);
	// Like a real light tube: only the middle turns white, the glow around it keeps its colour.
	vec3 halo_col = mix(CYAN, g_alt.rgb, smoothstep(0.3, 0.9, h) * 0.22);
	vec3 tube_col = mix(CYAN, g_alt.rgb, smoothstep(0.1, 0.9, wave) * smoothstep(0.3, 0.9, h));
	float power = (1.45 + h * 0.75) * (1.0 - load * 0.45) + flash * 0.35;

	// Inside: absorbing glass over a glowing core. Closest pass of the bent ray to the centre gives true parallax.
	vec3 near = q + rd * -b;
	float miss = length(near);
	// Layers, from the middle out: a small white-hot kernel, a coloured shell of plasma, a dim aura that leaves the glass dark.
	float live = clamp(load + h * 0.22, 0.0, 1.0);
	float kr = mix(0.10, 0.112, load);
	float kernel = exp(-pow(miss / kr, 2.0));
	vec3 pb = inv_rot * near;
	float fil = sin(dot(pb, vec3(17.0, 11.0, 5.0)) + gtime * 6.0) * sin(dot(pb, vec3(-7.0, 13.0, 15.0)) - gtime * 4.5);
	fil = mix(0.72 + 0.5 * fil, 0.8, smear);
	float shell = exp(-pow((miss - kr * 2.5) / 0.05, 2.0)) * fil;
	float aura = exp(-pow(miss / 0.34, 2.0));
	vec3 hot_col = mix(CYAN * 0.8 + 0.08, mix(vec3(0.25, 0.78, 1.0), g_alt.rgb * 1.2, smoothstep(0.4, 1.0, h) * 0.6), live);
	vec3 inside = halo_col * aura * (0.12 + 0.34 * load + 0.05 * h);
	inside += hot_col * shell * (0.10 + 0.48 * load * load + 0.12 * h);
	inside += mix(hot_col, vec3(1.0, 0.97, 0.92), live) * kernel * (0.25 + 2.3 * load * load + 0.7 * h);
	// A release runs through the glass as one ring of light, from the core to the rim.
	float wave_r = mix(0.74, 0.12, clamp(flash, 0.0, 1.0));
	inside += mix(hot_col, vec3(0.45, 0.85, 1.0), 0.5) * exp(-pow((miss - wave_r) / 0.05, 2.0)) * smoothstep(0.0, 0.5, flash) * 0.9;
	inside += vec3(1.0, 0.97, 0.92) * kernel * flash * 1.6;
	// The seams and their metal frames sit in front of the core and stay readable against it.
	float cover = mix(smoothstep(0.05, 0.15, pl.x), 1.0 - clamp(glow.x, 0.0, 1.0) * 0.8, smear);
	inside *= mix(0.12, 1.0, cover);
	inside += halo_col * glow.z * power * (0.20 - h * 0.08) * (1.0 - smear * 0.45);

	// Reflection: sky, and the ramp plane under the ball with the ball's own light on it.
	vec3 r = reflect(-view, nb);
	vec3 refl = sky(r);
	refl /= 1.0 + dot(refl, vec3(0.3, 0.6, 0.1)) * 2.6; // a bright sky must not turn the glass pale
	float down = -dot(r, ground_n);
	float t = (ground_h + dot(q, ground_n)) / max(down, 0.02);
	vec3 hit = q + r * t;
	vec3 flat_hit = hit - ground_n * dot(hit, ground_n);
	float spot = 1.0 / (1.0 + dot(flat_hit, flat_hit) * 0.55);
	vec3 side = normalize(cross(travel, ground_n));
	float lane = smoothstep(0.35, 0.0, abs(fract(dot(flat_hit, side) * 0.33 + 0.5) - 0.5) * 3.0) * exp(-t * 0.06);
	vec3 ramp_col = g_face.rgb * 1.6 + g_line.rgb * lane * 0.55 + halo_col * spot * (0.42 - h * 0.12 + load * 0.25 + flash * 0.25);
	refl = mix(refl, ramp_col, smoothstep(-0.02, 0.10, down) * ground_on);

	// Two studio lights live only in the reflection. The key is a long softbox hanging flat above the ball, turned with the
	// camera: the glass bends it into an arc, and it slides over the ball when the view tilts, leans or swings.
	vec3 key = normalize(vec3(0.0, 1.0, 0.0) - INV_VIEW_MATRIX[0].xyz * 0.45);
	vec3 bx = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z) + vec3(1e-4, 0.0, 0.0));
	vec3 bz = vec3(-bx.z, 0.0, bx.x);
	vec3 rk = reflect(-view, normalize(mix(n, nb, 0.3)));
	vec2 kp = vec2(dot(rk, bx), dot(rk, bz)) / max(rk.y, 0.08) - vec2(-0.22, -0.62);
	float kd = length(max(abs(kp) - vec2(0.75, 0.22), 0.0));
	float box = smoothstep(0.55, 0.0, kd) * smoothstep(0.08, 0.35, rk.y);
	box *= box * smoothstep(0.75, -0.75, kp.y) * (0.85 - 0.30 * clamp(kp.x, -1.0, 1.0)); // brightest at its far edge
	vec3 strip_dir = mat3(INV_VIEW_MATRIX) * normalize(vec3(0.9, -0.5, 0.45));
	float facing = dot(n, view);
	float strip = smoothstep(0.36, 0.42, facing) * smoothstep(0.52, 0.46, facing) * smoothstep(0.62, 0.86, dot(n, strip_dir));
	vec3 lights = vec3(0.72, 0.88, 1.0) * box * 0.62 + (g_edge.rgb * 0.7 + 0.3) * strip * 0.30;

	float ndv = clamp(dot(nb, view), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 5.0);
	float coat = 0.045 + 0.955 * fres;
	vec3 metal = mix(vec3(0.055, 0.065, 0.085), vec3(0.11, 0.125, 0.15), plate_tone);

	vec3 col = vec3(0.004, 0.007, 0.012) + inside * mix(0.55, 1.0, plate_tone);
	col += refl * metal * (1.6 + 1.2 * ndv);
	col += refl * coat * 0.9;
	// A polished metal frame holds each glass plate.
	float frame = smoothstep(0.045, 0.045 + aa, pl.x) * smoothstep(0.105 + aa, 0.105, pl.x) * (1.0 - smear);
	float brushed = 0.75 + 0.25 * dot(nb, key);
	col = mix(col, (refl * 0.55 + 0.012) * vec3(0.72, 0.84, 1.0) * brushed + halo_col * glow.y * 0.05, frame * 0.8);
	col += lights;
	// Bright rim, let down over the last two pixels so the outline stays smooth.
	float rr = sqrt(max(1.0 - facing * facing, 0.0));
	float inset = mix(0.45, 1.0, smoothstep(0.0, 2.0, (1.0 - rr) / max(px * 0.5, 1e-5)));
	col *= mix(0.35, 1.0, smoothstep(0.12, 0.5, facing)); // a dark band inside the rim cuts the ball out of any sky
	col += halo_col * pow(1.0 - clamp(facing, 0.0, 1.0), 4.0) * (0.75 + h * 0.15 + flash * 0.3) * inset;
	col *= 1.0 - dip * 0.6;
	// Darker where the ball meets the ramp.
	col *= mix(1.0, smoothstep(-1.05, -0.35, dot(q, ground_n)) * 0.75 + 0.25, ground_on * exp(-max(ground_h - 1.0, 0.0)));
	col += mix(tube_col, seam_col, smoothstep(0.2, 0.85, glow.x)) * glow.x * power + tube_col * glow.y * power * (0.085 - h * 0.035);
	col += vec3(1.0) * glow.x * glow.x * power * (0.02 + h * 0.16);
	ALBEDO = col;
}
