@group(0) @binding(0) var<uniform> P: vec4f;
@group(0) @binding(1) var seed_out: texture_storage_2d<rgba8unorm, write>;
@group(0) @binding(1) var distance_out: texture_storage_2d<r32float, write>;
@group(0) @binding(2) var mask: texture_2d<f32>;
@group(0) @binding(3) var seeds: texture_2d<f32>;

fn alpha(at: vec2i) -> f32 {
    if (any(at < vec2i(0)) || any(at >= vec2i(textureDimensions(mask)))) { return 0.0; }
    return quantizeToF16(textureLoad(mask, at, 0).r);
}

fn pack(seed: vec2u) -> vec4f {
    return vec4f(f32(seed.x & 255u), f32(seed.x >> 8u), f32(seed.y & 255u), f32(seed.y >> 8u)) / 255.0;
}

fn seed_at(at: vec2i) -> vec2u {
    if (any(at < vec2i(0)) || any(at >= vec2i(textureDimensions(seeds)))) { return vec2u(0u); }
    let v = vec4u(round(textureLoad(seeds, at, 0) * 255.0));
    return vec2u(v.x + (v.y << 8u), v.z + (v.w << 8u));
}

@compute @workgroup_size(8, 8)
fn flood_init_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(seed_out))) { return; }
    let at = vec2i(id.xy);
    let c = alpha(at);
    let low = min(min(alpha(at - vec2i(1, 0)), alpha(at + vec2i(1, 0))), min(alpha(at - vec2i(0, 1)), alpha(at + vec2i(0, 1))));
    var seed = vec2u(0u);
    if (low <= P.x && c > P.x) { seed = id.xy; }
    textureStore(seed_out, id.xy, pack(seed));
}

@compute @workgroup_size(8, 8)
fn flood_jump_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(seed_out))) { return; }
    let at = vec2i(id.xy);
    let jump = i32(P.x);
    let inside = alpha(at) > P.y;
    var best = 1e30;
    var found = false;
    var seed = id.xy;
    for (var i = -1; i < 2; i++) {
        for (var j = -1; j < 2; j++) {
            let s = seed_at(at + vec2i(i, j) * jump);
            if (s.x == 0u) { continue; }
            let dv = vec2f(at) - vec2f(s);
            let a = alpha(vec2i(s));
            let candidate = select(1.0 - a, a, inside) + sqrt(dot(dv, dv));
            if (candidate < best) {
                seed = s;
                best = quantizeToF16(min(candidate, 65504.0));
                found = true;
            }
        }
    }
    if (!found) { seed = vec2u(0u); }
    textureStore(seed_out, id.xy, pack(seed));
}

@compute @workgroup_size(8, 8)
fn flood_field_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(distance_out))) { return; }
    let at = vec2i(id.xy);
    let s = seed_at(at);
    let inside = P.x < alpha(at);
    let dv = vec2f(at) - vec2f(s);
    let L = sqrt(dot(dv, dv));
    let d = (select(L, -L, inside) + 0.5 - alpha(vec2i(s))) * P.y;
    textureStore(distance_out, id.xy, vec4f(quantizeToF16(d), 0.0, 0.0, 1.0));
}
