shader_type spatial;
// Standing glass. One instance is one pane: a box bent to the ramp's cross profile.
// Raw parameters: col0 = (right.x, right.z, thickness), col1 = (lat0, lat1, height), col2 = (k, bank, seed), origin = gate centre.
// COLOR = (pulse time, birth time, 0, 0), CUSTOM = (left edge is a gap, right edge is a gap, 1 = pillar, 0).
render_mode unshaded, cull_disabled, skip_vertex_transform, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;
global uniform vec4 g_alt : source_color;
global uniform vec4 g_edge : source_color;
global uniform vec4 g_mid : source_color;
global uniform float g_haze;
uniform float now = 0.0;
uniform float far = 620.0;
varying vec3 box;             // lat, height, depth in metres
varying flat vec4 lim;        // lat0, lat1, height, half thickness
varying flat vec4 ev;         // pulse age, birth age, gap left, gap right
varying flat float pillar;

float prof(float k, float bank, float l) {
	return (k >= 0.0 ? k * l * l : k * (sqrt(l * l + 9.0) - 3.0)) + bank * l;
}
void vertex() {
	vec3 a = MODEL_MATRIX[0].xyz, b = MODEL_MATRIX[1].xyz, c = MODEL_MATRIX[2].xyz;
	vec3 rt = vec3(a.x, 0.0, a.y), f = vec3(a.y, 0.0, -a.x);
	float grow = 1.0 - pow(1.0 - clamp((now - COLOR.y) * 2.5, 0.0, 1.0), 3.0);
	float lat = mix(b.x, b.y, VERTEX.x + 0.5);
	float h = mix(-0.6, b.z * grow, VERTEX.y + 0.5);
	float z = VERTEX.z * a.z;
	vec3 wpos = MODEL_MATRIX[3].xyz + rt * lat + f * z + vec3(0.0, prof(c.x, c.y, lat) + h, 0.0);
	box = vec3(lat, h, z);
	pillar = INSTANCE_CUSTOM.z;
	lim = vec4(b.x, b.y, b.z * grow, a.z * 0.5);
	ev = vec4(now - COLOR.x, now - COLOR.y, INSTANCE_CUSTOM.xy);
	VERTEX = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	NORMAL = mat3(VIEW_MATRIX) * (rt * NORMAL.x + vec3(0.0, NORMAL.y, 0.0) + f * NORMAL.z);
}
void fragment() {
	float dist = length(VERTEX);
	float px = -VERTEX.z * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float dx = min(box.x - lim.x, lim.y - box.x), dy = min(max(box.y, 0.0), lim.z - box.y), dz = lim.w - abs(box.z);
	float mid = max(min(dx, dy), min(max(dx, dy), dz));   // middle of the three: distance to the nearest box edge
	float w = max(0.08, px * 1.1);
	float edge = 1.0 - smoothstep(w, w + px * 1.4, mid);
	float gd = min(ev.z > 0.5 ? box.x - lim.x : 1e3, ev.w > 0.5 ? lim.y - box.x : 1e3);
	float w2 = max(0.16, px * 1.8);
	float post = 1.0 - smoothstep(w2, w2 + px * 1.4, gd);
	post = mix(post, edge, pillar);
	float soft = exp(-gd * 0.9) * (1.0 - pillar);            // light that spills from the door posts into the glass
	float halo = exp(-mid * 2.2) * 0.22 + soft * 0.40;
	float pulse = ev.x >= 0.0 ? exp(-ev.x * 6.0) : 0.0;
	float wave = pulse * exp(-abs(gd - ev.x * 60.0) * 1.3);
	vec3 v = normalize(VERTEX);
	float fres = pow(1.0 - abs(dot(normalize(NORMAL), v)), 3.0);
	vec3 wv = mat3(INV_VIEW_MATRIX) * v;
	float band = box.x * 0.55 + box.y * 0.8 + (wv.x + wv.z) * 9.0;
	float streak = smoothstep(0.80, 1.0, sin(band)) * 0.10 + smoothstep(0.93, 1.0, sin(band * 0.37 + 1.3)) * 0.16;
	streak *= smoothstep(0.0, 1.0, box.y / lim.z + 0.2);
	float near = smoothstep(3.0, 20.0, dist);                 // glass that slides past the camera must not fill the screen
	float a_frame = edge * 0.95, a_post = post * mix(0.6, 1.0, near), a_body = 0.055 + (fres * 0.30 + streak) * mix(0.4, 1.0, near) + pillar * 0.16;
	halo *= mix(0.35, 1.0, near);
	float quiet = 1.0 - 0.94 * smoothstep(90.0, 270.0, dist);   // far walls are a faint outline, not bright dashes
	a_frame *= quiet;
	a_post *= quiet;
	soft *= quiet;
	vec3 white = vec3(1.0);
	vec3 col = mix(g_alt.rgb, white, 0.35) * a_body * 1.3
		+ g_alt.rgb * (a_frame * 2.6 + exp(-mid * 2.2) * 0.35)
		+ mix(g_edge.rgb, white, 0.45) * (a_post * 3.0 + soft * 0.45) * mix(0.45, 1.0, near);
	col += g_alt.rgb * a_frame * pulse * 2.0;
	col *= mix(0.62, 1.0, near);
	col += mix(g_edge.rgb, g_alt.rgb, 0.4) * wave * 0.6;
	float a = clamp(a_body + a_frame + a_post + halo + wave * 0.22, 0.0, 1.0);
	float vis = smoothstep(far, far * 0.62, dist) * clamp(ev.y * 3.0, 0.0, 1.0);
	float hz = exp(-dist * g_haze * 0.8);
	vis *= 1.0 - smoothstep(110.0, 220.0, (INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).y);     // gone before the ramp above fades
	ALBEDO = mix(g_mid.rgb, col / max(a, 0.001), hz);
	ALPHA = a * vis * smoothstep(0.6, 3.0, dist) * mix(0.35, 1.0, hz);
}
