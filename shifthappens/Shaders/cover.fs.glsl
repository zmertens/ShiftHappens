uniform Image mask;
uniform vec2 world_origin;
uniform vec2 world_size;
uniform vec2 mask_size;
uniform vec2 velocity;
uniform float time;

// Opaque paper cover over the world. `mask` holds one texel per tile (paint
// progress); its linear filtering blends neighbouring tiles, and smoothstep
// turns that into soft-edged rectangular cut-outs. Player velocity (tiles/s)
// smears the cut edges behind the motion.
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    vec2 world_uv = (screen_coords - world_origin) / world_size;
    if (world_uv.x < 0.0 || world_uv.y < 0.0 || world_uv.x > 1.0 || world_uv.y > 1.0) {
        return vec4(0.0);
    }
    
    vec2 smear = velocity * 0.1 / mask_size;
    float paint = max(Texel(mask, world_uv).r, Texel(mask, clamp(world_uv + smear, 0.0, 1.0)).r);
    float cut = smoothstep(0.02, 0.85, paint);
    vec2 cell = fract(world_uv * mask_size);
    vec2 edge = min(cell, 1.0 - cell);
    float seam = 1.0 - smoothstep(0.0, 0.06, min(edge.x, edge.y));
    vec3 paper = vec3(0.93, 0.89, 0.82) - seam * 0.1;
    paper += 0.03 * sin(time * 0.8 + world_uv.x * 40.0 + world_uv.y * 30.0);

    float rim = cut * (1.0 - cut) * 4.0;
    vec3 rgb = mix(paper, vec3(1.0, 0.78, 0.45), rim * 0.55);
    float alpha = 1.0 - cut;
    return vec4(rgb, max(alpha, rim * 0.45)) * color;
}
