extern vec2 camera_offset;
extern number aspect_ratio;

vec4 effect(vec4 color, Image pattern, vec2 uv, vec2 screen_coords) {
    vec2 field = (uv - 0.5) * vec2(aspect_ratio, 1.0);
    vec2 far_uv = field * 0.45 + 0.5 + camera_offset * 0.012;
    vec2 near_uv = field * 0.7 + 0.5 + camera_offset * 0.035;
    vec3 far_layer = Texel(pattern, clamp(far_uv, 0.0, 1.0)).rgb;
    vec3 near_layer = Texel(pattern, clamp(near_uv, 0.0, 1.0)).rgb;
    float vignette = 1.0 - smoothstep(0.2, 1.1, length(uv - 0.5));
    vec3 background = far_layer * vec3(0.45, 0.6, 0.8)
        + near_layer * vec3(0.4, 0.5, 0.55);
    return vec4(background * vignette, 1.0) * color;
}
