shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec3 emissive_color : source_color = vec3(0.0, 0.0, 0.0);
uniform vec3 key_color_srgb = vec3(0.0, 0.0, 1.0);
uniform float key_threshold = 0.06;
uniform float alpha_threshold = 0.5;
uniform float roughness_val = 0.85;

vec3 lin_to_srgb(vec3 c) {
vec3 safe_c = max(c, vec3(0.0001));
vec3 lo = c * 12.92;
vec3 hi = 1.055 * pow(safe_c, vec3(1.0 / 2.4)) - 0.055;
return mix(lo, hi, step(vec3(0.0031308), c));
}

void fragment() {
vec4 tex = texture(albedo_tex, UV);
vec3 srgb = lin_to_srgb(tex.rgb);
vec3 diff = abs(srgb - key_color_srgb);
if ((diff.r + diff.g + diff.b) <= key_threshold || (tex.a * albedo_color.a) < alpha_threshold) {
discard;
}
ALBEDO = tex.rgb * albedo_color.rgb;
ROUGHNESS = roughness_val;
EMISSION = emissive_color;
}
