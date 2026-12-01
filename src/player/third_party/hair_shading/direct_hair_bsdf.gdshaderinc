// R, TT and TRT terms adapted from LiveTrower/Godot-Hair-Shading and
// Scthe/frostbitten-hair-webgpu. See the accompanying MIT notices.
// Gaussian evaluation adapted from 2Retr0/GodotHair (MIT).
vec3 direct_hair_gaussian(vec3 theta, vec3 beta_inv) {
	return exp(-0.5 * theta * theta * beta_inv * beta_inv) * beta_inv * inversesqrt(TAU);
}

float direct_hair_fresnel(float cos_angle) {
	const float F0 = 0.04652057; // IOR 1.55
	float a = 1.0 - clamp(cos_angle, 0.0, 1.0);
	float a2 = a * a;
	return F0 + (1.0 - F0) * a2 * a2 * a;
}

vec3 direct_hair_scattering(vec3 pigment, float roughness, vec3 L, vec3 V, vec3 axis) {
	float sin_i = clamp(dot(axis, L), -1.0, 1.0);
	float sin_r = clamp(dot(axis, V), -1.0, 1.0);
	float cos_i = sqrt(max(0.0, 1.0 - sin_i * sin_i));
	float cos_r = sqrt(max(0.0, 1.0 - sin_r * sin_r));
	float cos_d = sqrt(max(0.035, 0.5 + 0.5 * (cos_i * cos_r + sin_i * sin_r)));
	vec3 lp = L - sin_i * axis;
	vec3 vp = V - sin_r * axis;
	float cos_phi = clamp(dot(lp, vp) * inversesqrt(dot(lp, lp) * dot(vp, vp) + 1e-4), -1.0, 1.0);
	float cos_half_phi = sqrt(0.5 + 0.5 * cos_phi);

	float shift = 0.035;
	float sin_alpha = sin(-2.0 * shift);
	float shift_r = 2.0 * sin_alpha * (cos(-2.0 * shift) * cos_half_phi * cos_r + sin_alpha * sin_r);
	vec3 beta = vec3(1.0, 0.5, 2.0) * (roughness * roughness);
	vec3 longitudinal = direct_hair_gaussian(vec3(sin_i + sin_r) - vec3(shift_r, shift, 4.0 * shift), 1.0 / beta);

	float r = 0.25 * cos_half_phi * direct_hair_fresnel(cos_d);
	float eta_inv = 1.0 / (1.19 / cos_d + 0.36 * cos_d);
	float h_tt = (1.0 + eta_inv * (0.6 - 0.8 * cos_phi)) * cos_half_phi;
	float h_eta = h_tt * eta_inv;
	float tt_f = 1.0 - direct_hair_fresnel(cos_d * sqrt(max(0.0, 1.0 - h_tt * h_tt)));
	vec3 absorption = log(max(pigment, vec3(0.003)));
	vec3 tt = (tt_f * tt_f) * exp(absorption * (sqrt(max(0.0, 1.0 - h_eta * h_eta)) / (2.0 * cos_d))
		+ vec3(-3.65 * cos_phi - 3.98));
	float trt_f = direct_hair_fresnel(cos_d * 0.5);
	vec3 trt = (1.0 - trt_f) * (1.0 - trt_f) * trt_f *
		exp(absorption * (0.8 / cos_d) + vec3(17.0 * cos_phi - 16.78));
	return longitudinal.x * r + longitudinal.y * tt + longitudinal.z * trt;
}
