shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never;

// Procedural stars drawn on the inside of a huge sphere, so the project needs no
// sky texture at all (which keeps the web export free of imported assets).

uniform vec3 star_color : source_color = vec3(0.72, 0.82, 1.0);
uniform float star_density = 0.992;
uniform float star_scale = 130.0;
uniform float glow = 0.035;

varying vec3 world_offset;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	world_offset = VERTEX;
}

void fragment() {
	vec3 dir = normalize(world_offset);
	vec3 cell = floor(dir * star_scale);
	float h = hash31(cell);
	float star = smoothstep(star_density, 1.0, h);
	// A little per-star brightness variance.
	float brightness = 0.6 + 0.9 * hash31(cell + vec3(17.0, 5.0, 23.0));
	ALBEDO = star_color * (star * brightness + glow);
}
