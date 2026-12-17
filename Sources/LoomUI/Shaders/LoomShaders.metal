#include "LoomShaderHeader.metal"

struct LoomVertexOut {
    float4 position [[position]];
};

vertex LoomVertexOut loom_shader_vertex(uint vid [[vertex_id]]) {
    float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    LoomVertexOut out;
    out.position = float4(corners[vid], 0, 1);
    return out;
}

LOOM_COLOR_EFFECT(loom_identity) {
    return color;
}

LOOM_COLOR_EFFECT(loom_grayscale) {
    half amount = half(clamp(u.args[0].x, 0.0, 1.0));
    half g = dot(color.rgb, half3(0.2126h, 0.7152h, 0.0722h));
    return half4(mix(color.rgb, half3(g), amount), color.a);
}

LOOM_COLOR_EFFECT(loom_tint) {
    half4 tint = loom_color(u.args[0]);
    half amount = half(clamp(loom_arg(u, 1, 1.0), 0.0, 1.0));
    return half4(mix(color.rgb, tint.rgb * color.a, amount), color.a);
}

LOOM_COLOR_EFFECT(loom_shimmer) {
    float period = loom_arg(u, 2, 1.6);
    float width = loom_arg(u, 1, 0.35);
    half4 highlight = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(1);
    float slant = 0.3;
    float x = (position.x + position.y * slant) / max(1.0, u.size.x + u.size.y * slant);
    float t = fract(u.time / period) * (1.0 + 2.0 * width) - width;
    float k = 1.0 - smoothstep(0.0, width, abs(x - t));
    half3 rgb = min(color.rgb + highlight.rgb * half(k * 0.6) * color.a, half3(color.a));
    return half4(rgb, color.a);
}

LOOM_DISTORTION_EFFECT(loom_wave) {
    float amplitude = loom_arg(u, 0, 4.0);
    float wavelength = loom_arg(u, 1, 40.0);
    float speed = loom_arg(u, 2, 2.0);
    return position + float2(0, sin(position.x / wavelength * 6.2831853 + u.time * speed) * amplitude);
}

LOOM_LAYER_EFFECT(loom_ripple) {
    float2 origin = u.args[0].z > 0 ? u.args[0].xy : u.size * 0.5;
    float amplitude = loom_arg(u, 1, 12.0);
    float frequency = loom_arg(u, 2, 15.0);
    float decay = loom_arg(u, 3, 8.0);
    float speed = loom_arg(u, 4, 1200.0);
    float period = loom_arg(u, 5, 1.2);
    float elapsed = fmod(u.time, period);
    float distance = length(position - origin);
    float delay = distance / speed;
    float t = max(0.0, elapsed - delay);
    float rippleAmount = amplitude * sin(frequency * t) * exp(-decay * t);
    float2 n = distance > 0 ? normalize(position - origin) : float2(0);
    float2 newPosition = position + rippleAmount * n;
    half4 color = layer.sample(newPosition);
    color.rgb += 0.3h * half(rippleAmount / amplitude) * color.a;
    return half4(clamp(color.rgb, half3(0), half3(color.a)), color.a);
}

LOOM_LAYER_EFFECT(loom_pixellate) {
    float cell = loom_arg(u, 0, 6.0);
    float2 p = (floor(position / cell) + 0.5) * cell;
    return layer.sample(p);
}

LOOM_LAYER_EFFECT(loom_mosaic) {
    float2 grid = max(floor(u.args[0].xy), float2(1));
    float step = loom_arg(u, 1, 0.08);
    float coarse = u.args[2].x > 0 ? u.args[2].x : 2.0;
    float fine = u.args[2].y > 0 ? u.args[2].y : 4.0;
    float2 cell = u.size / grid;
    float2 index = clamp(floor(position / cell), float2(0), grid - 1);
    float start = float(inputs.sample0((index + 0.5) / grid).r);
    float k = (u.time - start) / step;
    if (k < 0) return half4(0);
    if (k >= 2) return layer.sample(position);
    float2 block = cell / (k < 1 ? coarse : fine);
    float2 shift = u.args[3].xy * block;
    return layer.sample((floor((position - shift) / block) + 0.5) * block + shift);
}

