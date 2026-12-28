// The same formula as core/ramp.gd. Use with `render_mode skip_vertex_transform, cull_disabled;`
// The mesh is a unit grid: VERTEX.x = -1..1 across, VERTEX.z = 0..1 along.
const float ROUND = 3.0;

struct RampP { float heading, curv, len, g0, g1, hw, k, bank, hue; vec3 o; };

RampP ramp_params(mat4 m) {
	return RampP(m[0].x, m[0].y, m[0].z, m[1].x, m[1].y, m[1].z, m[2].x, m[2].y, m[2].z, m[3].xyz);
}

float ramp_profile(RampP p, float lat) {
	return (p.k >= 0.0 ? p.k * lat * lat : p.k * (sqrt(lat * lat + ROUND * ROUND) - ROUND)) + p.bank * lat;
}

// Returns the world position, and writes the world normal, for s metres along and lat metres across.
vec3 ramp_point(RampP p, float s, float lat, out vec3 n) {
	vec3 f0 = vec3(sin(p.heading), 0.0, -cos(p.heading));
	vec3 r0 = vec3(cos(p.heading), 0.0, sin(p.heading));
	float th = p.curv * s, R = 1.0 / p.curv;
	// 2 sin^2(th/2) keeps nearly straight ramps exact in 32-bit.
	float sh = sin(th * 0.5);
	vec3 pos = p.o + f0 * ((R - lat) * sin(th)) + r0 * (R * 2.0 * sh * sh + lat * cos(th));
	pos.y += -(p.g0 * s + 0.5 * (p.g1 - p.g0) * s * s / p.len) + ramp_profile(p, lat);
	vec3 f = f0 * cos(th) + r0 * sin(th), r = r0 * cos(th) - f0 * sin(th);
	float ds = -(p.g0 + (p.g1 - p.g0) * s / p.len) / max(0.2, 1.0 - p.curv * lat);
	float dl = p.bank + (p.k >= 0.0 ? 2.0 * p.k * lat : p.k * lat / sqrt(lat * lat + ROUND * ROUND));
	n = normalize(vec3(0.0, 1.0, 0.0) - f * ds - r * dl);
	return pos;
}
