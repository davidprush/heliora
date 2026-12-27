// The sky beyond the Solar System: the Milky Way, the stars of the catalogue and the deep-sky objects.
// Directions use the axes of the simulator: J2000, x to the equinox, z to the pole of the ecliptic.

/// What is left of faint light beside a bright world. The eye adapts to the brightest thing in view, and light scatters around its edge.
static float veil(constant Frame &frame, float3 d) {
    if (frame.sky.x <= 0) return 1;
    // The angle to the glare, by a short form of acos that is right to 3% within a quarter turn.
    float side = max(1 - dot(d, frame.glare.xyz), 0.0), gap = max(sqrt(2 * side) * (1 + side / 12) - frame.glare.w, 0.0);
    return 1 / (1 + frame.sky.x * (0.35 + 2.6 * exp(-gap * 13) + 0.9 * exp(-gap * 3.5)));
}

// MARK: - Milky Way

static float hump(float x, float middle, float width) { x = (x - middle) / width; return exp(-x * x); }
/// The same for a galactic longitude in degrees, which goes round.
static float bump(float l, float middle, float width) { float x = l - middle; x -= 360 * round(x / 360); x /= width; return exp(-x * x); }

/// Paints the Milky Way once, as the six faces of a cube. The band, the bulge, the Great Rift and the dark clouds sit at their galactic places. The fine structure is modelled.
kernel void skyFaces(uint3 id [[thread_position_in_grid]], texturecube<float, access::write> out [[texture(0)]], texture3d<float> noiseMap [[texture(1)]], constant float4 *axes [[buffer(0)]]) {
    float2 a = (float2(id.xy) + 0.5) / float(out.get_width()) * 2 - 1;
    float3 faces[6] = { float3(1, -a.y, -a.x), float3(-1, -a.y, a.x), float3(a.x, 1, a.y), float3(a.x, -1, -a.y), float3(a.x, -a.y, 1), float3(-a.x, -a.y, -1) }, d = normalize(faces[id.z]);
    float3 g = float3(dot(d, axes[0].xyz), dot(d, axes[1].xyz), dot(d, axes[2].xyz));
    float l = atan2(g.y, g.x) * 180 / M_PI_F, b = asin(clamp(g.z, -1.0, 1.0)) * 180 / M_PI_F;
    float soft = 0, grain = 0, dust = 0, w = 0.5, f = 1;
    for (int i = 0; i < 6; i++) {
        soft += noise(noiseMap, g * 6 * f + float(i) * 3.71, 0.0).w * w; grain += noise(noiseMap, g * 21 * f + 7.3 + float(i) * 2.17, 0.0).w * w; dust += noise(noiseMap, (g * 10 + 3) * f + float(i) * 3.71, 0.0).w * w;
        w *= 0.60; f *= 2.03;
    }
    // Light along the band: the bulge, then the clouds of Scutum, Cygnus, Cassiopeia, Carina and Centaurus. The side away from the middle is faint.
    float along = 0.22 + 0.62 * bump(l, 0, 34) + 0.34 * bump(l, 27, 12) + 0.40 * bump(l, 76, 17) + 0.12 * bump(l, 115, 26) + 0.46 * bump(l, 288, 15) + 0.30 * bump(l, 312, 18) + 0.20 * bump(l, 335, 16) + 0.09 * bump(l, 260, 22);
    float middle = -0.6 + 1.6 * bump(l, 78, 24) - 1.2 * bump(l, 285, 24) + 2.2 * soft, width = 5.0 + 3.0 * bump(l, 0, 40) + 1.6 * bump(l, 76, 22) + 2.4 * bump(l, 180, 70);
    float band = along * (0.70 * hump(b, middle, width) + 0.30 * exp(-abs(b - middle) / (width * 1.9))) * (1 + 1.15 * soft + 0.65 * grain);
    float bulge = exp(-length(float2((l) / 11.5, (b + 1.8) / 6.4)) * 1.35);
    float clouds = 0.55 * bump(l, 13.5, 1.8) * hump(b, -1.6, 1.1) + 0.55 * bump(l, 1.5, 4.0) * hump(b, -3.6, 2.2) + 0.42 * bump(l, 27, 4.0) * hump(b, -2.6, 2.0) + 0.30 * bump(l, 73, 6.0) * hump(b, 2.0, 2.4) + 0.26 * bump(l, 287, 3.5) * hump(b, -0.7, 1.4);
    // The Great Rift leaves the plane in Cygnus, runs above it past Aquila and opens wide in Ophiuchus.
    float line = 0.4 + 2.6 * bump(l, 34, 26) + 3.4 * bump(l, 8, 11) + 1.0 * bump(l, 78, 14), reach = 1.5 + 1.8 * bump(l, 30, 26) + 3.6 * bump(l, 6, 13);
    float rift = (0.96 * bump(l, 24, 46) + 0.55 * bump(l, 338, 28) + 0.40 * bump(l, 82, 14)) * hump(b + dust * 3.2, line, reach);
    // A thin broken lane lies along the plane all the way round.
    float lane = 0.56 * hump(b + dust * 6.0 + soft * 2.0, -0.1, 1.5) * smoothstep(-0.25, 0.25, dust + 0.10) * (0.35 + 0.65 * saturate(along));
    float spots = 0.92 * bump(l + dust * 1.5, 302.5, 3.2) * hump(b + grain, -0.4, 2.4) + 0.75 * bump(l + dust * 3, 92, 4.5) * hump(b + dust * 2, 2.6, 2.4) + 0.65 * bump(l + dust * 3, 0, 3.0) * hump(b + dust * 2, 6.5, 2.2) + 0.35 * bump(l + dust * 4, 170, 9) * hump(b + dust * 5, -13, 5);
    float dark = saturate(1 - rift * (0.78 + 0.9 * dust)) * (1 - lane) * saturate(1 - spots) * (1 - 0.55 * smoothstep(0.10, 0.42, dust) * hump(b, 0, 7));
    float warm = saturate(bulge * 1.5 + 0.55 * bump(l, 0, 40)), light = max((band + 0.95 * bulge * (1 + 0.5 * soft) + clouds * (1 + 0.8 * grain)) * dark, 0.0);
    float3 color = float3(0.00055, 0.00080, 0.00150) + light * mix(float3(0.056, 0.064, 0.082), float3(0.104, 0.084, 0.062), warm);
    // Dust reddens what still shines through it.
    color *= mix(float3(1), float3(1.10, 0.95, 0.80), saturate((1 - dark) * 1.2) * hump(b, 0, 9));
    color += float3(0.034, 0.0085, 0.014) * (0.8 * bump(l, 287.4, 1.2) * hump(b, -0.7, 0.9) + 0.35 * bump(l, 85, 2.0) * hump(b, -0.8, 1.6) + 0.25 * bump(l, 7, 1.3) * hump(b, -1.6, 0.9)) * (1 + grain);
    out.write(float4(color * 64, 1), id.xy, id.z);
}

