shader_type canvas_item;

// WebGL2 / Compatibility-safe hit-flash shader for combat feedback.
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.96, 0.88, 1.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	if (tex.a < 0.01) {
		discard;
	}
	vec3 rgb = mix(tex.rgb, flash_color.rgb, flash_amount);
	COLOR = vec4(rgb, tex.a);
}
