shader_type canvas_item;

uniform vec3 key_color_srgb = vec3(0.0, 0.0, 1.0);
uniform float key_threshold = 0.06;

void fragment() {
vec4 col = texture(TEXTURE, UV);
vec3 diff = abs(col.rgb - key_color_srgb);
if ((diff.r + diff.g + diff.b) <= key_threshold) {
discard;
}
COLOR = vec4(col.rgb * COLOR.rgb, col.a * COLOR.a);
}