fragment float4 skyFragment(ScreenOut in [[stage_in]], constant Frame &frame [[buffer(0)]], texturecube<float> sky [[texture(18)]]) {
    float2 s = float2(in.uv.x * 2 - 1, 1 - in.uv.y * 2);
    float3 d = normalize(frame.forward.xyz + s.x * frame.right.w * frame.right.xyz + s.y * frame.up.w * frame.up.xyz);
    return float4(sky.sample(clampSampler, d).rgb * (frame.options.y * veil(frame, d) * pow(0.05, frame.sky.z) / 64), 1);
}

// MARK: - Stars of the catalogue

struct Star { float4 direction; float4 color; };        // w: V magnitude

vertex SpriteOut starVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Star *stars [[buffer(1)]]) {
    Star s = stars[instance]; SpriteOut o;
    float2 c = float2(id & 1, id >> 1) * 2 - 1;
    // Most stars are outside the picture, and need no more work.
    float4 p = frame.viewProjection * float4(s.direction.xyz, 1);
    if (p.w <= 0 || max(abs(p.x), abs(p.y)) > p.w * 1.08) { o.position = float4(2, 2, 2, 1); o.uv = c; o.color = 0; o.shape = 1; o.size = 0; return o; }
    // A telescope gathers more light, so faint stars stand out.
    float flux = pow(10.0, -0.4 * (s.direction.w - 3.2 * frame.sky.z)), strength = min(5.6 * pow(flux, 0.5), 11.0), core = min(0.84 + 1.15 * pow(flux, 0.32), 3.0) * (1 + 0.6 * frame.sky.z), size = (core * 2.2 + min(11 * pow(flux, 0.4), 19.0)) * frame.sky.y;
    // Glare hides faint stars first.
    float hidden = veil(frame, s.direction.xyz); strength *= frame.options.y * mix(hidden * hidden, hidden, saturate(flux * 3));
    bool shown = strength > 0.004;
    p.z = 0; p.xy += c * size * frame.viewport.zw * p.w;
    o.position = shown ? p : float4(2, 2, 2, 1);
    // The shape holds how much of the sprite the bright middle fills.
    o.uv = c; o.color = s.color.rgb * strength; o.shape = core * frame.sky.y / size; o.size = size;
    return o;
}
fragment float4 starFragment(SpriteOut in [[stage_in]]) {
    float r = length(in.uv);
    float edge = saturate(1 - r), x = r / in.shape;
    // A sharp middle, and a soft glow in the star's own colour around the bright ones.
    return float4(in.color * (exp(-x * x) + 0.085 * exp(-r * 4.0) * edge * saturate(length(in.color) * 0.5)) * saturate(edge * 4), 0);
}

