shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Every thin glowing line and dot in the game. One quad per instance, placed only from INSTANCE_ID and a few uniforms,
// so the main thread never touches a particle.
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;

uniform int mode = 0;            // 0 burst, 1 wind, 2 grind sparks, 3 dots along the flight path
uniform float age = 0.0;         // seconds since the start (mode 2: running clock)
uniform float amount = 0.0;      // burst: number of sparks. others: 0..1
uniform vec3 cam_vel = vec3(0.0);
uniform vec3 pos = vec3(0.0);
uniform vec3 vel = vec3(0.0);    // the ball's velocity
uniform vec3 up = vec3(0.0, 1.0, 0.0);
uniform float seed = 0.0;
uniform vec2 carry = vec2(0.8, 0.4); // share of the ball's velocity a spark keeps: x + y * random
uniform vec3 kick = vec3(14.0, 10.0, 0.0); // m/s sideways, along up, metres of spread along the motion
uniform float life = 0.7;
uniform float size = 0.05;
uniform float drag = 1.2;
uniform float gravity = 14.0;
uniform float gain = 2.0;
uniform float alt = 0.2;         // share of sparks in the second colour
uniform vec3 scroll = vec3(0.0); // wind: true position of the render origin, wrapped at 128 m
uniform vec3 pts[64];            // dots: the predicted path
uniform float pts_n = 0.0;
uniform float pts_step = 2.0;  // path points between two dots
uniform float pts_from = 0.0;  // where the ball is on the path, in points

varying flat vec4 tint;
varying flat float aspect;
varying flat float taper;

vec4 rnd(uint i, uint s) {
	uvec4 v = uvec4(i, s, i ^ 0x9e3779b9u, i + s * 7919u) * 1664525u + 1013904223u;
	v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
	v ^= v >> 16u;
	v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
	return vec4(v >> 8u) / 16777216.0;
}

