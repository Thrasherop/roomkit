shader_type spatial;
render_mode cull_disabled;
// Every plain part of a room, joined into a few big ones (join.gd). What a material would say is in the points instead:
// COLOR the colour, UV roughness and metal, UV2 specular and how much of its own colour it gives off.
void vertex() { if (!OUTPUT_IS_SRGB) COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045))); }
void fragment() { ALBEDO = COLOR.rgb; ROUGHNESS = UV.x; METALLIC = UV.y; SPECULAR = UV2.x; EMISSION = COLOR.rgb * UV2.y; }