// MARK: - Deep-sky objects

struct DeepSky {
    float4 direction;               // w: half the long width in radians
    float4 longAxis, shortAxis;     // w: short width / long width; shape
    float4 look;                    // arms, core, dust lanes, blue stars
    float4 more;                    // roundness, empty middle, variant, strength
};
struct DeepOut { float4 position [[position]]; float2 q; uint id [[flat]]; float light [[flat]]; };

constant float deepReach = 1.4;

vertex DeepOut deepSkyVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant DeepSky *objects [[buffer(1)]]) {
    constant DeepSky &s = objects[instance]; DeepOut o;
    float2 c = float2(id & 1, id >> 1) * 2 - 1; float r = tan(s.direction.w) * deepReach;
    float4 p = frame.viewProjection * float4(s.direction.xyz + s.longAxis.xyz * c.x * r + s.shortAxis.xyz * c.y * r, 1);
    p.z = 0;
    o.position = p; o.q = c * deepReach; o.id = instance; o.light = s.more.w * frame.options.y * veil(frame, s.direction.xyz);
    return o;
}

static float3 random3(int2 cell, int layer) {
    uint h = uint(cell.x + 4096) * 73856093u ^ uint(cell.y + 4096) * 19349663u ^ uint(layer + 1) * 83492791u;
    h ^= h >> 13; h *= 0x5bd1e995u; h ^= h >> 15; uint k = h * 1664525u + 1013904223u, m = k * 1664525u + 1013904223u; k ^= k >> 16; m ^= m >> 16;
    return float3(h & 0xFFFFFF, k & 0xFFFFFF, m & 0xFFFFFF) / float(0xFFFFFF);
}
/// Modelled members of a cluster. The chance of a star in each cell follows the density that the callers work out for its place.
static float3 members(float2 q, float pixel, float scale, int layer, float rc, float crowd, float blue, bool twin) {
    float2 g = q * scale; int2 cell = int2(floor(g)); float3 h = random3(cell, layer);
    float2 at = (float2(cell) + 0.22 + 0.56 * h.xy) / scale, from = twin ? float2(abs(at.x) - 0.46, at.y) : at;
    float R = length(from) / rc, chance = crowd / pow(1 + R * R, 1.5), size = max(pixel * 0.95, 0.0016), fade = saturate(1.6 - size * scale * 4);
    if (h.z > chance || fade <= 0) return 0;
    float3 more = random3(cell, layer + 40); float d = length(q - at) / size, bright = 0.12 + 1.5 * pow(more.x, 4.0);
    float3 tint = more.y < blue ? float3(0.66, 0.80, 1.0) : more.y < blue + 0.2 ? float3(1.0, 0.95, 0.88) : float3(1.0, 0.74, 0.48);
    return tint * bright * exp(-d * d) * fade * smoothstep(1.35, 1.0, length(q));
}

static float3 galaxy(float2 q, float ratio, constant DeepSky &s, texture3d<float> t) {
    float inc = s.more.x > 0 ? s.more.x : ratio, side = q.y < 0 ? 1.0 : 0.55; float2 d = float2(q.x, q.y / inc); float r = length(d), a = atan2(d.y, d.x), seed = s.look.x * 31 + s.look.y * 17;
    float warp = fbm(t, float3(d * 2.6, seed), 4, 0.55).w, fine = fbm(t, float3(d * 9, seed + 5), 4, 0.6).w;
    float R = length(float2(q.x, q.y / mix(inc, 1.0, 0.55))), bulge = s.look.y * (1.25 * exp(-R * R * 260) + 0.85 * exp(-R * 13));
    float turn = mix(4.8, 2.5, s.look.x), phase = 2 * (a - log(max(r, 0.03)) * turn) + warp * 2.4, arm = pow(0.5 + 0.5 * cos(phase), 1.7), behind = pow(0.5 + 0.5 * cos(phase + 1.25), 3.0);
    float disc = 0.95 * exp(-r * 2.7) * smoothstep(1.25, 0.60, r), body = disc * mix(1.0, 0.25 + 1.55 * arm, s.look.x) * (0.85 + 1.0 * fine);
    float dust = s.look.z * side * saturate(behind * 1.1 + 1.6 * fine - 0.15) * smoothstep(0.05, 0.22, r) * smoothstep(1.1, 0.5, r);
    if (s.more.z > 1.5) dust += 0.9 * hump(R, 0.17, 0.055) * smoothstep(-0.05, 0.08, -q.y);
    float blue = saturate(s.look.w * smoothstep(0.06, 0.62, r) * (0.7 + 0.6 * arm));
    float3 color = body * mix(float3(1.0, 0.83, 0.63), float3(0.62, 0.76, 1.05), blue) + bulge * float3(1.0, 0.84, 0.62);
    color *= saturate(1 - dust * float3(0.72, 0.86, 1.0));
    // Star-forming regions along the arms.
    color += float3(1.0, 0.36, 0.52) * disc * s.look.x * arm * smoothstep(0.16, 0.42, fbm(t, float3(d * 13, seed + 11), 3, 0.5).w) * 1.1;
    if (s.more.z > 0.5 && s.more.z < 1.5) {
        // The companion of the Whirlpool, at its true place.
        float2 c = q - float2(-0.657, -0.416); float far = length(c);
        color += float3(1.0, 0.84, 0.64) * (0.95 * exp(-far * far * 420) + 0.42 * exp(-far * 17) * (1 + 0.8 * fine));
        color += float3(0.75, 0.80, 0.95) * 0.13 * exp(-far * 5.5) * (1 + 1.2 * warp + 0.8 * fine);
    }
    return max(color, 0);
}

