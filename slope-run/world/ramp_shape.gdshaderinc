// The same formula as core/ramp.gd. The transform columns carry raw numbers, see world/track.gd.
struct RampP { float bend, pipe, len, g0, kick, hw, klen, bank, ease; vec3 o; };

RampP ramp_params(mat4 m) {
	return RampP(m[0].x, m[0].y, m[0].z, m[1].x, m[1].y, m[1].z, m[2].x, m[2].y, m[2].z, m[3].xyz);
}

float ss(float t) { t = clamp(t, 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
float ds(float t) { return t > 0.0 && t < 1.0 ? 6.0 * t * (1.0 - t) : 0.0; }

vec3 ramp_point(RampP p, float s, float lat, out vec3 n) {
	float len = max(p.len, 0.01), ease = max(p.ease, 0.01), klen = max(p.klen, 0.01);
	float e0 = ss(s / ease), e1 = ss((len - s) / ease), t = max(0.0, (s - len + klen) / klen);
	if (p.kick == 0.0) t = 0.0;
	float h = -p.g0 * s + p.bank * lat + p.pipe * lat * lat * e0 * e1 + p.kick * t * t;
	float hs = -p.g0 + p.pipe * lat * lat * (ds(s / ease) * e1 - e0 * ds((len - s) / ease)) / ease + 2.0 * p.kick * t / klen;
	float hl = p.bank + 2.0 * p.pipe * lat * e0 * e1;
	hs -= hl * p.bend * ds(s / len) / len;
	n = normalize(vec3(-hl, 1.0, hs));
	return p.o + vec3(p.bend * ss(s / len) + lat, h, -s);
}

// The roof of a tunnel: top height, half width inside, height inside, metres until it is complete.
float roof_height(vec4 roof, float hw, float s, float lat) {
	float u = lat / hw;
	return roof.x * (1.0 - 0.10 * u * u) * ss(s / roof.w);
}
float roof_inner(vec4 roof, float lat) {
	float u = abs(lat) / roof.y;
	return u < 1.0 ? roof.z * pow(1.0 - pow(u, 3.2), 0.3125) : 0.0;
}