void vertex() {
	uint id = uint(INSTANCE_ID);
	vec3 a = vec3(0.0), b = vec3(0.0); // head and tail, world space
	float w = size, show = 0.0, px = 1.3;
	vec3 col = g_edge.rgb;
	if (mode == 1) {
		vec4 r = rnd(id, 3u);
		vec3 rel = mod(r.xyz * 128.0 - mod(scroll + CAMERA_POSITION_WORLD, 128.0) + 192.0, 128.0) - 64.0;
		a = CAMERA_POSITION_WORLD + rel + cam_vel * 0.045;
		b = a - cam_vel * 0.09;
		float d = length(rel);
		show = (1.0 - smoothstep(38.0, 62.0, d)) * smoothstep(9.0, 20.0, d) * clamp((amount - r.w) * 3.0, 0.0, 1.0) * 0.75;
		vec3 m = (VIEW_MATRIX * vec4(CAMERA_POSITION_WORLD + rel, 1.0)).xyz;
		vec3 go = mat3(VIEW_MATRIX) * cam_vel;
		vec2 at = m.xy / max(0.1, -m.z), to = go.xy / max(1.0, -go.z); // the point on screen that we fly toward
		// Clear around that point, where the ball and the next ramp are, and soft toward the edge of the screen.
		vec2 ndc = at * vec2(PROJECTION_MATRIX[0][0], PROJECTION_MATRIX[1][1]);
		show *= m.z < -1.0 && go.z < -1.0 ? smoothstep(0.24, 0.62, distance(at, to)) * (1.0 - smoothstep(0.5, 0.95, max(abs(ndc.x), abs(ndc.y)))) * smoothstep(0.4, 0.75, length((ndc - vec2(0.0, 0.5)) * vec2(1.0, 2.0))) : 0.0; // and off the messages
		w = 0.011; px = 0.95;
		col = mix(g_edge.rgb, vec3(1.0), 0.4);
	} else if (mode == 3) {
		float ahead = (float(id) + 1.0) * pts_step, i = pts_from + ahead; // fixed times ahead of the ball: steady on screen
		float last = pts_n - 1.0;
		if (i < last) {
			int k = int(i);
			a = mix(pts[k], pts[k + 1], fract(i));
			b = a;
			show = (1.0 - smoothstep(last - 2.0 * pts_step, last, i)) * smoothstep(0.0, 4.0 * pts_step, ahead);
			show *= amount * mix(1.4, 0.6, i / 64.0);
			w = 0.16; px = 2.5;
			col = mix(g_edge.rgb, vec3(1.0), 0.5);
		}
	} else {
		float t = age;
		uint s = uint(seed);
		if (mode == 2) {
			float phase = age / life + float(id) * 0.61803;
			s = uint(int(floor(phase))) + id * 31u;
			t = fract(phase) * life;
		}
		vec4 r = rnd(id, s), q = rnd(id + 4096u, s);
		float mine = life * (0.35 + 0.65 * r.x);
		float x = t / mine;
		bool on = mode == 2 ? q.w < amount : float(id) < amount;
		if (on && x < 1.0) {
			float sp = max(length(vel), 0.01);
			vec3 f = vel / sp, side = normalize(cross(f, up) + vec3(1e-5, 0.0, 0.0));
			vec3 n = cross(side, f);
			float ang = r.y * TAU, k = 1.0 - exp(-drag * t);
			vec3 v = vel * (carry.x + carry.y * r.z) + (side * cos(ang) + f * sin(ang) * 0.6) * kick.x * (0.25 + 0.75 * r.w) + n * kick.y * (0.1 + 0.9 * q.x);
			if (mode == 2) v -= vel; // moves with the ball, so sparks trail back from the contact point
			a = pos + f * kick.z * (q.y - 0.5) + side * (q.z - 0.5) * 0.5 + v * (k / drag);
			a.y -= 0.5 * gravity * t * t;
			vec3 now = v * (1.0 - k) - vec3(0.0, gravity * t, 0.0);
			vec3 seen = mode == 2 ? now + vel - cam_vel * 0.6 : now - cam_vel * 0.75;
			b = a - seen * min(t, 0.05);
			show = (1.0 - x) * (1.0 - x * x) * gain;
			w = size * (1.0 - 0.6 * x);
			col = r.x * 0.999 < alt ? g_alt.rgb * 1.3 : mix(g_edge.rgb, vec3(1.0), 0.75 * (1.0 - x));
		}
	}
	vec3 A = (VIEW_MATRIX * vec4(a, 1.0)).xyz, B = (VIEW_MATRIX * vec4(b, 1.0)).xyz;
	const float NEAR = 0.4;
	if (show < 0.004 || (A.z > -NEAR && B.z > -NEAR)) {
		VERTEX = vec3(0.0, 0.0, 10.0); // behind the camera: never drawn
		tint = vec4(0.0); aspect = 1.0; taper = 0.0;
	} else {
		if (A.z > -NEAR) A = mix(B, A, (-NEAR - B.z) / (A.z - B.z));
		if (B.z > -NEAR) B = mix(A, B, (-NEAR - A.z) / (B.z - A.z));
		vec2 sa = A.xy / -A.z, sb = B.xy / -B.z, d = sa - sb;
		float len = length(d);
		d = len > 1e-5 ? d / len : vec2(0.0, 1.0);
		vec3 P = UV.y < 0.5 ? A : B;
		float pixel = 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		pixel = abs(pixel);
		float ws = w / -P.z;                 // half width on screen
		float wide = clamp(ws, pixel * px, pixel * 3.6); // never thinner than a pixel, dimmer instead: no shimmer. never a fat blob
		show *= mix(1.0, min(1.0, ws / wide), 0.6);
		vec2 off = vec2(-d.y, d.x) * (UV.x - 0.5) * 2.0 * wide + d * (UV.y < 0.5 ? wide : -wide);
		P.xy += off * -P.z;
		VERTEX = P;
		tint = vec4(col, show);
		aspect = 1.0 + len / (2.0 * wide);
		taper = 0.75 * smoothstep(1.4, 3.0, wide / pixel); // a line one pixel wide only fades, a thinner tail would break into dashes
	}
}

void fragment() {
	// A line with round ends, bright at the head and thin at the tail.
	float along = UV.y * aspect * 2.0;                 // in half widths from the head
	float cap = max(0.0, 1.0 - along) + max(0.0, along - (aspect * 2.0 - 1.0));
	float across = abs(UV.x - 0.5) * 2.0;
	float stretched = clamp(aspect - 1.0, 0.0, 1.0);
	across /= mix(1.0, 1.0 - taper * UV.y, stretched);
	float body = 1.0 - smoothstep(0.35, 1.0, length(vec2(across, cap)));
	float fall = mode == 1 ? 4.0 * UV.y * (1.0 - UV.y) : mix(1.0, 1.0 - UV.y * 0.85, stretched); // wind has two soft ends
	ALBEDO = tint.rgb * tint.a * body * fall;
}