static float3 edgeOn(float2 q, constant DeepSky &s, texture3d<float> t) {
    float n = fbm(t, float3(q * 6, 2.0), 4, 0.6).w;
    if (s.more.z > 0.5) {
        // M82: a mottled disc with gas streaming out of its middle.
        float disc = exp(-abs(q.x) * 2.5) * exp(-q.y * q.y / 0.030) * smoothstep(1.15, 0.7, abs(q.x)), dust = s.look.z * smoothstep(0.02, 0.30, fbm(t, float3(q.x * 5 + q.y * 9, q.y * 5, 7.0), 4, 0.6).w);
        float3 color = disc * (1 + 1.2 * n) * (1 - dust) * mix(float3(1.0, 0.90, 0.76), float3(0.72, 0.82, 1.0), smoothstep(0.2, 0.7, abs(q.x)));
        float wind = exp(-q.x * q.x / (0.018 + 0.10 * q.y * q.y)) * exp(-abs(q.y) * 5.2) * smoothstep(0.03, 0.10, abs(q.y)), thread_ = 1 - abs(fbm(t, float3(q.x * 13, q.y * 4.5, 3.0), 4, 0.6).w) * 3.2;
        return color * 1.15 + float3(1.0, 0.24, 0.22) * wind * saturate(thread_) * 1.5;
    }
    float R = length(float2(q.x, q.y * 1.35)), glow = s.look.y * (1.1 * exp(-R * R * 190) + 0.95 * exp(-R * 6.0));
    float disc = 0.75 * exp(-q.y * q.y / 0.0042) * exp(-abs(q.x) * 1.7) * smoothstep(1.08, 0.9, abs(q.x)), edge = sqrt(max(0.0, 1 - q.x * q.x / 0.86));
    float lane = s.look.z * hump(q.y, 0.062 * edge + 0.008 * n, 0.026) * smoothstep(0.93, 0.86, abs(q.x)) + 0.35 * hump(q.y, -0.055 * edge, 0.018) * smoothstep(0.30, 0.6, abs(q.x)) * smoothstep(0.93, 0.86, abs(q.x));
    return (glow * float3(1.0, 0.88, 0.70) + disc * float3(1.0, 0.92, 0.80)) * saturate(1 - lane * float3(0.86, 0.94, 1.0));
}

static float3 elliptical(float2 q, float ratio, constant DeepSky &s, texture3d<float> t) {
    float R = length(float2(q.x, q.y / ratio)), light = (1.7 * exp(-4.4 * pow(R, 0.48)) + 0.8 * s.look.y * exp(-R * R * 300)) * smoothstep(1.35, 0.5, R); float3 color = light * float3(1.0, 0.86, 0.66);
    if (s.more.z > 1.5) {
        // Centaurus A: a warped belt of dust from a swallowed galaxy, with young stars along it.
        float n = fbm(t, float3(q * 6, 4.0), 5, 0.6).w, x = q.x + 0.05 * sin(q.y * 5.5) + 0.05 * n, belt = hump(x, 0.0, 0.085 + 0.05 * abs(q.y)) * smoothstep(0.82, 0.42, abs(q.y)), gap = smoothstep(0.03, 0.30, n + 0.10);
        color *= 1 - belt * (0.70 + 0.28 * gap) * float3(0.86, 0.95, 1.0);
        color += (float3(0.45, 0.62, 1.0) * smoothstep(0.10, 0.34, fbm(t, float3(q * 17, 9.0), 3, 0.5).w) + float3(0.9, 0.25, 0.3) * smoothstep(0.16, 0.36, fbm(t, float3(q * 14, 1.0), 3, 0.5).w)) * hump(abs(x), 0.075, 0.03) * smoothstep(0.7, 0.3, abs(q.y)) * 0.5;
    } else if (s.more.z > 0.5) {
        // The jet of M87.
        float2 axis = float2(-0.707, 0.707); float along = dot(q, axis), off = dot(q, float2(axis.y, -axis.x));
        color += float3(0.55, 0.75, 1.1) * 0.75 * smoothstep(0.0, 0.015, along) * smoothstep(0.10, 0.06, along) * exp(-off * off / 0.000022) * (0.6 + 0.4 * cos(along * 260));
    }
    return color;
}

