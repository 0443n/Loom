// Backdrop capture and blur pyramid: a port of GlassKit's ApplePyramid.swift kernels (QuartzCore's backdrop_capture /
// variable_blur_*). The harness prepends the H aliases (f32, or f16 with `enable f16;`) and replaces DST_FORMAT.
// P is the "params" array of the matching entry of "passes" in case.json, padded to a multiple of 4.

@group(0) @binding(0) var src: texture_2d<f32>;
@group(0) @binding(1) var dst: texture_storage_2d<DST_FORMAT, write>;
@group(0) @binding(2) var<uniform> P: array<vec4f, 4>;
@group(0) @binding(3) var smp: sampler;  // linear, clamp to edge

fn p(i: i32) -> f32 { return P[i >> 2][i & 3]; }
fn pi(i: i32) -> i32 { return i32(p(i)); }
fn put(gid: vec3u, v: H4) { textureStore(dst, vec2i(gid.xy), vec4f(v)); }

// One capture texel = cpx x cpx device pixels: one bilinear tap at the block centre (cpx <= 2), else four taps.
// P: origin.xy (canvas texels), size.xy, cpx, mode, frame.wh, flip
@compute @workgroup_size(8, 8) fn lg_capture(@builtin(global_invocation_id) gid: vec3u) {
    if (any(vec2i(gid.xy) >= vec2i(pi(2), pi(3)))) { return; }
    let cpx = p(4);
    let u0 = vec2f(p(0), p(1));
    let pos = (u0 * cpx + 0.5 * cpx) + cpx * vec2f(gid.xy);
    let size = vec2f(textureDimensions(src));
    if (p(5) < 0.5) {
        let q = clamp(pos, max(u0 * cpx, vec2f(0.0)) + 0.5, vec2f(p(6), p(7)) - 0.5);
        put(gid, H4(textureSampleLevel(src, smp, q / size, 0.0)));
        return;
    }
    let o = select(0.25 * cpx, 0.81649658, cpx == 3.0);
    let oy = select(o, -o, p(8) > 0.5);
    let w = H4(H(0.25));
    var acc = H4(textureSampleLevel(src, smp, (pos + vec2f(-o, oy)) / size, 0.0)) * w;
    acc = fma(H4(textureSampleLevel(src, smp, (pos + vec2f(o, oy)) / size, 0.0)), w, acc);
    acc = fma(H4(textureSampleLevel(src, smp, (pos + vec2f(-o, -oy)) / size, 0.0)), w, acc);
    acc = fma(H4(textureSampleLevel(src, smp, (pos + vec2f(o, -oy)) / size, 0.0)), w, acc);
    put(gid, acc);
}

// P: base.xy, hi.xy (inclusive), size.xy, edge mode (2 = mirror), flip, capture height
fn fetch(t: vec2i) -> H4 {
    var q = t + vec2i(pi(0), pi(1));
    let hi = vec2i(pi(2), pi(3));
    let mode = pi(6);
    if (mode == 2) {
        q = select(q, -q, q < vec2i(0));
        q = select(q, 2 * hi - q, q > hi);
    } else if (mode == 0 && (any(q < vec2i(0)) || any(q > hi))) {
        return H4(H(0.0));
    }
    q = clamp(q, vec2i(0), hi);
    if (pi(7) != 0) { q.y = pi(8) - 1 - q.y; }
    return H4(textureLoad(src, q, 0));
}

fn box(s: vec2i) -> H4 {
    let t = 2 * s;
    return (((fetch(t + vec2i(0, 1)) + fetch(t + vec2i(1, 1))) + fetch(t + vec2i(1, 0))) + fetch(t)) * H(0.25);
}

// 13-tap diamond, half-precision weights, as a chain of fused multiply-adds
fn diamond(c: H4, ax1: H4, dg: H4, ax2: H4) -> H4 {
    let r = fma(ax2, H4(H(0.05633544921875)), fma(ax1, H4(H(0.0902099609375)), fma(dg, H4(H(0.07708740234375)), c * H(0.10546875))));
    return H4(select(r.rgb, H3(H(0.0)), abs(r.rgb) < H3(H(0.0001))), r.a);
}

@compute @workgroup_size(8, 8) fn lg_copy_base(@builtin(global_invocation_id) gid: vec3u) {
    if (any(vec2i(gid.xy) >= vec2i(pi(4), pi(5)))) { return; }
    var s = vec2i(gid.xy);
    if (pi(7) != 0) { s.y = pi(5) - 1 - s.y; }
    put(gid, fetch(s));
}

@compute @workgroup_size(8, 8) fn lg_copy_blur(@builtin(global_invocation_id) gid: vec3u) {
    if (any(vec2i(gid.xy) >= vec2i(pi(4), pi(5)))) { return; }
    var s = vec2i(gid.xy);
    if (pi(7) != 0) { s.y = pi(5) - 1 - s.y; }
    let ax1 = ((box(s + vec2i(-1, 0)) + box(s + vec2i(0, -1))) + box(s + vec2i(1, 0))) + box(s + vec2i(0, 1));
    let dg = ((box(s + vec2i(1, -1)) + box(s + vec2i(-1, -1))) + box(s + vec2i(-1, 1))) + box(s + vec2i(1, 1));
    let ax2 = ((box(s + vec2i(-2, 0)) + box(s + vec2i(0, -2))) + box(s + vec2i(2, 0))) + box(s + vec2i(0, 2));
    put(gid, diamond(box(s), ax1, dg, ax2));
}

// P: size.xy, 1 / size.xy, flip. src is a single-level view of the previous level.
fn tap(b: vec2f, o: vec2f) -> H4 {
    var uv = b + o * vec2f(p(2), p(3));
    if (p(4) > 0.5) { uv.y = 1.0 - uv.y; }
    return H4(textureSampleLevel(src, smp, uv, 0.0));
}

@compute @workgroup_size(8, 8) fn lg_downsample(@builtin(global_invocation_id) gid: vec3u) {
    if (any(vec2i(gid.xy) >= vec2i(pi(0), pi(1)))) { return; }
    var g = vec2f(gid.xy);
    if (p(4) > 0.5) { g.y = p(1) - 1.0 - g.y; }
    let b = vec2f(p(2), p(3)) * (g + 0.5);
    let dg = ((tap(b, vec2f(1.0, -1.0)) + tap(b, vec2f(-1.0, -1.0))) + tap(b, vec2f(-1.0, 1.0))) + tap(b, vec2f(1.0, 1.0));
    let ax1 = ((tap(b, vec2f(-1.0, 0.0)) + tap(b, vec2f(0.0, -1.0))) + tap(b, vec2f(1.0, 0.0))) + tap(b, vec2f(0.0, 1.0));
    let ax2 = ((tap(b, vec2f(-2.0, 0.0)) + tap(b, vec2f(0.0, -2.0))) + tap(b, vec2f(2.0, 0.0))) + tap(b, vec2f(0.0, 2.0));
    put(gid, diamond(tap(b, vec2f(0.0)), ax1, dg, ax2));
}
