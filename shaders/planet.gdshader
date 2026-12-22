shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Stylised planet surface: latitude/longitude grid that fades with distance.
// The grid is what makes running around the sphere readable - without surface
// detail a plain sphere looks completely static while you move.

uniform vec3 deep_color : source_color = vec3(0.035, 0.07, 0.13);
uniform vec3 shallow_color : source_color = vec3(0.07, 0.24, 0.29);
uniform vec3 line_color : source_color = vec3(0.35, 0.92, 0.95);
uniform float grid_columns = 36.0;
uniform float grid_rows = 18.0;
uniform float line_strength = 0.8;
uniform float rim_strength = 0.35;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	vec2 grid_uv = vec2(UV.x * grid_columns, UV.y * grid_rows);
	// Screen-space derivatives keep the lines roughly one pixel wide, which also
	// stops them from aliasing into mush near the horizon.
	vec2 width = max(fwidth(grid_uv), vec2(0.0001));
	vec2 cell = abs(fract(grid_uv - 0.5) - 0.5) / width;
	float line = 1.0 - clamp(min(cell.x, cell.y), 0.0, 1.0);

	// Fade the grid out where it would get noisy (viewed edge-on).
	float horizon_fade = clamp(1.0 - width.x * 0.35, 0.0, 1.0);

	vec3 base = mix(deep_color, shallow_color, smoothstep(-0.85, 0.9, local_dir.y));
	vec3 grid_color = line_color * line * line_strength * horizon_fade;

	ALBEDO = mix(base, line_color, line * line_strength * horizon_fade * 0.35);
	ROUGHNESS = 0.85;
	METALLIC = 0.1;
	EMISSION = grid_color * 0.55;

	// Soft rim so the planet's silhouette reads against the void.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION += line_color * rim * rim_strength;
}