static float3 satellite(float2 q, float ratio, constant DeepSky &s, texture3d<float> t) {
    float n = fbm(t, float3(q * 3.2, 1.0 + s.more.z * 9), 5, 0.6).w, fine = fbm(t, float3(q * 12, 6.0 + s.more.z * 9), 5, 0.65).w;
    float3 color;
    if (s.more.z > 0.5) {
        // The Small Cloud: brightest in its southern half, with a wing to the east.
        float2 c = q + float2(0.16, 0.0); float R = length(float2(c.x * (c.x > 0 ? 0.92 : 1.5), c.y / (0.62 + 0.18 * c.x)));
        color = (0.95 * exp(-R * R * 5.5) + 0.24 * exp(-R * 3.0)) * (1 + 1.2 * n + 0.8 * fine) * float3(0.86, 0.90, 1.0);
    } else {
        // The Large Cloud: a broad bar, one loose arm and many nurseries.
        float2 k = float2(cos(0.92), -sin(0.92)), b = float2(dot(q, k), dot(q, float2(-k.y, k.x))); b.y += 0.10 * b.x * b.x - 0.03;
        float R = length(float2(q.x, q.y / ratio)), bar = exp(-b.x * b.x / 0.105 - b.y * b.y / 0.017), arm = hump(R + 0.10 * n, 0.52, 0.17) * (0.55 + 0.45 * cos(atan2(q.y, q.x) - 0.5));
        color = (0.66 * bar * (1 + 1.1 * n + 0.7 * fine) * float3(1.0, 0.90, 0.78) + (0.42 * exp(-R * 2.7) + 0.24 * arm) * (1 + 1.4 * n + 0.9 * fine) * float3(0.76, 0.86, 1.05)) * smoothstep(1.35, 0.75, R);
        color += float3(1.0, 0.34, 0.48) * 0.50 * smoothstep(0.24, 0.46, fbm(t, float3(q * 9, 21.0), 3, 0.5).w) * exp(-R * 1.7) * smoothstep(1.2, 0.7, R);
    }
    return max(color, 0);
}

static float3 globular(float2 q, float ratio, float pixel, constant DeepSky &s) {
    q.y /= ratio; float rc = mix(0.24, 0.07, saturate(s.look.y)), R = length(q), glow = 0.60 / pow(1 + R * R / (rc * rc), 1.35) * smoothstep(1.4, 0.5, R);
    float3 color = glow * float3(1.0, 0.90, 0.74), stars = 0;
    for (int i = 0; i < 4; i++) stars += members(q, pixel, 13 * pow(1.75, float(i)), i, rc * 2.3, 0.95, 0.22, false);
    return color + stars * 0.85;
}

static float3 openCluster(float2 q, float pixel, constant DeepSky &s) {
    bool twin = s.more.z > 0.5; float3 stars = 0; float2 at = twin ? float2(abs(q.x) - 0.46, q.y) : q;
    for (int i = 0; i < 4; i++) stars += members(q, pixel, 6.5 * pow(1.7, float(i)), i + 10, twin ? 0.26 : 0.46, 0.20 + 0.24 * s.look.y, s.look.w, twin);
    return stars * 1.15 + float3(0.72, 0.80, 1.0) * 0.045 * exp(-dot(at, at) * (twin ? 16 : 5));
}

