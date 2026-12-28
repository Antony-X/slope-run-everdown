shader_type spatial;
// A soft light around each rival, never smaller than a few pixels so they stay readable far away.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
varying flat vec3 tint;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - c;
	float dist = length(to_cam);
	float size = max(2.7, dist * 0.022) * INSTANCE_CUSTOM.x;
	vec3 w = c + to_cam / max(dist, 0.01) * 1.2;
	w += (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.0);
	tint = COLOR.rgb * smoothstep(5.0, 16.0, dist);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float g = max(0.0, 1.0 - r);
	ALBEDO = tint * (g * g * g * 1.1);
}