constant float2 loom_mesh_base[8] = {
    float2(0.80, 0.10), float2(0.60, 0.20), float2(0.35, 0.25), float2(0.25, 0.60),
    float2(0.20, 0.90), float2(0.40, 0.80), float2(0.65, 0.75), float2(0.75, 0.40)
};

static float3 loom_rgb2hsv(float3 c) {
    float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

static float3 loom_hsv2rgb(float3 c) {
    float4 K = float4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

LOOM_FILL(loom_meshGradient) {
    float4 canvas = u.args[6].z > 0 && u.args[6].w > 0 ? u.args[6] : float4(0, 0, 1, 1);
    float2 uv = (position / max(u.size, float2(1)) - canvas.xy) / canvas.zw;
    uv.y = 1.0 - uv.y;
    float phase = fmod(fmod(u.time + u.args[4].x, 8.0) + 8.0, 8.0);
    float stepIndex = floor(phase);
    float f = phase - stepIndex;
    int base = int(stepIndex);
    float2 d = uv - 0.5;
    float swirl = 0.35 * length(d);
    float theta = swirl * swirl * 0.8 * 8.0;
    float sinTheta = sin(theta), cosTheta = cos(theta);
    float2 pixel = clamp(float2(0.5 + d.x * cosTheta - d.y * sinTheta, 0.5 + d.x * sinTheta + d.y * cosTheta), 0.0, 1.0);
    float sum = 0;
    float3 rgb = float3(0);
    for (int i = 0; i < 4; i++) {
        float2 point = mix(loom_mesh_base[(2 * i + base) % 8], loom_mesh_base[(2 * i + base + 1) % 8], f);
        float w = max(0.0, 0.92 - distance(pixel, point));
        w = w * w * w;
        sum += w;
        rgb += w * u.args[i].rgb;
    }
    rgb /= max(sum, 0.00001);
    float brightness = u.args[5].x > 0 ? u.args[5].x : 1.0;
    float saturation = u.args[5].y > 0 ? u.args[5].y : 1.0;
    if (brightness != 1.0 || saturation != 1.0) {
        float3 hsv = loom_rgb2hsv(rgb);
        hsv.z = clamp(hsv.z * brightness, 0.0, 1.0);
        hsv.y = clamp(hsv.y * saturation, 0.0, 1.0);
        rgb = loom_hsv2rgb(hsv);
    }
    rgb = min(rgb + float3(u.args[5].z), float3(1.0));
    return half4(half3(rgb), 1.0h);
}

static float loom_blob_hash(float seed, float salt) {
    return fract(sin(seed * 12.9898 + salt * 78.233) * 43758.5453);
}

static float loom_blob_radius(int index, int count, float seed, float layer, float time, float radius, float amplitude) {
    int k = ((index % count) + count) % count;
    float curve = 0;
    for (int i = 0; i < 3; i++) {
        float amp = (0.1 + 0.2 * loom_blob_hash(seed, layer * 16.0 + float(i))) * 0.3;
        float len = (0.4 + 0.1 * loom_blob_hash(seed, layer * 16.0 + float(i) + 8.0)) * 0.3;
        float w = 2.0 / len;
        curve += amp * sin(w * float(k) + 0.3 * w * time);
    }
    return radius + amplitude * curve;
}

LOOM_FILL(loom_blob) {
    half4 color = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(1);
    float seed = u.args[1].x;
    int count = clamp(int(u.args[1].y > 0 ? u.args[1].y : 12.0), 3, 32);
    float radius = u.args[1].z > 0 ? u.args[1].z : 0.45;
    float amplitude = u.args[1].w > 0 ? u.args[1].w : 0.05;
    int layers = clamp(int(u.args[2].x > 0 ? u.args[2].x : 2.0), 1, 4);
    float inset = u.args[2].y > 0 ? u.args[2].y : 0.1;
    float alpha = u.args[2].z > 0 ? u.args[2].z : 0.35;
    float2 size = max(u.size, float2(1));
    float covered = 0;
    for (int layer = 0; layer < layers; layer++) {
        float shrink = 1.0 - float(layer) * inset;
        float2 p = (position / size - 0.5) / shrink;
        p.y = -p.y;
        float angle = atan2(p.y, p.x);
        if (angle < 0) angle += 6.2831853;
        float x = angle / 6.2831853 * float(count);
        int i = int(floor(x));
        float t = x - float(i);
        float r0 = loom_blob_radius(i - 1, count, seed, float(layer), u.time, radius, amplitude);
        float r1 = loom_blob_radius(i, count, seed, float(layer), u.time, radius, amplitude);
        float r2 = loom_blob_radius(i + 1, count, seed, float(layer), u.time, radius, amplitude);
        float r3 = loom_blob_radius(i + 2, count, seed, float(layer), u.time, radius, amplitude);
        float t2 = t * t, t3 = t2 * t;
        float r = 0.5 * (2.0 * r1 + (r2 - r0) * t + (2.0 * r0 - 5.0 * r1 + 4.0 * r2 - r3) * t2 + (3.0 * r1 - r0 - 3.0 * r2 + r3) * t3);
        float edge = (r - length(p)) * shrink * min(size.x, size.y) * u.scale;
        float a = clamp(edge + 0.5, 0.0, 1.0) * alpha;
        covered = a + covered * (1.0 - a);
    }
    return color * half(covered);
}

LOOM_FILL(loom_aurora) {
    float2 uv = position / max(u.size, float2(1));
    float t = u.time * loom_arg(u, 3, 0.4);
    half4 a = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(0.36h, 0.32h, 0.96h, 1.0h);
    half4 b = u.args[1].w > 0 ? loom_color(u.args[1]) : half4(0.85h, 0.30h, 0.75h, 1.0h);
    half4 c = u.args[2].w > 0 ? loom_color(u.args[2]) : half4(0.20h, 0.70h, 0.95h, 1.0h);
    float w1 = 0.5 + 0.5 * sin(uv.x * 3.1 + t * 1.3 + sin(uv.y * 2.3 + t));
    float w2 = 0.5 + 0.5 * sin(uv.y * 3.7 - t * 0.9 + sin(uv.x * 1.9 - t * 1.1));
    half4 m = mix(a, b, half(w1));
    return mix(m, c, half(w2 * 0.6));
}

LOOM_LAYER_EFFECT(loom_glow) {
    half4 glow = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(1);
    float radius = clamp(loom_arg(u, 1, 6.0), 1.0, 24.0);
    float strength = clamp(loom_arg(u, 2, 0.8), 0.0, 2.0);
    half4 color = layer.sample(position);
    float a = 0;
    float total = 0;
    for (int ring = 1; ring <= 3; ring++) {
        float r = radius * float(ring) / 3.0;
        float w = 1.0 - float(ring - 1) * 0.3;
        for (int i = 0; i < 12; i++) {
            float angle = (float(i) + float(ring) * 0.5) * 0.5235988;
            a += float(layer.sample(position + float2(cos(angle), sin(angle)) * r).a) * w;
            total += w;
        }
    }
    half halo = half(min(1.0, a / total * strength * 1.5));
    return color + glow * (halo * (1.0h - color.a));
}

LOOM_COLOR_EFFECT(loom_noise) {
    float amount = clamp(loom_arg(u, 0, 0.08), 0.0, 1.0);
    float2 cell = floor(position * u.scale);
    float n = fract(sin(dot(cell + floor(u.time * 24.0), float2(12.9898, 78.233))) * 43758.5453) - 0.5;
    half3 rgb = clamp(color.rgb + half(n * amount) * color.a, half3(0), half3(color.a));
    return half4(rgb, color.a);
}

LOOM_FILL(loom_gradient) {
    half4 a = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(0.36h, 0.32h, 0.96h, 1.0h);
    half4 b = u.args[1].w > 0 ? loom_color(u.args[1]) : half4(0.85h, 0.30h, 0.75h, 1.0h);
    float angle = loom_arg(u, 2, 90.0) * 0.0174533;
    float2 uv = position / max(u.size, float2(1)) - 0.5;
    float k = clamp(dot(uv, float2(sin(angle), -cos(angle))) + 0.5, 0.0, 1.0);
    return mix(a, b, half(k));
}

struct LoomBlurPass {
    float2 direction;
    float count;
    float edge;
    float2 taps[64];
};

static float4 loom_blur_along(texture2d<half> source, sampler s, float2 uv, float2 step, constant LoomBlurPass &b) {
    float4 sum = float4(source.sample(s, uv)) * b.taps[0].y;
    int n = min(int(b.count), 64);
    for (int i = 1; i < n; i++) {
        float2 o = step * b.taps[i].x;
        sum += (float4(source.sample(s, uv + o)) + float4(source.sample(s, uv - o))) * b.taps[i].y;
    }
    return sum;
}

fragment half4 loom_pass_blur(float4 frag [[position]], constant LoomUniforms &u [[buffer(0)]], constant LoomBlurPass &b [[buffer(1)]], texture2d<half> source [[texture(0)]]) {
    constexpr sampler clear(coord::normalized, filter::linear, address::clamp_to_zero);
    constexpr sampler extend(coord::normalized, filter::linear, address::clamp_to_edge);
    float2 step = b.direction / float2(source.get_width(), source.get_height());
    float2 uv = frag.xy / u.targetSize;
    return half4(b.edge > 0.5f ? loom_blur_along(source, extend, uv, step, b) : loom_blur_along(source, clear, uv, step, b));
}

fragment half4 loom_pass_copy(float4 frag [[position]], constant LoomUniforms &u [[buffer(0)]], texture2d<half> source [[texture(0)]]) {
    constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge);
    return source.sample(s, frag.xy / u.targetSize);
}

vertex LoomInstanceVertex loom_instance_vertex(uint vid [[vertex_id]], uint iid [[instance_id]], constant LoomUniforms &u [[buffer(0)]], const device LoomInstanceData *instances [[buffer(1)]]) {
    LoomInstanceData d = instances[iid];
    float2 corner = float2(float(vid & 1), float(vid >> 1));
    float2 local = (corner - 0.5) * d.size * d.scale;
    float c = cos(d.rotation), s = sin(d.rotation);
    float2 p = d.center + float2(local.x * c - local.y * s, local.x * s + local.y * c);
    LoomInstanceVertex out;
    out.position = float4(p.x / u.size.x * 2.0 - 1.0, 1.0 - p.y / u.size.y * 2.0, 0, 1);
    out.uv = corner;
    out.cellUV = d.cellRect.xy + corner * d.cellRect.zw;
    out.opacity = d.opacity;
    out.cell = d.cell;
    out.index = float(iid);
    out.args = d.args;
    out.cellRect = d.cellRect;
    out.cellBox = d.cellBox;
    return out;
}

LOOM_INSTANCE(loom_atlas) {
    half4 texel = inputs.sample0(instance.cellUV);
    half4 tint = loom_color(u.args[0]);
    half4 color = u.args[0].w > 0 ? tint * texel.a : texel;
    return color * half(instance.opacity);
}

LOOM_INSTANCE(loom_quad) {
    half4 color = u.args[0].w > 0 ? loom_color(u.args[0]) : half4(1);
    return color * half(instance.opacity);
}
