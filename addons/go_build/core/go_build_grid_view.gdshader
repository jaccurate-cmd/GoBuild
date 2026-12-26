// The lines of a world grid on any plane.  They are where a world coordinate is a multiple of
// the grid size, which on a slope is where snapping puts things too.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;

uniform vec3 color : source_color = vec3(0.35, 0.75, 1.0);
uniform vec3 center;
uniform vec3 plane_normal;
uniform float radius;
uniform float grid_size;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// A little towards the camera, so that the grid shows on the surface it lies on.
	if (PROJECTION_MATRIX[3][3] == 0.0) {
		VERTEX *= 0.998;
	} else {
		VERTEX.z += 0.01;
	}
}

float lines(float size) {
	vec3 cell = world / size;
	vec3 pixel = max(fwidth(cell), vec3(1e-6));
	vec3 line = 1.0 - min(abs(fract(cell - 0.5) - 0.5) / pixel, vec3(1.0));
	// Lines closer together than a few pixels would only be a haze.
	line *= 1.0 - smoothstep(vec3(0.1), vec3(0.3), pixel);
	// The coordinate that is the same on all of the plane has no lines.
	line *= step(abs(plane_normal), vec3(0.999));
	return max(line.x, max(line.y, line.z));
}

void fragment() {
	ALBEDO = color;
	// Every fourth line is stronger.  The largest two only matter from further away, where the
	// others are too close together to show.
	float strong = max(lines(grid_size * 4.0), max(lines(grid_size * 16.0), lines(grid_size * 64.0)));
	ALPHA = max(lines(grid_size) * 0.4, strong * 0.8)
			* (1.0 - smoothstep(0.4, 1.0, distance(world, center) / radius));
}
