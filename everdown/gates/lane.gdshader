shader_type spatial;
// Arrows on the ramp that lead into a gap. One instance is one strip on the ramp's surface, same formula as core/ramp.gd.
// col0 = (heading, curvature, length), col1 = (g0, g1, half width), col2 = (k, bank, hue), origin = ramp origin.
// COLOR = (s of the gate, lat of the gap, half width of the strip, 0), CUSTOM = (birth time, pulse time, 0, 0).
render_mode unshaded, cull_disabled, skip_vertex_transform, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;
global uniform vec4 g_edge : source_color;
global uniform float g_haze;
uniform float now = 0.0;
const float RUN = 62.0;       // metres of arrows before the gate
varying vec2 q;               // metres before the gate, -1..1 across
varying flat vec3 st;         // half width, age, pulse
void vertex() {
	vec3 a = MODEL_MATRIX[0].xyz, b = MODEL_MATRIX[1].xyz, c = MODEL_MATRIX[2].xyz;
	float to_gate = VERTEX.z * RUN;
	float s = max(COLOR.r - to_gate, 0.5), lat = COLOR.g + VERTEX.x * COLOR.b;
	vec3 f0 = vec3(sin(a.x), 0.0, -cos(a.x)), r0 = vec3(cos(a.x), 0.0, sin(a.x));
	float th = a.y * s, R = 1.0 / a.y, sh = sin(th * 0.5);
	vec3 p = MODEL_MATRIX[3].xyz + f0 * ((R - lat) * sin(th)) + r0 * (R * 2.0 * sh * sh + lat * cos(th));
	p.y += -(b.x * s + 0.5 * (b.y - b.x) * s * s / a.z) + (c.x >= 0.0 ? c.x * lat * lat : c.x * (sqrt(lat * lat + 9.0) - 3.0)) + c.y * lat;
	p.y += 0.12;
	q = vec2(COLOR.r - s, VERTEX.x);
	st = vec3(COLOR.b, now - INSTANCE_CUSTOM.x, now - INSTANCE_CUSTOM.y);
	VERTEX = (VIEW_MATRIX * vec4(p, 1.0)).xyz * 0.997;
}
void fragment() {
	float dist = length(VERTEX);
	float x = (q.x - abs(q.y) * st.x * 0.8) / 9.0 + now * 1.6;      // arrows point and run towards the gate
	float cell = fract(x), px = fwidth(x) + 1e-4;
	float arrow = smoothstep(0.0, px * 1.5, cell) * (1.0 - smoothstep(0.26, 0.26 + px * 1.5, cell));
	arrow = mix(arrow, 0.26, smoothstep(0.35, 0.9, px));
	arrow *= 1.0 - smoothstep(0.86, 1.0, abs(q.y));
	float fade = smoothstep(62.0, 25.0, q.x) * smoothstep(0.0, 3.0, q.x);
	float pulse = st.z >= 0.0 ? exp(-st.z * 5.0) : 0.0;
	float a = arrow * fade * (0.55 + pulse) * clamp(st.y * 3.0, 0.0, 1.0);
	ALBEDO = mix(g_edge.rgb, vec3(1.0), 0.25) * (1.7 + pulse * 2.0);
	ALPHA = clamp(a, 0.0, 1.0) * smoothstep(480.0, 260.0, dist) * exp(-dist * g_haze * 0.8) * (1.0 - smoothstep(110.0, 220.0, (INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).y));
}
