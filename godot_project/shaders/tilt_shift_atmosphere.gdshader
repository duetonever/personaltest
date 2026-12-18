shader_type canvas_item;

// Lightweight WebGL2-compatible HD-2D warm atmosphere & tilt-shift vignette overlay.
// Replaces native 3D DOF which is unsupported in Godot 4.x Compatibility renderer.
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.24;
uniform float band_strength : hint_range(0.0, 1.0) = 0.14;
uniform vec4 warm_tint : source_color = vec4(1.0, 0.92, 0.78, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.11, 0.08, 0.16, 1.0);

void fragment() {
	vec2 uv = UV;
	float edge_y = abs(uv.y - 0.5) * 2.0;
	float band = smoothstep(0.58, 1.0, edge_y) * band_strength;
	float dist = length((uv - vec2(0.5, 0.5)) * vec2(1.25, 1.0));
	float vig = smoothstep(0.42, 0.98, dist) * vignette_strength;
	float alpha = clamp(band + vig, 0.0, 0.65);
	vec3 col = mix(warm_tint.rgb, shadow_tint.rgb, clamp(vig * 2.4 + band, 0.0, 1.0));
	COLOR = vec4(col, alpha);
}