static float3 nebula(float2 q, float ratio, constant DeepSky &s, texture3d<float> t) {
    int kind = int(s.more.z + 0.5); float seed = s.look.y * 23 + s.look.z * 11 + s.more.z * 5; float2 e = float2(q.x, q.y / ratio);
    float2 bend = float2(fbm(t, float3(e * 1.7, seed), 3, 0.5).w, fbm(t, float3(e * 1.7, seed + 13), 3, 0.5).w);
    float n = fbm(t, float3(e * 2.4 + bend * 1.5, seed + 3), 6, 0.6).w, fine = fbm(t, float3(e * 8 + bend * 2, seed + 7), 5, 0.62).w, R = length(e + bend * 0.32), threads = 1 - saturate(abs(fbm(t, float3(e * 4.2 + bend * 2, seed + 17), 5, 0.6).w) * 4.5);
    float shape = smoothstep(1.02, 0.10, R), dark = s.look.z * smoothstep(0.02, 0.34, fbm(t, float3(e * 3.1 - bend * 1.2, seed + 29), 5, 0.62).w), core = s.look.y * exp(-dot(e, e) * 13);
    float3 red = float3(1.0, 0.27, 0.34), color;
    if (kind == 5) {
        // North America with its gulf, and the Pelican to the west. North is +x and east is +y.
        float2 p = q + bend * 0.20; float land = smoothstep(0.10, -0.10, length((p - float2(0.24, 0.20)) / float2(1.05, 1.0)) - 0.44), neck = smoothstep(0.09, -0.05, length(float2(max(abs(p.x + 0.34) - 0.32, 0.0), p.y - 0.12 - 0.18 * (p.x + 0.3))) - (0.13 + 0.16 * (p.x + 0.66)));
        float gulf = smoothstep(0.10, -0.12, length((p - float2(-0.22, -0.20)) / float2(1.0, 0.85)) - 0.20), bird = 0.75 * smoothstep(0.14, -0.10, length((p - float2(0.18, -0.62)) / float2(1.2, 0.8)) - 0.20);
        shape = max(max(land, neck * 0.95) * (1 - gulf), bird); color = red * shape * (0.42 + 0.75 * n + 0.40 * threads + 0.3 * fine) * (1 - 0.75 * dark);
        return max(color, 0) * 0.95;
    }
    float light = shape * (0.42 + 0.95 * n + 0.45 * fine + 0.30 * threads * shape);
    if (s.more.y > 0) { float inside = length(e + bend * 0.12); light = light * smoothstep(s.more.y * 0.45, s.more.y * 1.15, inside) + 0.42 * hump(inside, s.more.y * 1.35, 0.17) * (1 + 1.3 * n); light *= 1 - 0.6 * dark * smoothstep(0.3, 0.6, inside); }
    if (kind == 2) { float2 p = q + bend * 0.12; light = 0.55 * light + 1.25 * exp(-p.y * p.y / 0.020 - p.x * p.x / 0.16) * (1 + 0.9 * fine) + 0.8 * hump(length(p - float2(0.42, 0.17)), 0.17, 0.055) * step(0.30, p.x); }
    if (kind == 4) {
        // The dark V that splits the Carina Nebula south of its bright middle.
        float2 p = q + bend * 0.10; float v = min(abs(p.y - 0.62 * (p.x + 0.02)), abs(p.y + 0.75 * (p.x + 0.02))); dark = max(dark, 0.92 * hump(v, 0.0, 0.055) * smoothstep(0.10, -0.08, p.x) * smoothstep(-0.75, -0.25, p.x));
    }
    if (kind == 1) {
        // Three pillars of dust in front of the glow.
        for (int i = 0; i < 3; i++) { float2 p = q - float2(0.02 - 0.05 * float(i), -0.09 + 0.085 * float(i)); p.y += 0.02 * sin(p.x * 26 + float(i)) + 0.25 * p.x; dark = max(dark, 0.95 * smoothstep(0.030, 0.012, abs(p.y) * (1 + 2 * p.x)) * smoothstep(0.10 + 0.03 * float(i), 0.04, p.x) * smoothstep(-0.30, -0.14, p.x)); }
    }
    if (kind == 3) {
        // The Trifid: three dark lanes that meet in the red part, and a blue cloud north of it.
        float2 p = q + float2(0.10, 0) + bend * 0.10; float r = length(p), a = atan2(p.y, p.x) + 0.3 * bend.x, cut = 1; for (int i = 0; i < 3; i++) { float x = a - 0.5 - 2.094 * float(i); x -= 2 * M_PI_F * round(x / (2 * M_PI_F)); cut = min(cut, abs(x) * r); }
        float rosy = smoothstep(0.52, 0.30, r + 0.2 * n) * (0.62 + 0.9 * fine) * (1 - 0.93 * smoothstep(0.055, 0.02, cut) * smoothstep(0.03, 0.09, r)), b = length(q - float2(0.50, 0.03) + bend * 0.2);
        return max(red * rosy * 1.1 + float3(1.0, 0.72, 0.70) * 0.5 * exp(-r * r * 60) + float3(0.30, 0.50, 1.0) * (0.62 * exp(-b * b * 9) + 0.16 * smoothstep(1.0, 0.3, length(q))) * (0.8 + 0.9 * n), 0);
    }
    color = red * max(light, 0.0) + mix(float3(1.0, 0.55, 0.52), float3(0.80, 0.92, 0.95), saturate(core * 1.3)) * core * (1.0 + 1.1 * fine);
    return max(color * (1 - dark * 0.92), 0);
}

