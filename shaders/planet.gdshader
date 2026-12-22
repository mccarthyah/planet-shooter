shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Stylised planet surface.
//
// The relief is real geometry, so the material's job is to tell you what you are
// standing on:
//   * altitude chooses the biome - basins and lowlands, mossy plains, high plateaus,
//     snow on the flat tops;
//   * slope shows bare rock, because a mountainside should not be painted with the
//     same moss as the valley floor;
//   * layered procedural noise (three octaves of nested sines) mottles everything
//     so no two hillsides look alike, and a vein network glows faintly in the
//     lowlands;
//   * the latitude/longitude grid is kept as a light dusting, because on a plain
//     sphere with no surface detail you cannot tell you are moving.
//
// All of it is computed from the model-space direction rather than UVs, so there
// are no seams and nothing pinches at the poles. Fine detail fades out once a
// pixel spans enough surface to alias it.

uniform float base_radius = 30.0;
uniform float height_low = -4.0;
uniform float height_high = 10.0;

uniform vec3 basin_color : source_color = vec3(0.02, 0.05, 0.10);
uniform vec3 plain_color : source_color = vec3(0.06, 0.19, 0.24);
uniform vec3 moss_color : source_color = vec3(0.11, 0.31, 0.26);
uniform vec3 high_color : source_color = vec3(0.34, 0.53, 0.60);
uniform vec3 snow_color : source_color = vec3(0.74, 0.89, 0.96);
uniform vec3 rock_color : source_color = vec3(0.14, 0.12, 0.18);
uniform vec3 line_color : source_color = vec3(0.35, 0.92, 0.95);
uniform vec3 vein_color : source_color = vec3(0.25, 0.85, 0.95);

uniform float mottle_strength : hint_range(0.0, 1.0) = 0.4;
uniform float vein_strength : hint_range(0.0, 2.0) = 0.9;
uniform float grid_columns = 36.0;
uniform float grid_rows = 18.0;
uniform float line_strength : hint_range(0.0, 2.0) = 0.5;
uniform float rim_strength : hint_range(0.0, 2.0) = 0.3;

varying vec3 local_dir;
varying float elevation;
varying float flatness;

// Cheap organic noise: three nested sines crossing each other. No texture, no
// hashing, and no seams - it is a function of the direction on the sphere.
float organic(vec3 p) {
	float a = sin(p.x * 3.1 + sin(p.y * 2.3) * 1.7);
	float b = sin(p.y * 2.7 + sin(p.z * 1.9) * 1.9);
	float c = sin(p.z * 3.3 + sin(p.x * 2.1) * 1.5);
	return (a + b + c) / 3.0;
}

void vertex() {
	local_dir = normalize(VERTEX);
	elevation = length(VERTEX) - base_radius;
	// 1.0 on flat ground, lower on a slope: the surface normal versus the radial.
	flatness = clamp(dot(normalize(NORMAL), local_dir), 0.0, 1.0);
}

void fragment() {
	vec3 p = local_dir;
	float span = max(height_high - height_low, 0.001);
	float altitude = clamp((elevation - height_low) / span, 0.0, 1.0);

	// Three noise scales: landmass blobs, medium grain and fine speckle.
	float coarse = 0.5 + 0.5 * organic(p * 2.4);
	float medium = 0.5 + 0.5 * organic(p * 7.0 + 11.0);
	float fine = 0.5 + 0.5 * organic(p * 19.0 + 23.0);

	// Distance level of detail: drop the finest grain once a pixel covers a lot
	// of surface, otherwise the hills shimmer as the camera moves.
	float footprint = clamp(length(fwidth(p)) * 60.0, 0.0, 1.0);
	float detail = 1.0 - footprint;

	// --- biome by altitude ------------------------------------------------
	vec3 surface = mix(basin_color, plain_color, smoothstep(0.02, 0.30, altitude));
	float moss_mask = smoothstep(0.45, 0.72, coarse * 0.65 + medium * 0.35);
	moss_mask *= 1.0 - smoothstep(0.15, 0.55, altitude);
	surface = mix(surface, moss_color, moss_mask);
	surface = mix(surface, high_color, smoothstep(0.55, 0.88, altitude));
	float snow_mask = smoothstep(0.84, 1.0, altitude + coarse * 0.07);
	snow_mask *= smoothstep(0.78, 0.96, flatness);
	surface = mix(surface, snow_color, snow_mask);

	// --- mottling ---------------------------------------------------------
	float mottle = coarse * 0.6 + medium * 0.4;
	surface *= 1.0 - mottle_strength * 0.5 + mottle_strength * mottle;
	surface = mix(surface, surface * (0.82 + 0.36 * fine), detail);

	// --- steep faces are bare rock ---------------------------------------
	float rock_face = 1.0 - smoothstep(0.76, 0.94, flatness);
	surface = mix(surface, rock_color * (0.7 + 0.7 * medium), rock_face);

	float roughness = mix(0.80, 0.96, rock_face);
	roughness = mix(roughness, 0.34, snow_mask);

	// --- glowing veins in the lowlands ------------------------------------
	float vein_band = abs(organic(p * 5.0 + 31.0));
	float vein = 1.0 - smoothstep(0.0, 0.07, vein_band);
	vein *= (1.0 - smoothstep(0.15, 0.55, altitude)) * detail;
	float pulse = 0.78 + 0.22 * sin(TIME * 1.5 + elevation * 1.3);

	// --- the latitude/longitude grid, as a light dusting -------------------
	vec2 grid_uv = vec2(UV.x * grid_columns, UV.y * grid_rows);
	vec2 grid_width = max(fwidth(grid_uv), vec2(0.0001));
	vec2 cell = abs(fract(grid_uv - 0.5) - 0.5) / grid_width;
	float grid_line = 1.0 - clamp(min(cell.x, cell.y), 0.0, 1.0);
	grid_line *= clamp(1.0 - grid_width.x * 0.35, 0.0, 1.0) * line_strength;

	// --- light out --------------------------------------------------------
	ALBEDO = clamp(surface, vec3(0.0), vec3(1.0));
	ROUGHNESS = roughness;
	METALLIC = mix(0.04, 0.18, rock_face);
	EMISSION = line_color * grid_line * 0.4;
	EMISSION += vein_color * vein * vein_strength * pulse;

	// Soft rim so the silhouette reads against the void.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION += line_color * rim * rim_strength;
}
