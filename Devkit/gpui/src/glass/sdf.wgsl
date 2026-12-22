// Distance textures for glass whose shape is not in the uniforms: PORTING.md section 3, passes b to e, as compute
// passes in 32-bit floats. Rows run top to bottom. Intermediates have the size of the image, so that the blur clamps to
// its real edge; `border_cs` adds the ring of zeros that glass.wgsl expects.

// Every binding number is a buffer or a texture in all entry points, which GPUI's Metal renderer relies on.
@group(0) @binding(0) var<uniform> P: array<vec4f, 4>;
// Element 0 is (count, points per pixel); the segments follow, in points from the image's top left corner.
@group(0) @binding(0) var<storage, read> segments: array<vec4f, 2049>;
@group(0) @binding(1) var scalar_out: texture_storage_2d<r32float, write>;
@group(0) @binding(1) var field_out: texture_storage_2d<rgba16float, write>;
@group(0) @binding(2) var in_a: texture_2d<f32>;
@group(0) @binding(3) var in_b: texture_2d<f32>;

// The Metal passes keep these values in 16-bit floats, and Apple's distances have that precision too.
fn half(x: f32) -> f32 { return quantizeToF16(x); }

fn unit(x: vec2f) -> vec2f {
    let l = dot(x, x);
    return select(vec2f(0.0), x * inverseSqrt(max(l, 1e-30)), l > 0.0);
}

fn inside(at: vec2i, size: vec2u) -> bool { return all(at >= vec2i(0)) && all(at < vec2i(size)); }

fn load(t: texture_2d<f32>, at: vec2i) -> f32 {
    return textureLoad(t, clamp(at, vec2i(0), vec2i(textureDimensions(t)) - 1), 0).x;
}

// The exact signed distance to the flattened outline, non-zero winding.
@compute @workgroup_size(8, 8)
fn path_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(scalar_out))) { return; }
    let p = (vec2f(id.xy) + 0.5) * segments[0].y;
    var best = 1e30;
    var winding = 0;
    let count = u32(segments[0].x);
    for (var i = 1u; i <= count; i++) {
        let s = segments[i];
        let e = s.zw - s.xy;
        let w = p - s.xy;
        let q = w - saturate(dot(w, e) / max(dot(e, e), 1e-12)) * e;
        best = min(best, dot(q, q));
        let below = s.y <= p.y;
        if (below == (s.w > p.y)) {
            let side = e.x * w.y - e.y * w.x;
            if (below && side > 0.0) { winding++; }
            if (!below && side < 0.0) { winding--; }
        }
    }
    let d = sqrt(best);
    textureStore(scalar_out, id.xy, vec4f(select(d, -d, winding != 0), 0.0, 0.0, 1.0));
}

// P[0] = (direction, sigma in pixels)
@compute @workgroup_size(8, 8)
fn blur_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(scalar_out))) { return; }
    let dir = vec2i(P[0].xy);
    let sigma = P[0].z;
    let radius = i32(ceil(sigma * 3.0));
    var sum = 0.0;
    var weights = 0.0;
    for (var k = -radius; k <= radius; k++) {
        let weight = exp(-0.5 * f32(k * k) / (sigma * sigma));
        sum += weight * load(in_a, vec2i(id.xy) + dir * k);
        weights += weight;
    }
    textureStore(scalar_out, id.xy, vec4f(half(sum / weights), 0.0, 0.0, 1.0));
}

// in_a = distance, in_b = blurred distance. P[0] = (distance at coverage zero, at coverage one).
@compute @workgroup_size(8, 8)
fn gradients_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(field_out))) { return; }
    let at = vec2i(id.xy);
    let n = unit(vec2f(
        load(in_b, at + vec2i(1, 0)) - load(in_b, at - vec2i(1, 0)),
        load(in_b, at + vec2i(0, 1)) - load(in_b, at - vec2i(0, 1)),
    ));
    let zero = P[0].x;
    let one = P[0].y;
    let d = zero + half(saturate((zero - load(in_a, at)) / (zero - one))) * (one - zero);
    textureStore(field_out, id.xy, vec4f(half(d), half(n.x), half(n.y), 1.0));
}

