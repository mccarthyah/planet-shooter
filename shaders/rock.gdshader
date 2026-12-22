shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Material for the rock outcrops: layered procedural grain, darker in the
// crevices and lighter towards the tip, with a faint energy seam running through
// it so props read as part of the same world as the glowing lowland veins.
//
// The pattern is driven by model-space position, so two rocks of different sizes
// do not share a texture - and each one gets its own [member seed_offset] so no
// two props are identical.

uniform vec3 crease_color : source_color = vec3(0.07, 0.08, 0.12);
uniform vec3 base_color : source_color = vec3(0.21, 0.23, 0.31);
uniform vec3 tip_color : source_color = vec3(0.38, 0.41, 0.50);
uniform vec3 glow_color : source_color = vec3(0.3, 0.85, 1.0);
uniform float glow_strength : hint_range(0.0, 2.0) = 0.5;
uniform float seed_offset = 0.0;

varying vec3 local_pos;

float organic(vec3 p) {
	float a = sin(p.x * 3.7 + sin(p.z * 2.9) * 1.6);
	float b = sin(p.y * 4.1 + sin(p.x * 3.1) * 1.4);
	float c = sin(p.z * 3.3 + sin(p.y * 2.3) * 1.8);
	return (a + b + c) / 3.0;
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 p = local_pos + vec3(seed_offset);
	float grain = 0.5 + 0.5 * organic(p * 2.6 + 5.0);
	float fine = 0.5 + 0.5 * organic(p * 9.0);
	float height_fade = smoothstep(-0.3, 2.2, local_pos.y);

	vec3 surface = mix(crease_color, base_color, grain);
	surface = mix(surface, tip_color, height_fade * 0.75);
	surface *= 0.86 + 0.28 * fine;

	// Strata: thin dark bands laid down as the rock formed.
	float strata = smoothstep(0.45, 0.55, fract(local_pos.y * 1.4 + grain * 0.6));
	surface *= 0.82 + 0.18 * strata;

	ALBEDO = surface;
	ROUGHNESS = mix(0.95, 0.68, grain);
	METALLIC = 0.06;

	float seam = 1.0 - smoothstep(0.0, 0.10, abs(organic(p * 1.8 + 17.0)));
	EMISSION = glow_color * seam * glow_strength * (0.35 + 0.65 * height_fade);
}
