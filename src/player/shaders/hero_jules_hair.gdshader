shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;

uniform bool tied_bun = false;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.83;
	SPECULAR = 0.03;
	if (tied_bun) {
		// Wind the fine fibre bands around the tucked bundle. Filter the
		// bands as they approach pixel size so they hold up in motion.
		float angle = UV.x * TAU;
		float winding = UV.y * 38.0 + UV.x * 5.0 + 0.48 * sin(2.0 * angle);
		float contrast = 1.0 - smoothstep(0.18, 0.52, fwidth(winding));
		float strand = sin(TAU * winding) + 0.35 * sin(TAU * (2.0 * winding + UV.x));
		ALBEDO *= 1.0 + 0.24 * contrast * strand;
		ROUGHNESS -= 0.08 * contrast * strand;
		EMISSION = ALBEDO * 0.022;
		SPECULAR = 0.11;
	}
}
