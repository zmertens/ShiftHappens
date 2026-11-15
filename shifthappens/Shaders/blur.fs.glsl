// Level-transition effect over the composited frame. intensity fades 1 -> 0.
extern number intensity;

vec4 effect(vec4 color, Image scene, vec2 texture_coords, vec2 screen_coords) {
    // Original 3x3 tent kernel (weights sum to 16); only the radius changes over time.
    vec2 texel = 1.0 / love_ScreenSize.xy;
    float radius = intensity * 6.0;
    vec2 offx = vec2(texel.x * radius, 0.0);
    vec2 offy = vec2(0.0, texel.y * radius);
    vec2 uv = texture_coords;
    vec3 pixel = Texel(scene, uv).rgb * 4.0 +
                 (Texel(scene, uv - offx).rgb + Texel(scene, uv + offx).rgb +
                  Texel(scene, uv - offy).rgb + Texel(scene, uv + offy).rgb) * 2.0 +
                 Texel(scene, uv - offx - offy).rgb + Texel(scene, uv - offx + offy).rgb +
                 Texel(scene, uv + offx - offy).rgb + Texel(scene, uv + offx + offy).rgb;
    return vec4(pixel / 16.0, 1.0) * color;
}
