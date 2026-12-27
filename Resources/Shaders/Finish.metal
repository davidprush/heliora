// From the linear HDR picture to the screen: bloom, the Sun's glare, hot air, eye adaptation and film response.

fragment float4 brightFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]]) {
    float2 px = 1.0 / float2(source.get_width(), source.get_height()); float3 sum = 0; float weight = 0;
    for (int i = 0; i < 4; i++) { float3 c = min(source.sample(clampSampler, in.uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb, 40.0); float w = 1 / (1 + max3(c.r, c.g, c.b)); sum += c * w; weight += w; }
    float3 c = sum / weight; float l = max3(c.r, c.g, c.b), knee = clamp(l - 0.65, 0.0, 0.7); return float4(c * max(knee * knee / 1.4, l - 1.0) / max(l, 1e-4), 1);
}

fragment float4 downFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]]) {
    float2 px = 1.0 / float2(source.get_width(), source.get_height()); float3 c = source.sample(clampSampler, in.uv).rgb * 4;
    for (int i = 0; i < 4; i++) c += source.sample(clampSampler, in.uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb;
    return float4(c / 8, 1);
}

fragment float4 upFragment(ScreenOut in [[stage_in]], texture2d<float> source [[texture(0)]]) {
    float2 px = 1.0 / float2(source.get_width(), source.get_height()); float3 c = source.sample(clampSampler, in.uv).rgb * 4;
    for (int i = 0; i < 4; i++) { c += source.sample(clampSampler, in.uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb; c += 2 * source.sample(clampSampler, in.uv + px * (i < 2 ? float2(i * 2 - 1, 0) : float2(0, i * 2 - 5))).rgb; }
    return float4(c / 16 * 0.82, 1);
}

/// What the last pass adds. All places are shares of the picture from the top left; sizes are in picture heights.
struct Post {
    float4 sun;                     // place of the Sun, its radius, strength of its glare
    float4 path[2];                 // hot gas: where it starts and where it ends
    float4 heat[2];                 // its half width at both ends, strength, seed
    float4 info;                    // width over height, seconds
    float4 cinema;                  // x: exposure gain, y: subtle radial DOF, z: vignette, w: letterbox
};
struct FinishOut { float4 position [[position]]; float2 uv; float glare [[flat]]; };

vertex FinishOut finishVertex(uint id [[vertex_id]], constant Post &post [[buffer(1)]], texture2d<float> scene [[texture(0)]]) {
    float2 p = float2((id << 1) & 2, id & 2); FinishOut o; o.position = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); o.glare = 0;
    if (post.sun.w > 0) {
        // How much of the Sun's disc is really in the picture. Hills, the hull and planets in front of it take the glare away.
        float seen = 0; for (int i = 0; i < 9; i++) { float2 at = post.sun.xy + float2(i % 3 - 1, i / 3 - 1) * max(post.sun.z * 0.45, 0.0008) * float2(1 / post.info.x, 1); if (all(at > 0) && all(at < 1)) { float3 c = scene.sample(clampSampler, at, level(0)).rgb; seen += smoothstep(0.6, 1.6, max3(c.r, c.g, c.b)); } }
        o.glare = post.sun.w * seen / 9;
    }
    return o;
}

fragment float4 finishFragment(FinishOut in [[stage_in]], constant Frame &frame [[buffer(0)]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]], texture3d<float> noiseMap [[texture(2)]], constant float4 &eye [[buffer(1)]], constant Post &post [[buffer(2)]]) {
    float2 uv = in.uv, tall = float2(post.info.x, 1), bent = 0;
    // Hot gas bends the light that comes through it.
    for (int i = 0; i < 2; i++) {
        float4 h = post.heat[i]; if (h.z <= 0) continue;
        float2 a = post.path[i].xy * tall, ab = post.path[i].zw * tall - a, p = uv * tall - a; float t = saturate(dot(p, ab) / max(dot(ab, ab), 1e-7)), wide = mix(h.x, h.y, t), d = length(p - ab * t) / wide; if (d > 2) continue;
        float2 q = p / max(h.y, 1e-4); float3 at = float3(q * 2.6 - normalize(ab + 1e-6) * post.info.y * 2.4, post.info.y * 0.9 + h.w);
        bent += (noise(noiseMap, at, 0.0).xy + 0.5 * noise(noiseMap, at * 2.3, 0.0).xy) * exp(-d * d * 1.6) * smoothstep(0.0, 0.10, t) * (1 - smoothstep(0.60, 1.0, t)) * h.z * min(wide, 0.05) * 0.055;
    }
    uv += bent / tall;
    float4 seen = scene.sample(clampSampler, uv);
    if (post.cinema.y > 0.005) {
        float dofMask = smoothstep(0.26, 0.72, length(in.uv - 0.5)) * post.cinema.y;
        float2 stepUV = (1.5 + 3.0 * dofMask) / float2(scene.get_width(), scene.get_height());
        float3 blurRGB = (scene.sample(clampSampler, uv + float2(stepUV.x, stepUV.y)).rgb
                        + scene.sample(clampSampler, uv + float2(-stepUV.x, stepUV.y)).rgb
                        + scene.sample(clampSampler, uv + float2(stepUV.x, -stepUV.y)).rgb
                        + scene.sample(clampSampler, uv + float2(-stepUV.x, -stepUV.y)).rgb) * 0.25;
        seen.rgb = mix(seen.rgb, blurRGB, dofMask * 0.65);
    }
    float3 c = seen.rgb + bloom.sample(clampSampler, uv).rgb * frame.shipState.w;
    if (in.glare > 0) {
        // Light of the Sun scattered in the eye: chromatic-safe narrow core + soft optical halation veil.
        float r = max(length((in.uv - post.sun.xy) * tall) - post.sun.z, 0.0);
        float halo = exp(-pow((r - 0.14) / 0.055, 2.0)) * 0.032;
        c += (float3(1.0, 0.88, 0.70) * 0.56 / (1 + pow(r * 46, 2.0)) + float3(1.0, 0.74, 0.50) * 0.092 / (1 + pow(r * 7, 2.0)) + float3(0.96, 0.84, 0.72) * halo) * smoothstep(1.15, 0.35, r) * in.glare * frame.shipState.w;
    }
    // Optional cockpit canopy glass frost (cryogenic worlds) & thermal micro-reflections (atmospheric entry).
    if (post.info.z > 0.01 || post.info.w > 0.01) {
        float edge = smoothstep(0.32, 0.74, length(in.uv - 0.5));
        float crystal = 0.55 + 0.45 * noise(noiseMap, float3(in.uv * 16.0, 0.35), 0.0).x;
        c += float3(0.58, 0.78, 0.96) * edge * crystal * post.info.z * 0.14;
        c += float3(1.0, 0.46, 0.18) * edge * (0.6 + 0.4 * crystal) * post.info.w * 0.11;
    }
    c *= frame.options.z * eye.x * max(post.cinema.x, 0.2);
    float2 q = in.uv - 0.5; c *= 1 - post.cinema.z * dot(q, q); c = max(mix(float3(dot(c, float3(0.2126, 0.7152, 0.0722))), c, 1.14), 0.0);
    c = filmic(c); c = select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    // Alpha lets portraits sit on any background: solid where a body is, and as strong as the light elsewhere.
    if (post.cinema.w > 0.001 && (in.uv.y < post.cinema.w || in.uv.y > 1.0 - post.cinema.w)) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }
    float a = saturate(max(seen.a, max3(c.r, c.g, c.b)));
    return float4(c + (hash12(in.position.xy) - 0.5) / 255.0 * a, a);
}
