uniform float time;
uniform float pulse;
uniform vec2 origin;
uniform float aspect;
uniform float glow;
uniform vec2 player_pos;
uniform vec2 goal_pos;
uniform float collision_count;
uniform float parallax;
uniform float speed;
uniform vec2 velocity;
uniform float combo;

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// Cozy diorama grade: warm tint, vignette, a ripple that radiates from each
// finished tile, and gentle twinkle while a level is complete.
vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords) {
    vec2 delta = (uv - origin) * vec2(aspect, 1.0);
    float radius = length(delta);
    float wave = sin(clamp(pulse, 0.0, 1.0) * 3.14159265);
    float band = (radius - pulse * 1.1) * 9.0;
    float ring = exp(-band * band) * wave;
    vec2 offset = delta / max(radius, 0.001) * ring * 0.012;
    offset.x /= aspect;
    vec2 scene_uv = clamp(uv - offset, 0.0, 1.0);
    scene_uv.x += parallax * (0.5 - scene_uv.y) * 0.08;
    // Keep motion tactile without separating the printed colors too strongly.
    vec2 split = velocity * vec2(1.0 / aspect, 1.0) * 0.002;
    vec3 rgb = vec3(Texel(scene, clamp(scene_uv + split, 0.0, 1.0)).r,
        Texel(scene, scene_uv).g,
        Texel(scene, clamp(scene_uv - split, 0.0, 1.0)).b);

    // A restrained drafting grid echoes the maze beneath the paper.
    vec2 grid_uv = uv * vec2(24.0, 18.0);
    vec2 grid_fract = abs(fract(grid_uv) - 0.5);
    float grid_line = 1.0 - smoothstep(0.455, 0.5, max(grid_fract.x, grid_fract.y));
    float flicker = 0.5 + 0.5 * sin(time * 2.0 + hash21(floor(grid_uv)) * 6.283185);
    vec3 cool_ink = vec3(0.12, 0.34, 0.38);
    vec3 warm_ink = vec3(0.48, 0.18, 0.24);
    vec3 ink = mix(cool_ink, warm_ink, 0.5 + 0.5 * sin(time * 0.35 + uv.y * 5.0));
    float motion_energy = clamp(speed * 0.5 + combo * 0.55, 0.0, 1.0);
    rgb += ink * grid_line * flicker
        * (0.035 + motion_energy * 0.055 + clamp(collision_count / 120.0, 0.0, 0.04));

    float moving_band = exp(-abs(fract(uv.y - time * 0.035) - 0.5) * 32.0);
    rgb += mix(cool_ink, warm_ink, uv.x)
        * moving_band * (0.025 + motion_energy * 0.04);

    vec2 player_delta = (uv - player_pos) * vec2(aspect, 1.0);
    float player_glow = exp(-length(player_delta) * 7.0);
    float player_ring = exp(-abs(length(player_delta) - (0.026 + 0.012 * sin(time * 5.0))) * 62.0);
    rgb += vec3(0.35, 0.78, 0.48) * player_glow * 0.75;
    rgb += vec3(0.72, 0.9, 0.72) * player_ring * 0.55;

    vec2 goal_delta = (uv - goal_pos) * vec2(aspect, 1.0);
    float goal_distance = length(goal_delta);
    float goal_phase = fract(time * 0.24);
    float goal_ring = exp(-abs(goal_distance - goal_phase * 0.42) * 18.0);
    rgb += vec3(1.0, 0.48, 0.12) * goal_ring * (1.0 - goal_phase) * 0.9;

    float scan = 0.99 + 0.01 * sin(screen_coords.y * 1.8 + time * (2.0 + speed * 3.0));
    rgb *= scan;
    rgb += ink * motion_energy * 0.018;

    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, 1.12) * vec3(1.04, 1.0, 0.96);
    rgb += vec3(1.0, 0.85, 0.5) * ring * 0.25;
    rgb += glow * 0.16 * (0.5 + 0.5 * sin(time * 3.0 + uv.x * 40.0 + uv.y * 25.0));

    float vignette = 1.0 - smoothstep(0.45, 1.0, length((uv - 0.5) * vec2(1.0, 1.1)));
    rgb *= mix(0.58, 1.0, vignette);
    return vec4(rgb, 1.0) * color;
}