// The smooth-cornered rectangle of glass.wgsl. x = distance, yz = gradient.
fn supercircle_sdf(q: vec2f, h: vec2f, r: f32, s: vec2f) -> vec3f {
    let ra = abs(r);
    let R = ra * 1.528665;
    let e = vec2f(mix(R, ra, max(s.x, s.y))) + (q - h);
    let u = abs(max(vec2f(0.0), ((q - h) + vec2f(R)) / vec2f(R)));
    let L = sqrt(dot(u, u));
    let mx = max(u.x, u.y);
    let t = select(saturate(min(u.x, u.y) / max(mx, 1e-30)), 0.0, mx == 0.0);
    let poly = (((3.15601 - t * 0.926054) * t + -3.64122) * t + 1.26803) * t + 0.268531;
    let A = (L + 1.0) + (-1.0 / (1.0 - ((t * t) * saturate(L)) * poly));
    let w2 = max(vec2f(0.0), u * 1.528665 + -0.528665);
    let B = sqrt(dot(w2, w2)) * 0.65416557 + 0.34583443;
    let sg = select(-1.0, 1.0, u.y > u.x);
    let wb = saturate((0.5 - sg) + sg * t);
    let m = mix(mix(A, B, s.x), mix(A, B, s.y), wb) - 1.0;
    let n = unit(max(vec2f(0.0), e));
    let ax = select(vec2f(0.0, 1.0), vec2f(1.0, 0.0), e.x > e.y);
    let g = select(ax, n, n.x + n.y > 0.0);
    return vec3f(min(max(e.x, e.y), 0.0) + R * m, g);
}

// A rounded rectangle of a group. P[0] = (image origin from the centre, points per pixel), P[1] and P[2] = the
// element's `sdf_arg` and `sdf_arg2`.
@compute @workgroup_size(8, 8)
fn rounded_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(field_out))) { return; }
    let q = P[0].xy + (vec2f(id.xy) + 0.5) * P[0].z;
    let arg = P[1];
    let r = supercircle_sdf(abs(q), arg.xy, P[2].z, P[2].xy);
    let signs = select(vec2f(-1.0), vec2f(1.0), q >= vec2f(0.0));
    let oval = unit(vec2f(q.x, arg.x * q.y / arg.y));
    let n = unit(mix(r.yz * signs, oval, arg.w));
    textureStore(field_out, id.xy, vec4f(half(r.x), half(n.x), half(n.y), 1.0));
}

// P[0].x = the distance far from every shape
@compute @workgroup_size(8, 8)
fn clear_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(field_out))) { return; }
    textureStore(field_out, id.xy, vec4f(P[0].x, 0.0, 0.0, 0.0));
}

// Adds the shape in in_b to the union so far in in_a. P[0] = (shape's offset in pixels, spacing, clamp).
@compute @workgroup_size(8, 8)
fn union_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(field_out))) { return; }
    let at = vec2i(id.xy);
    var a = textureLoad(in_a, at, 0);
    let q = at - vec2i(P[0].xy);
    if (inside(q, textureDimensions(in_b))) {
        let e = textureLoad(in_b, q, 0);
        let db = min(e.x, P[0].w);
        if (a.w <= 0.0) {
            a = vec4f(db, e.yz, 1.0);
        } else {
            let k = P[0].z * saturate(0.5 - 0.5 * dot(a.yz, e.yz));
            var h = select(0.0, 1.0, a.x <= db);
            if (k > 0.0) { h = saturate(0.5 + 0.5 * (db - a.x) / k); }
            let d = mix(db, a.x, h) - k * h * (1.0 - h);
            let n = mix(e.yz, a.yz, h);
            a = vec4f(half(d), half(n.x), half(n.y), 1.0);
        }
    }
    textureStore(field_out, id.xy, a);
}

@compute @workgroup_size(8, 8)
fn border_cs(@builtin(global_invocation_id) id: vec3u) {
    if (any(id.xy >= textureDimensions(field_out))) { return; }
    let at = vec2i(id.xy) - 1;
    var texel = vec4f(0.0);
    if (inside(at, textureDimensions(in_a))) { texel = textureLoad(in_a, at, 0); }
    textureStore(field_out, id.xy, texel);
}