static float3 planetary(float2 q, float ratio, constant DeepSky &s, texture3d<float> t) {
    int kind = int(s.more.z + 0.5); float2 e = float2(q.x, q.y / ratio); float R = length(e), a = atan2(e.y, e.x), n = fbm(t, float3(e * 3.4, 3.0 + float(kind)), 5, 0.6).w, rays = noise(t, float3(cos(a) * 9, sin(a) * 9, R * 1.6)).w;
    float3 teal = float3(0.30, 0.86, 0.86), rust = float3(1.0, 0.30, 0.22), color;
    if (kind == 1) {
        // The apple core: two bright lobes on the short axis of a dimmer ellipse.
        float lobes = smoothstep(0.18, 0.80, abs(e.y) / max(R, 0.02)), body = smoothstep(1.02, 0.72, R);
        color = teal * body * (0.22 + 0.60 * lobes) * (1 + 0.8 * n) + rust * 0.80 * hump(R, 0.86, 0.10) * lobes * (1 + 1.2 * n) + float3(0.9, 0.6, 0.6) * 0.30 * hump(e.y + e.x * 0.25 + 0.1 * n, 0.0, 0.10) * body;
    } else {
        float hole = s.more.y, ring = hump(R, hole + 0.08, 0.17), out = hump(R, hole + 0.24, 0.15);
        color = teal * (0.70 * ring + 0.22 * smoothstep(hole + 0.1, 0.0, R)) * (1 + 0.5 * n) + rust * (0.95 * out + 0.10 * smoothstep(1.35, 0.8, R) * step(hole, R)) * (1 + 0.9 * n + (kind == 2 ? 1.5 * rays : 0.3 * rays)) + float3(1.0, 0.82, 0.35) * 0.35 * hump(R, hole + 0.16, 0.08);
    }
    // The hot star that lit the gas.
    float px = fwidth(q.x); return max(color, 0) + float3(0.8, 0.9, 1.0) * 0.9 * exp(-dot(q, q) / max(px * px * 1.6, 0.00004));
}

static float3 remnant(float2 q, float ratio, float pixel, texture3d<float> t) {
    // A small picture leaves out the finest threads, which would only flicker.
    int fine = pixel > 0.007 ? 2 : pixel > 0.004 ? 3 : 5;
    float2 e = float2(q.x, q.y / ratio); float2 bend = float2(fbm(t, float3(e * 2.0, 1.0), 3, 0.5).w, fbm(t, float3(e * 2.0, 8.0), 3, 0.5).w);
    float R = length(e + bend * 0.40), body = smoothstep(1.0, 0.45, R), n = fbm(t, float3(e * 3.5, 5.0), 5, 0.6).w;
    float a = 1 - saturate(abs(fbm(t, float3(e * 2.6 + bend * 2.6, 2.0), fine, 0.62).w) * 7), b = 1 - saturate(abs(fbm(t, float3(e * 4.2 - bend * 3, 12.0), min(fine, 4), 0.6).w) * 7);
    return max(float3(0.62, 0.74, 1.0) * body * (0.42 + 0.7 * n) + (float3(1.0, 0.42, 0.20) * a * a + float3(0.75, 0.80, 0.38) * 0.6 * b * b) * smoothstep(1.06, 0.62, R) * (0.55 + 0.45 * smoothstep(0.1, 0.8, R)), 0);
}

/// Messier 42 and 43. North is +x and east is +y, in units of 42.5 arcminutes.
static float3 orion(float2 q, texture3d<float> t) {
    float2 bend = float2(fbm(t, float3(q * 2.2, 1.0), 4, 0.55).w, fbm(t, float3(q * 2.2, 9.0), 4, 0.55).w), p = q + bend * 0.10;
    float n = fbm(t, float3(q * 4 + bend * 2, 3.0), 6, 0.62).w, fine = fbm(t, float3(q * 12 + bend * 3, 6.0), 5, 0.62).w, r = length(p), threads = 1 - saturate(abs(fbm(t, float3(q * 6 + bend * 3, 14.0), 5, 0.6).w) * 5);
    // Two wings sweep south from the bright heart and close a faint loop.
    float2 c = (p - float2(-0.33, 0.02)) / float2(0.46, 0.40); float loop = length(c), wings = hump(loop, 0.86, 0.23) * (0.42 + 0.58 * smoothstep(-0.8, 0.9, c.x)), inside = smoothstep(1.0, 0.3, loop);
    float heart = exp(-r * r * 60), fan = exp(-r * 6.2) * (0.75 + 0.6 * smoothstep(0.1, -0.3, p.x));
    // The dark bay reaches in from the north-east and stops short of the Trapezium.
    float2 bay = p + bend * 0.16 - float2(0.105, 0.075); float mouth = smoothstep(0.15, 0.01, length(float2(bay.x * 1.25 - bay.y * 0.35, max(abs(bay.y - 0.07) - 0.10, 0.0))));
    float3 color = float3(1.0, 0.36, 0.44) * (0.52 * wings + 0.95 * fan) * (1 + 1.1 * n + 0.5 * fine + 0.4 * threads) + float3(0.42, 0.50, 0.86) * 0.24 * inside * (1 + 1.5 * n) + float3(0.92, 0.95, 0.86) * 1.35 * heart * (1 + 0.8 * fine + 0.5 * threads);
    color += float3(0.75, 0.24, 0.32) * 0.10 * smoothstep(1.2, 0.2, r) * (1 + 1.8 * n);
    color *= 1 - 0.78 * mouth * (1 - 0.5 * heart);
    // Messier 43, cut off by a lane of dust.
    float2 m = q - float2(0.19, 0.045) + bend * 0.05; float round = length(m); color += float3(1.0, 0.45, 0.52) * 0.72 * smoothstep(0.105, 0.03, round) * (1 + fine) * (1 - 0.8 * smoothstep(0.02, 0.05, m.y));
    // The reflection nebula to the north.
    float2 k = q - float2(0.72, 0.03) + bend * 0.12; color += float3(0.36, 0.50, 1.0) * 0.26 * exp(-dot(k, k) * 26) * (1 + 1.4 * n);
    // The four stars of the Trapezium.
    float px = max(fwidth(q.x), 0.0009); float2 four[4] = { float2(-0.0008, 0.0008), float2(0.0035, -0.0030), float2(0.0036, 0.0036), float2(0.0062, 0.0004) };
    for (int i = 0; i < 4; i++) { float2 o = q - four[i] * 1.6; color += float3(0.85, 0.92, 1.1) * (i == 0 ? 1.5 : 0.9) * exp(-dot(o, o) / (px * px * 1.4)); }
    return max(color, 0);
}

