// Fades a finished effect as a whole: the area is kept before the effect draws and mixed back in afterwards.

@group(0) @binding(0) var frame: texture_2d<f32>;
@group(0) @binding(1) var kept: texture_2d<f32>;
@group(0) @binding(2) var<uniform> P: vec4f;  // the area's origin in the frame, opacity

@vertex fn area_vert(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32(i & 1u) * 4.0 - 1.0, 1.0 - f32(i >> 1u) * 4.0, 0.0, 1.0);
}

@fragment fn keep_frag(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    return textureLoad(frame, vec2i(pos.xy) + vec2i(P.xy), 0);
}

@fragment fn mix_frag(@builtin(position) pos: vec4f) -> @location(0) vec4f {
    let at = vec2i(pos.xy);
    return mix(textureLoad(kept, at - vec2i(P.xy), 0), textureLoad(frame, at, 0), P.z);
}
