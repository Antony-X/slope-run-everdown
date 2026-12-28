shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A thin glowing ring. It lies exactly on a ramp (same formula as the ramp itself) or floats flat in the air.
// Lines are measured in pixels at a distance, so a ring stays crisp and equally thin all the way round.
#include "res://world/ramp_shape.gdshaderinc"
global uniform vec4 g_edge : source_color;
global uniform vec4 g_alt : source_color;

uniform bool on_ramp = true;
uniform vec4 ra;                 // heading, curvature, length, half width
uniform vec4 rb;                 // g0, g1, k, bank
uniform vec3 origin;             // ramp origin, or the centre of an air ring
uniform vec3 facing = vec3(0.0, 1.0, 0.0);
uniform vec2 at;                 // s, lat of the centre
uniform float radius = 2.0;
uniform float width = 0.08;      // half the thickness of the line, metres
uniform float alpha = 0.0;
uniform float alt = 0.0;         // 0 main colour, 1 second colour
uniform float white = 0.35;
uniform float glow = 0.16;
uniform float dark = 0.0;        // a shadow beside the line, so it reads on bright glass
uniform float ticks = 0.0;       // length of four marks that point outward, metres
uniform vec4 ground = vec4(0.0, 1.0, 0.0, -100.0); // air rings dissolve into the ramp below: its normal and height at the ball
uniform float thin = 1.0;        // least half thickness in pixels

varying vec2 where;
varying float above;            // metres over the ramp
varying vec2 polar;              // turns 0..1, metres from the line

void vertex() {
	float a = UV.x * TAU, across = VERTEX.z * 0.5 + 0.5; // 0..1
	where = vec2(0.0);
	above = 0.0;
	vec2 c = vec2(cos(a), sin(a));
	vec3 centre, w, n;
	RampP p = RampP(ra.x, ra.y, ra.z, rb.x, rb.y, ra.w, rb.z, rb.w, 0.0, origin);
	if (on_ramp) centre = ramp_point(p, at.x + c.x * radius, at.y + c.y * radius, n);
	else centre = origin;
	float dist = distance(CAMERA_POSITION_WORLD, centre);
	float pad = max(width * 4.0, dist * (on_ramp ? 0.03 : 0.012));
	float off = mix(-min(pad, radius), pad + ticks, across);
	float r = radius + off;
	if (on_ramp) {
		where = at + c * r;
		w = ramp_point(p, where.x, where.y, n) + n * 0.12;
	} else {
		vec3 t = normalize(cross(facing, abs(facing.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
		w = origin + (t * c.x + cross(facing, t) * c.y) * r;
		above = dot(w - origin, ground.xyz) - ground.w;
	}
	VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz;
	if (on_ramp) VERTEX *= 1.0 - 0.15 / max(1.0, -VERTEX.z) - 0.002; // always just above the drawn surface
	polar = vec2(UV.x, off);
}

void fragment() {
	float r = polar.y, d = abs(r);
	float px = length(vec2(dFdx(r), dFdy(r))) + 1e-5;
	float fine = px * thin * VIEWPORT_SIZE.y / 1080.0; // the same thickness at every resolution
	float w = clamp(width, max(fine, px * 0.7), max(fine, px * 0.7) * 1.7); // and never fat close to the camera
	float line = 1.0 - smoothstep(w - px * 0.6, w + px * 0.6, d);
	float near = d - w;
	if (ticks > 0.0) {
		float q = (fract(polar.x * 4.0 + 0.5) - 0.5) * 0.25 * TAU * (radius + r); // metres beside the nearest mark
		float qx = length(vec2(dFdx(q), dFdy(q))) + 1e-5;
		if (qx > radius) qx = px;                  // the seam between two marks
		float qw = w / px * qx * 1.2;
		float mark = (1.0 - smoothstep(qw - qx * 0.6, qw + qx * 0.6, abs(q))) * step(0.0, r) * (1.0 - smoothstep(ticks - px, ticks, r));
		line = max(line, mark);
		near = min(near, max(abs(q) - qw, max(-r, r - ticks)));
	}
	float reach = max(w * 2.5, px * 3.0);
	float soft = 1.0 - clamp(near / reach, 0.0, 1.0);
	soft *= soft;
	float cut = 1.0;
	if (!on_ramp) cut = smoothstep(0.1, 2.6, above);
	else {
		vec2 m = vec2(min(where.x, ra.z - where.x), ra.w - abs(where.y));
		cut = smoothstep(0.0, 1.6, min(m.x, m.y));
	}
	vec3 col = mix(mix(g_edge.rgb, g_alt.rgb, alt), vec3(1.0), white * line);
	ALBEDO = col * (line + soft * glow) * cut * alpha;
	ALPHA = clamp(max(soft * 0.55, line * 0.8) * dark * cut * alpha, 0.0, 1.0);
}