/// The dust around the Pleiades, lit by the bright stars at their catalogue places. North is +x and east is +y, in units of 55 arcminutes.
static float3 pleiades(float2 q, float pixel, texture3d<float> t) {
    float3 stars[7] = { float3(-0.013, 0.120, 1.0), float3(-0.069, 0.539, 0.45), float3(-0.004, -0.529, 0.62), float3(0.274, -0.292, 0.85), float3(-0.184, -0.168, 1.15), float3(0.382, -0.445, 0.45), float3(0.022, 0.545, 0.25) };
    float2 bend = float2(fbm(t, float3(q * 2.5, 1.0), 4, 0.55).w, fbm(t, float3(q * 2.5, 9.0), 4, 0.55).w);
    // Fine streaks run across the cluster, as the dust drifts past.
    float2 u = float2(q.x * 0.82 + q.y * 0.57, q.y * 0.82 - q.x * 0.57); float streak = fbm(t, float3(u.x * 26 + bend.x * 5, u.y * 4 + bend.y * 3, 3.0), 5, 0.62).w, n = fbm(t, float3(q * 5 + bend * 2, 6.0), 5, 0.6).w, light = 0;
    for (int i = 0; i < 7; i++) { float r = length(q - stars[i].xy + bend * 0.04); light += stars[i].z * (0.55 * exp(-r * 11) + 0.20 * exp(-r * 4.6)); }
    float3 color = float3(0.34, 0.54, 1.0) * light * max(0.75 + 0.42 * streak + 0.55 * n, 0.0) * smoothstep(1.35, 0.8, length(q)), faint = 0;
    for (int i = 0; i < 3; i++) faint += members(q, pixel, 8 * pow(1.8, float(i)), i + 60, 0.5, 0.30, 0.6, false);
    return color * 0.62 + faint * 0.55;
}

fragment float4 deepSkyFragment(DeepOut in [[stage_in]], constant DeepSky *objects [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant DeepSky &s = objects[in.id]; float ratio = s.longAxis.w, pixel = length(fwidth(in.q)) * 0.7; float3 color = 0;
    switch (int(s.shortAxis.w + 0.5)) {
        case 0: color = galaxy(in.q, ratio, s, noiseMap); break;
        case 1: color = edgeOn(in.q, s, noiseMap); break;
        case 2: color = elliptical(in.q, ratio, s, noiseMap); break;
        case 3: color = satellite(in.q, ratio, s, noiseMap); break;
        case 4: color = globular(in.q, ratio, pixel, s); break;
        case 5: color = openCluster(in.q, pixel, s); break;
        case 6: color = nebula(in.q, ratio, s, noiseMap); break;
        case 7: color = planetary(in.q, ratio, s, noiseMap); break;
        case 8: color = remnant(in.q, ratio, pixel, noiseMap); break;
        case 9: color = orion(in.q, noiseMap); break;
        default: color = pleiades(in.q, pixel, noiseMap); break;
    }
    // Everything dies out before the edge of the quad.
    color *= smoothstep(deepReach, deepReach - 0.25, max(abs(in.q.x), abs(in.q.y)));
    return float4(color * in.light, 0);
}
