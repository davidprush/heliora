// Heliora renderer. Every surface is procedural except the Earth, which uses public-domain map data.
// Positions are relative to the camera, so single precision is enough from the hull to the Kuiper belt.

struct Frame {
    float4x4 viewProjection;
    float4 right, up, forward;      // camera axes; w: tan(half fov x), tan(half fov y), near plane
    float4 viewport;                // size in pixels, then 1 / size
    float4 sun;                     // direction to the Sun at the ship; w: time in seconds
    float4 options;                 // atmosphere samples, star brightness, exposure, lit-by-planet strength
    float4 planetLight;             // direction from the ship to the nearest planet; w: share of the sky it fills
    float4 planetColor;
    float4x4 shipMatrix;            // ship metres to camera-relative km
    float4x4 shadowMatrix;          // ship metres to shadow clip space
    float4 shipState;               // throttle, radiator heat, metres to km, bloom
    float4 panelsPort;              // working share of each port radiator panel; w: how far all panels are out
    float4 panelsStarboard;         // the same for starboard; w: sunlight that reaches the ship
    float4 flow;                    // direction of the ship through the air; w: entry heat, or -1 inside the rings
    float4 shipSun, shipSky;        // colour of sunlight at the ship and light from the sky around it; w: 1 in air
    float4 adapt;                   // eye adaptation: strength, least, most, share of the way in this frame
    float4 glare;                   // direction to the brightest lit body; w: its angular radius
    float4 planetAxis;              // direction to the middle of the world that lights the ship; w: sine of its angular radius
    float4 planetAlbedo;            // its colour in full sunlight; w: brightness of its thin air at the rim
    float4 sky;                     // strength of its glare, size of the stars, light that a telescope adds from 0 to 1
};

struct Sphere {
    float4 center;                  // camera-relative centre; w: radius
    float4 axisX, axisY, axisZ;     // body axes in world space; w: seed, kind, relief
    float4 sun;                     // direction to the Sun; w: time
    float4 colorA, colorB, colorC;  // w: per-kind parameters
    float4 air;                     // glow colour; w: intensity
    float4 haze;                    // Mie colour; w: strength
    float4 airShape;                // scale height, outer glow width, density, night-side floor
    float4 ring;                    // inner, outer, opacity, kind
    float4 disc;                    // the Sun's angular radius, body radius / Sun distance, bodies in the way, light bent through an atmosphere
    float4 occluders[4];            // bodies in the way: centre and radius in radii of this one
    float4 ground;                  // landforms of this body: first and count; radius in km; w: how much the poles are flattened
};

// MARK: - Shadows

/// Share of the Sun's disc that another disc hides. Both sizes and the gap are in units of the Sun's own radius.
static float hiddenShare(float c, float d) {
    if (d >= 1 + c) return 0;
    if (d <= c - 1) return 1;
    if (d <= 1 - c) return c * c;
    // Against a much larger disc the edge is a straight line.
    if (c > 20) { float x = clamp(d - c, -1.0, 1.0); return saturate((acos(x) - x * sqrt(1 - x * x)) / M_PI_F); }
    float x = clamp((d * d + 1 - c * c) / (2 * d), -1.0, 1.0), y = clamp((d * d + c * c - 1) / (2 * d * c), -1.0, 1.0);
    return saturate((acos(x) + c * c * acos(y) - 0.5 * sqrt(max(0.0, (-d + 1 + c) * (d + 1 - c) * (d - 1 + c) * (d + 1 + c)))) / M_PI_F);
}

static float hiddenBy(constant Sphere &s, float3 offset, float radius, float3 p, thread float &depth) {
    float3 o = offset - p, L = normalize(s.sun.xyz - p * s.disc.y); float along = dot(o, L), far = length(o);
    if (along <= 0 || far <= radius) return 0;
    float c = asin(min(radius / far, 1.0)) / s.disc.x, d = atan2(length(o - along * L), along) / s.disc.x;
    depth = saturate((c - d) / c); return hiddenShare(c, d);
}

/// Direct sunlight at a point near the body, in its radii: 1 in the clear, falling through the half shadow to 0 in the full one.
/// Inside the Earth's shadow a little red light comes through its air. It is drawn brighter than life so that it can be seen.
static float3 sunlightAt(constant Sphere &s, float3 p, float3 bent = 1) {
    float share = 1; float3 extra = 0; int count = int(s.disc.z + 0.5);
    for (int i = 0; i < count; i++) {
        float depth = 0, hidden = hiddenBy(s, s.occluders[i].xyz, s.occluders[i].w, p, depth); share *= 1 - hidden;
        if (i == 0 && s.disc.w > 0) extra = mix(float3(0.30, 0.125, 0.060), float3(0.125, 0.026, 0.008), smoothstep(0.0, 0.75, depth)) * s.disc.w * smoothstep(0.90, 1.0, hidden) * bent;
    }
    return share + extra;
}

// MARK: - Noise

constexpr sampler wrapSampler(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler mapSampler(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge, max_anisotropy(8));
constexpr sampler clampSampler(filter::linear, address::clamp_to_edge);

static float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
static float hash12(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float2 hash22(float2 p) { float3 q = fract(float3(p.xyx) * float3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
static float3 hash33(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.xxy + p.yxx) * p.zyx); }

/// Gradient noise from a tiling volume: xyz is the slope, w the value.
static float4 noise(texture3d<float> t, float3 p) { return t.sample(wrapSampler, p / 8.0); }
/// The same where neighbouring pixels may have taken another path, so the detail comes from the width of a pixel in units of p.
static float4 noise(texture3d<float> t, float3 p, float width) { return t.sample(wrapSampler, p / 8.0, level(log2(max(width * 8, 1.0)))); }

static float4 fbm(texture3d<float> t, float3 p, int octaves, float gain) {
    float4 sum = 0; float a = 0.5, f = 1;
    for (int i = 0; i < octaves; i++) {
        float4 n = noise(t, p * f + float(i) * 3.71);
        sum += float4(n.xyz * f, n.w) * a;
        a *= gain; f *= 2.03;
    }
    return sum;
}

static float ridged(texture3d<float> t, float3 p, int octaves) {
    float sum = 0, a = 0.55, f = 1;
    for (int i = 0; i < octaves; i++) { float n = 1 - abs(noise(t, p * f + float(i) * 5.3).w) * 1.9; sum += a * n * n; a *= 0.5; f *= 2.1; }
    return sum;
}

/// One layer of impact craters: slope and height, plus a fresh-ejecta brightness.
static float4 craterLayer(float3 p, float density, thread float &bright) {
    float3 cell = floor(p - 0.5); float4 sum = 0;
    // hash33 written out: the corners share its first step, and most of them hold no crater.
    const float3 K = float3(.1031, .1030, .0973), near = fract(cell * K), far = fract((cell + 1) * K);
    for (int k = 0; k < 8; k++) {
        bool3 o = bool3(k & 1, k & 2, k & 4); float3 q = select(near, far, o); q += dot(q, q.yxz + 33.33);
        float rare = fract((q.y + q.x) * q.x); if (rare > density) continue; float3 h = float3(fract((q.x + q.y) * q.z), fract((q.x + q.x) * q.y), rare);
        float3 d = p - (cell + float3(o) + 0.5 + (h - 0.5) * 0.55);
        float r = mix(0.13, 0.44, h.x * h.x), far2 = dot(d, d); if (far2 > 3.61 * r * r) continue;
        float l = sqrt(far2), x = l / r;
        float bowl = saturate(1 - x * x), rim = exp(-(x - 1) * (x - 1) * 15);
        float slope = (x < 1 ? 3.2 * x * bowl : 0) - 0.36 * rim * 30 * (x - 1);
        sum += float4(d / max(l, 1e-4) * slope, (-0.8 * bowl * bowl + 0.36 * rim) * r);
        bright += h.y > 0.8 ? exp(-x * 1.4) * 0.6 : 0;
    }
    return sum;
}

static float4 craters(float3 n, float scale, int layers, float density, float pixel, thread float &bright) {
    if (density <= 0) return 0;
    float4 sum = 0; float weight = 1;
    for (int i = 0; i < layers; i++) {
        float fade = 1 - smoothstep(0.12, 0.45, pixel * scale);
        if (fade > 0) { float b = 0; float4 c = craterLayer(n * scale + float(i) * 11.3, density, b); sum += float4(c.xyz, c.w / scale) * weight * fade; bright += b * fade * weight; }
        scale *= 2.3; weight *= 0.78;
    }
    return sum;
}

// MARK: - Full-screen background

struct ScreenOut { float4 position [[position]]; float2 uv; };

vertex ScreenOut screenVertex(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return { float4(p * 2 - 1, 0, 1), float2(p.x, 1 - p.y) };
}

// MARK: - Point sprites: belt, beacons and markers

struct Sprite { float4 position; float4 color; };   // w: size in pixels (negative: direction at infinity); w: shape
struct SpriteOut { float4 position [[position]]; float2 uv; float3 color; float shape [[flat]]; float size [[flat]]; };

vertex SpriteOut spriteVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sprite *sprites [[buffer(1)]]) {
    Sprite s = sprites[instance]; SpriteOut o;
    float2 c = float2(id & 1, id >> 1) * 2 - 1;
    bool far = s.position.w < 0;
    float4 p = frame.viewProjection * float4(s.position.xyz, 1);
    if (far) p.z = 0;
    float size = abs(s.position.w);
    p.xy += c * size * frame.viewport.zw * p.w;
    o.position = p.w > 0 ? p : float4(2, 2, 2, 1);
    o.uv = c; o.color = s.color.rgb; o.shape = s.color.w; o.size = size;
    return o;
}

fragment float4 spriteFragment(SpriteOut in [[stage_in]]) {
    float r = length(in.uv), px = 1.0 / in.size, a = 0;
    int shape = int(in.shape + 0.5);
    if (shape == 0) { a = exp(-r * r * 5.5) * saturate((1 - r) * 4); }
    else if (shape == 1) { float d = abs(in.uv.x) + abs(in.uv.y); a = saturate((0.42 - d) / px) + exp(-r * r * 9) * 0.45; }
    else if (shape == 2) { float gap = step(0.34, min(abs(in.uv.x), abs(in.uv.y))); a = saturate(1.4 - abs(r - 0.82) / px / 1.1) * gap; }
    else if (shape == 3) { a = saturate((0.8 - r) / px); }
    else { a = saturate(1.5 - abs(r - 0.78) / px) + saturate(1 - abs(r - 0.16) / px); }
    return float4(in.color * a, 0);
}

// MARK: - Lines

struct Segment { float4 a, b, color, style; };      // w: alpha at each end; w: width in pixels; style: dash cycles at a and b
struct LineOut { float4 position [[position]]; float side [[center_no_perspective]]; float along [[center_no_perspective]]; float4 color; float width [[flat]]; };

vertex LineOut lineVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Segment *segments [[buffer(1)]]) {
    Segment s = segments[instance]; LineOut o;
    float4 a = frame.viewProjection * float4(s.a.xyz, 1), b = frame.viewProjection * float4(s.b.xyz, 1);
    float near = frame.forward.w; float ta = 0, tb = 1;
    if (a.w < near && b.w < near) { o.position = float4(2, 2, 2, 1); o.side = 0; o.along = 0; o.color = 0; o.width = 1; return o; }
    if (a.w < near) ta = (near - a.w) / (b.w - a.w);
    if (b.w < near) tb = (near - a.w) / (b.w - a.w);
    float4 pa = mix(a, b, ta), pb = mix(a, b, tb);
    float2 sa = pa.xy / pa.w * frame.viewport.xy, sb = pb.xy / pb.w * frame.viewport.xy, dir = sb - sa;
    dir = length(dir) > 1e-4 ? normalize(dir) : float2(1, 0);
    float end = float(id >> 1), side = float(id & 1) * 2 - 1, half_ = s.color.w * 0.5 + 1;
    float4 p = end > 0.5 ? pb : pa;
    p.xy += float2(-dir.y, dir.x) * side * half_ * 2 * frame.viewport.zw * p.w;
    o.position = p; o.side = side * half_; o.width = s.color.w;
    float t = mix(ta, tb, end);
    o.color = float4(s.color.rgb, mix(s.a.w, s.b.w, t)); o.along = mix(s.style.x, s.style.y, t);
    return o;
}

fragment float4 lineFragment(LineOut in [[stage_in]]) {
    float a = saturate(in.width * 0.5 + 0.5 - abs(in.side)) * in.color.a;
    if (in.along > 0) a *= smoothstep(0.0, 0.08, abs(fract(in.along) - 0.5) - 0.19);
    return float4(in.color.rgb * a, a * 0.6);
}

// MARK: - Spheres

struct SphereOut { float4 position [[position]]; float3 ray; uint id [[flat]]; };

/// A quad that covers a sphere of the given size. Inside the sphere it covers the whole screen.
static SphereOut sphereQuad(uint id, uint instance, constant Frame &frame, float3 center, float radius) {
    SphereOut o; o.id = instance;
    float2 c = float2(id & 1, id >> 1) * 2 - 1;
    float d2 = dot(center, center), gap = d2 - radius * radius;
    float half_ = gap > 0 ? radius * sqrt(d2 / gap) : 1e30;
    float distance_ = sqrt(d2);
    if (half_ > distance_ * 3) {
        o.position = float4(c, 0, 1);
        o.ray = frame.forward.xyz + c.x * frame.right.w * frame.right.xyz + c.y * frame.up.w * frame.up.xyz;
        return o;
    }
    float3 f = center / distance_, r = normalize(cross(f, abs(f.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), u = cross(r, f);
    half_ += 2 * frame.up.w * frame.viewport.w * distance_;
    float3 p = center + (c.x * r + c.y * u) * half_;
    o.position = frame.viewProjection * float4(p, 1); o.ray = p / distance_;
    return o;
}

vertex SphereOut surfaceVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, spheres[instance].center.xyz, spheres[instance].center.w);
}

struct SurfaceOut { float4 color [[color(0)]]; float depth [[depth(any)]]; };

/// Set when the program is built for one kind of body. Leaving the other kinds out makes it much faster.
constant int onlyKind [[function_constant(0)]];
static int bodyKind(constant Sphere &s) { if (is_function_constant_defined(onlyKind)) return onlyKind; return int(s.axisY.w + 0.5); }

struct Surface { float3 albedo; float3 slope; float relief; float3 glow; float gloss; };

static float3 mix3(float3 a, float3 b, float3 c, float t) { return t < 0.5 ? mix(a, b, t * 2) : mix(b, c, t * 2 - 1); }

/// Ground too fine for the maps: small craters inside the big ones, ridges between them, and a tone for both. It fades in as the camera comes down.
static float4 fineRelief(texture3d<float> t, float3 n, float pixel, float pits, float rough, thread float &bright) {
    if (pixel > 0.0035) return 0;
    float4 sum = pits > 0 ? craters(n + 3.7, 270.0, 1, pits, pixel, bright) * 0.55 : float4(0); float scale = 90, weight = 0.075 * rough;
    for (int i = 0; i < 3; i++) { float fade = 1 - smoothstep(0.10, 0.50, pixel * scale); if (fade <= 0) break; float4 g = noise(t, n * scale + i * 2.9, pixel * scale); float ridge = 1 - 2.2 * abs(g.w); sum += float4(g.xyz * (g.w > 0 ? -1.0 : 1.0) * weight * 1.5, ridge * 0.10) * fade; scale *= 3.4; weight *= 0.83; }
    return sum;
}

/// `mapped` ground takes its largest craters from a measured map, so none are made up for it.
static Surface rocky(constant Sphere &s, float3 n, texture3d<float> t, float pixel, float seed, bool mapped = false) {
    Surface o; o.glow = 0; o.gloss = 0; float bright = 0;
    float3 q = n + seed * 1.7;
    int less = pixel < 0.0035 ? 1 : 0;        // close by, fineRelief takes over the smallest shapes
    float4 broad = fbm(t, q * 2.1, 5 - less, 0.55), fine = fbm(t, q * 14, 4 - less, 0.6);
    float4 pits = mapped ? craters(q, 9.7, 4, s.colorB.w, pixel, bright) * 0.78 : craters(q, 4.2, 5, s.colorB.w, pixel, bright);
    float patch_ = smoothstep(-0.20, 0.22, broad.w + 0.25 * fine.w + s.colorC.w);
    o.albedo = mix(s.colorB.rgb, s.colorA.rgb, patch_) * (1 + 0.55 * fine.w) + s.colorC.rgb * bright * 0.7;
    o.slope = pits.xyz * 0.42 + fine.xyz * 0.05 + broad.xyz * 0.07; o.relief = s.axisZ.w;
    return o;
}

/// Height in km of a measured map, and its slope for each radius.
static float4 mapRelief(texture2d<float> map, float3 n, float pixel, float km) {
    float2 size = float2(map.get_width(), map.get_height()), uv = float2(atan2(n.y, n.x) / (2 * M_PI_F) + 0.5, acos(clamp(n.z, -1.0, 1.0)) / M_PI_F);
    float across = max(length(n.xy), 0.03), lod = max(0.0, log2(pixel * size.y / M_PI_F)), grid = exp2(lod); float2 e = grid / size;
    float l = map.sample(mapSampler, uv - float2(e.x, 0), level(lod)).r, r = map.sample(mapSampler, uv + float2(e.x, 0), level(lod)).r, u = map.sample(mapSampler, uv - float2(0, e.y), level(lod)).r, d = map.sample(mapSampler, uv + float2(0, e.y), level(lod)).r;
    float3 east = float3(-n.y, n.x, 0) / max(length(n.xy), 1e-4), north = cross(n, east); float step_ = 2 * grid * M_PI_F / size.y * km;
    return float4((east * (r - l) / across + north * (u - d)) / step_, map.sample(mapSampler, uv, level(lod)).r);
}

// Tables stay in constant memory. A copy for each pixel is very slow.
// Directions worked out from latitude and longitude, then one over the radius in radians.
constant float4 seas[20] = { float4(0.8061819, -0.2311689, 0.5446390, 2.864789), float4(0.8420821, 0.2655075, 0.4694716, 4.774649), float4(0.8477521, 0.5093808, 0.1478094, 3.819718), float4(0.4925334, 0.8197132, 0.2923717, 6.366199), float4(0.6231959, 0.7695828, -0.1391731, 4.407368), float4(0.7856349, 0.5603879, -0.2621892, 8.814735), float4(0.8927874, -0.2729525, -0.3583679, 4.774649), float4(0.7139545, -0.5699424, -0.4067366, 7.639437), float4(0.5117933, -0.7880925, 0.3420201, 3.015567), float4(0.6675006, -0.7413346, 0.0697565, 3.370340), float4(0.9065203, -0.3847950, -0.1736482, 8.185115), float4(0.9724474, 0.0611812, 0.2249511, 11.459151), float4(0.5117933, -0.1862775, 0.8386706, 6.366199), float4(0.5570650, 0.0487369, 0.8290376, 7.161974), float4(0.4982445, 0.2538683, 0.8290376, 7.161974), float4(0.8507781, -0.5111991, 0.1218693, 6.366199), float4(-0.0494846, -0.9442228, -0.3255682, 11.459151), float4(-0.7556164, 0.4721615, 0.4539905, 12.732398), float4(0.4545195, -0.5416752, 0.7071068, 4.774649), float4(0.9834581, -0.1734102, -0.0523360, 9.549292) };
constant float3 young[6] = { float3(0.7139124, -0.1413585, -0.6858184), float3(0.9259432, -0.3388471, 0.1667687), float3(0.7801493, -0.6095194, 0.1409012), float3(0.6186127, -0.6750973, 0.4019478), float3(0.6576986, 0.7003779, 0.2773147), float3(0.4789724, 0.8640892, -0.1547104) };
// How bright each one is, and how fast its rays fade.
constant float2 youngRays[6] = { float2(1, 2.4), float2(0.55, 5.5), float2(0.42, 8), float2(0.6, 10), float2(0.5, 9), float2(0.35, 8) };
static Surface moonSurface(constant Sphere &s, float3 n, texture3d<float> t, float pixel, texture2d<float> map) {
    // The near side is +x. Maria are the low plains inside the great near-side basins.
    Surface o = rocky(s, n, t, pixel, 3.1, true); float4 h = mapRelief(map, n, pixel, 1737.4), w = fbm(t, n * 6.5, 3, 0.55); float maria = 0;
    float nearest = 9, low = h.w + 0.5 * w.w; if (low < -0.55) for (int i = 0; i < 20; i++) nearest = min(nearest, (distance(n, seas[i].xyz) + w.w * 0.09) * seas[i].w);
    maria = 1 - smoothstep(0.88, 1.10, nearest);
    maria *= smoothstep(-0.55, -1.25, h.w + 0.5 * w.w);
    // Bright rays of the youngest craters.
    float rays = 0;
    for (int i = 0; i < 6; i++) {
        float3 c = young[i], e = normalize(cross(float3(0, 0, 1), c)), q = n - c; float d = length(q); if (d * youngRays[i].y > 5) continue;
        float a = atan2(dot(q, cross(c, e)), dot(q, e));
        rays += exp(-d * youngRays[i].y) * youngRays[i].x * (0.22 + 0.9 * pow(saturate(0.5 + 1.1 * noise(t, float3(cos(a) * 1.1, sin(a) * 1.1, i * 3 + 0.5) * 2.2 + d * 0.5).w), 3.0)) + exp(-d * d * 1800) * youngRays[i].x * 0.5;
    }
    o.albedo = mix(o.albedo, o.albedo * float3(0.44, 0.45, 0.48), maria * 0.9) * (1 + 0.05 * clamp(h.w, -3.0, 3.0)) + rays * 0.17;
    o.slope = o.slope * (1 - 0.7 * maria) * 0.7 + h.xyz * 3.0;
    return o;
}

// Tables stay in constant memory. A copy for each pixel is very slow.
constant float4 dunes[15] = { float4(9, 69, 0.0714286, 0.1234610), float4(46, -28, 0.0714286, 0.0347329), float4(-30, -155, 0.1111111, 0.0333087), float4(-24, 142, 0.1000000, 0.0304515), float4(-18, 110, 0.0909091, 0.0528365), float4(-2, -4, 0.1666667, 0.0832826), float4(-11, 25, 0.1666667, 0.0446194), float4(-28, -38, 0.0714286, 0.0401340), float4(-26, -88, 0.1666667, 0.0998660), float4(-62, 90, 0.1250000, 0.0078245), float4(-55, -20, 0.1111111, 0.0114715), float4(40, 100, 0.1111111, 0.0478778), float4(-9, -65, 0.1666667, 0.0493844), float4(12, -40, 0.2000000, 0.1222685), float4(-45, -110, 0.1111111, 0.0207973) };
static Surface marsSurface(constant Sphere &s, float3 n, texture3d<float> t, float pixel, texture2d<float> map) {
    Surface o; o.glow = 0; o.gloss = 0; float bright = 0;
    float4 h = mapRelief(map, n, pixel, 3389.5), broad = fbm(t, n * 2.6 + 4.2, pixel < 0.0035 ? 5 : 6, 0.6), fine = fbm(t, n * 17, pixel < 0.0035 ? 3 : 4, 0.6);
    // Dark sand sheets and bright dust plains: latitude and longitude in degrees, then one over the reach to the north and to the east.
    float dark = 0; float lat = asin(clamp(n.z, -1.0, 1.0)) * 180 / M_PI_F, lon = atan2(n.y, n.x) * 180 / M_PI_F;
    float near = 1e9; for (int i = 0; i < 15; i++) { float dl = lon - dunes[i].y; dl -= 360 * round(dl / 360); float2 q = float2(lat - dunes[i].x, dl) * dunes[i].zw; near = min(near, dot(q, q)); }
    dark = 1 - smoothstep(0.65, 1.15, sqrt(near) + 1.6 * broad.w + 0.5 * fine.w);
    float4 pits = craters(n + 2.2, 15.0, 3, 0.34 * smoothstep(0.35, -0.3, n.z), pixel, bright) * 0.8;
    o.albedo = mix(float3(0.72, 0.33, 0.145), float3(0.215, 0.105, 0.072), dark * 0.85) * (1 + 0.5 * fine.w + 0.25 * broad.w);
    // Hellas and Argyre keep pale dust, and so do the high Tharsis plains.
    float pale = smoothstep(-3.5, -6, h.w) * smoothstep(-0.2, -0.45, n.z) + smoothstep(2, 7, h.w) * (1 - dark) * 0.6; o.albedo = mix(o.albedo, float3(0.80, 0.46, 0.24), saturate(pale) * 0.6);
    float edge = 0.045 * broad.w + 0.02 * fine.w, ice = max(smoothstep(0.955, 0.972, n.z + edge), smoothstep(0.985, 0.992, -n.z + edge * 0.5));
    o.albedo = mix(o.albedo, float3(0.92, 0.90, 0.88), ice);
    o.slope = pits.xyz * 0.16 + fine.xyz * 0.05 + h.xyz * 3.2; o.relief = s.axisZ.w;
    return o;
}

static Surface iapetusSurface(constant Sphere &s, float3 n, texture3d<float> t, float pixel) {
    // The leading side, -y, is coated in dark dust. The poles stay bright.
    Surface o = rocky(s, n, t, pixel, s.axisX.w); float leading = smoothstep(-0.10, 0.20, -n.y - 0.25 * n.z * n.z + 0.25 * fbm(t, n * 5, 4, 0.55).w);
    o.albedo = mix(o.albedo, float3(0.075, 0.050, 0.035), leading); return o;
}

static Surface icySurface(constant Sphere &s, float3 n, texture3d<float> t, float pixel, int kind) {
    // colorA ice, colorB cracks or dark terrain, colorC warm tint. axisY.w picks the kind.
    Surface o; o.glow = 0; o.gloss = 0.25; float bright = 0; float seed = s.axisX.w;
    float3 q = n + seed; float4 broad = fbm(t, q * 2.4, 5, 0.55), fine = fbm(t, q * 16, 4, 0.6);
    o.albedo = s.colorA.rgb * (1 + 0.35 * fine.w + 0.25 * broad.w); o.slope = fine.xyz * 0.04; o.relief = s.axisZ.w;
    if (kind == 7) {            // Europa: bright ice crisscrossed by long red-brown hydrated-salt lineae
        float3 w = q * 1.65 + broad.xyz * 0.05;
        float cracks = 0;
        for (int i = 0; i < 5; i++) { float v = abs(noise(t, w * (1.0 + 0.85 * i) + float3(i * 4.1, i * 1.3, i * 2.7)).w); cracks += (1 - smoothstep(0.005, 0.038, v)) * (1 - 0.12 * i); }
        o.albedo = mix(o.albedo, s.colorB.rgb, saturate(cracks * 0.94)); o.albedo = mix(o.albedo, s.colorC.rgb, smoothstep(0.0, 0.35, broad.w) * 0.48);
        o.slope += broad.xyz * 0.03;
    } else if (kind == 8) {     // Enceladus: clean ice, young and smooth in the south
        float4 pits = craters(q, 5, 4, 0.35 * smoothstep(-0.4, 0.4, n.z), pixel, bright);
        o.slope += pits.xyz * 0.3 + broad.xyz * 0.05;
    } else {                    // Ganymede and Triton: dark ancient regions & bright parallel grooved sulci
        float4 pits = craters(q, 6, 4, 0.40, pixel, bright);
        float edge = smoothstep(-0.03, 0.05, broad.w + 0.08 * fine.w);
        float groove1 = sin(dot(q, float3(34, 19, 25)) + 14 * broad.w) * 0.5 + 0.5;
        float groove2 = sin(dot(q, float3(-21, 31, 17)) + 10 * broad.w) * 0.5 + 0.5;
        float groove = mix(groove1, groove2, 0.35);
        o.albedo = mix(s.colorB.rgb * (0.92 + 0.45 * fine.w), s.colorA.rgb * (0.76 + 0.28 * groove), edge) + bright * 0.34;
        o.albedo = mix(o.albedo, s.colorC.rgb, smoothstep(0.55, 0.85, abs(n.z) + 0.2 * broad.w) * 0.7);
        o.slope += pits.xyz * 0.32;
    }
    return o;
}

static Surface ioSurface(constant Sphere &s, float3 n, texture3d<float> t) {
    Surface o; o.gloss = 0.1; o.glow = 0;
    float4 broad = fbm(t, n * 2.6 + 9, 5, 0.55), fine = fbm(t, n * 15, 4, 0.6);
    o.albedo = mix3(float3(0.72, 0.42, 0.12), float3(0.93, 0.78, 0.30), float3(0.96, 0.93, 0.72), saturate(0.55 + broad.w * 1.6 + fine.w * 0.4));
    o.albedo = mix(o.albedo, float3(0.55, 0.30, 0.13), smoothstep(0.65, 0.95, abs(n.z) + broad.w * 0.3) * 0.7);
    float3 p = n * 4.6, cell = floor(p - 0.5);
    for (int k = 0; k < 8; k++) {
        float3 id = cell + float3(k & 1, (k >> 1) & 1, k >> 2), h = hash33(id + 4.0);
        float d = distance(p, id + 0.5 + (h - 0.5) * 0.6) + fine.w * 0.10;
        if (h.x > 0.55) continue;
        float r = 0.06 + 0.12 * h.y;
        o.albedo = mix(o.albedo, float3(0.86, 0.22, 0.06), exp(-pow((d - r * 2.2) / (r * 0.60), 2.0)) * 0.78 * h.z);
        float pool = 1 - smoothstep(r * 0.6, r, d);
        o.albedo = mix(o.albedo, float3(0.05, 0.035, 0.03), pool * 0.9);
        o.glow += float3(1.7, 0.42, 0.06) * pool * pow(saturate(0.55 + fine.w), 3.0) * step(0.55, h.z) * 1.4;
    }
    o.slope = fine.xyz * 0.05 + broad.xyz * 0.06; o.relief = s.axisZ.w;
    return o;
}

static Surface plutoSurface(constant Sphere &s, float3 n, texture3d<float> t, float pixel) {
    Surface o; o.glow = 0; o.gloss = 0.1; float bright = 0;
    float4 broad = fbm(t, n * 2.2 + 1.3, 5, 0.55), fine = fbm(t, n * 15, 4, 0.6), pits = craters(n + 5, 5.5, 4, 0.34, pixel, bright);
    float dark = smoothstep(0.30, 0.10, abs(n.z + 0.12) + broad.w * 0.30);
    o.albedo = mix(float3(0.72, 0.58, 0.45), float3(0.17, 0.085, 0.055), dark * 0.9) * (1 + 0.45 * fine.w);
    o.albedo = mix(o.albedo, float3(0.80, 0.72, 0.60), smoothstep(0.6, 0.85, n.z + 0.2 * broad.w) * 0.8);
    // Tombaugh Regio, the heart, centred on the side that never faces Charon.
    float2 h = float2(n.y, n.z - 0.20) + broad.w * 0.16 + fine.w * 0.03; float side = step(0, -n.x);
    float2 k = h / 0.30; k.y = k.y * 1.05 - 0.62 * sqrt(abs(k.x)) + 0.10; float l = length(k * float2(0.86, 1.0));
    float heart = (1 - smoothstep(0.92, 1.02, l)) * mix(0.62, 1.0, smoothstep(-0.05, 0.05, h.x)) * side;
    o.albedo = mix(o.albedo, float3(0.93, 0.87, 0.77), heart);
    o.slope = (pits.xyz * 0.30 + broad.xyz * 0.08) * (1 - 0.92 * heart) + fine.xyz * 0.04; o.relief = s.axisZ.w;
    return o;
}

static Surface gasGiant(constant Sphere &s, float3 n, texture3d<float> t, int kind) {
    Surface o; o.slope = 0; o.relief = 0; o.glow = 0; o.gloss = 0; float time = s.sun.w;
    // Zonal winds: neighbouring belts drift at different rates.
    float jet = sin(n.z * 17) * 0.5 + sin(n.z * 41) * 0.2, turn = time * 0.004 * jet;
    float3 q = float3(n.x * cos(turn) - n.y * sin(turn), n.x * sin(turn) + n.y * cos(turn), n.z);
    if (kind == 4) {            // Jupiter: 9.925 h zonal jets, NEB/SEB festoons, GRS anticyclone & Juno polar cyclones
        float4 swirl = fbm(t, float3(q.xy * 3.4, q.z * 9.5) + 2.7, 4, 0.55);
        float4 curl = fbm(t, float3(q.xy * 7.5, q.z * 23.0) + swirl.xyz * 0.18, 4, 0.58);
        float lat = q.z + 0.022 * swirl.w + 0.017 * curl.w;
        float band = noise(t, float3(1.3, 4.1, lat * 9.5)).w * 1.35 + noise(t, float3(5.3, 2.1, lat * 25.0)).w * 0.60;
        // North & South Equatorial Belts (deep rust/umber) flanking bright Equatorial Zone, plus temperate belts.
        band += -0.62 * exp(-pow((lat - 0.17) * 13.5, 2.0)) - 0.66 * exp(-pow((lat + 0.19) * 12.0, 2.0)) + 0.52 * exp(-pow(lat * 9.5, 2.0));
        band += -0.34 * exp(-pow((lat - 0.42) * 18.0, 2.0)) - 0.30 * exp(-pow((lat + 0.46) * 16.0, 2.0));
        float streak = fbm(t, float3(q.xy * 5.2, lat * 66.0) + curl.xyz * 0.12, 4, 0.6).w;
        float v = saturate(0.55 + band * 0.64 + streak * 0.44 + curl.w * 0.22);
        o.albedo = v < 0.35 ? mix(float3(0.34, 0.15, 0.075), float3(0.68, 0.37, 0.19), v / 0.35) : mix3(float3(0.68, 0.37, 0.19), float3(0.88, 0.71, 0.52), float3(0.98, 0.93, 0.83), (v - 0.35) / 0.65);
        // Blue-grey hot-spot festoons along the NEB/EZ boundary.
        float festoonLon = atan2(q.y, q.x) * 6.0 / M_PI_F;
        float festoon = exp(-pow((lat - 0.095 + 0.018 * sin(festoonLon * M_PI_F)) * 34.0, 2.0)) * saturate(0.45 + curl.w * 1.4);
        o.albedo = mix(o.albedo, float3(0.42, 0.49, 0.58), festoon * 0.42);
        // Great Red Spot at ~22 deg S, sized to ~16,000 x 12,000 km on Jupiter's 71,492 km equator, rotating with System III (870.536 deg/day).
        // d = 1 is the oval edge: longitude half-width 0.1119 rad, n.z half-height 0.0778.
        // East-west = 2 * 0.1119 * 71492 = 16,000 km. North-south = 2 * 0.0778 / cos(22.02 deg) * 71492 = 12,000 km.
        float lon = atan2(q.y, q.x) - 2.2; lon -= 2 * M_PI_F * round(lon / (2 * M_PI_F));
        float2 e = float2(lon * 0.927 / 0.1119, (n.z + 0.375) / 0.0778); float d = length(e), a = atan2(e.y, e.x);
        float spiral = noise(t, float3(d * 4.5 + a * 1.05 - time * 0.014, d * 6.0 - a * 0.40, 3.0)).w;
        float collar = exp(-pow((d - 0.78) / 0.22, 2.0));
        float wake = exp(-pow((n.z + 0.375) / 0.085, 2.0)) * smoothstep(0.05, 0.28, lon) * smoothstep(0.95, 0.26, lon) * saturate(0.5 + curl.w * 1.5);
        o.albedo = mix(o.albedo, float3(0.97, 0.91, 0.80), (1 - smoothstep(1.0, 1.55, d)) * 0.88);
        o.albedo = mix(o.albedo, float3(0.86, 0.54, 0.36), wake * 0.50);
        float3 grsColor = mix3(float3(0.64, 0.14, 0.06), float3(0.86, 0.33, 0.16), float3(0.96, 0.57, 0.36), saturate(0.36 + spiral * 1.35 + collar * 0.28));
        o.albedo = mix(o.albedo, grsColor, 1 - smoothstep(0.82, 1.04, d));
        // Juno-inspired slate-blue polar cyclones.
        float polar = smoothstep(0.64, 0.98, abs(n.z));
        float polarEddy = saturate(0.5 + curl.w * 1.4);
        o.albedo = mix(o.albedo, mix(float3(0.30, 0.36, 0.46), float3(0.48, 0.52, 0.58), polarEddy), polar * 0.68);
        // White ovals in the southern temperate belt.
        float beads = atan2(q.y, q.x) * 7 / M_PI_F, oval = length(float2((fract(beads) - 0.5) * 2.6, (n.z + 0.56) / 0.030));
        o.albedo = mix(o.albedo, float3(0.97, 0.93, 0.86), (1 - smoothstep(0.55, 1.0, oval)) * step(0.35, hash11(floor(beads) + 9)));
    } else if (kind == 5) {     // Saturn
        float w = fbm(t, float3(q.xy * 3, q.z * 12), 4, 0.5).w, lat = q.z + 0.008 * w;
        float band = noise(t, float3(3.3, 1.1, lat * 12)).w * 0.8 + noise(t, float3(7.3, 6.1, lat * 34)).w * 0.45 + 0.12 * fbm(t, float3(q.xy * 5, lat * 60), 3, 0.6).w;
        o.albedo = mix3(float3(0.66, 0.47, 0.27), float3(0.89, 0.74, 0.50), float3(0.98, 0.91, 0.74), saturate(0.55 + band * 0.75 + 0.25 * exp(-lat * lat * 40)));
        o.albedo = mix(o.albedo, float3(0.55, 0.53, 0.46), smoothstep(0.80, 0.98, abs(n.z)) * 0.55);
    } else if (kind == 6) {     // Uranus and Neptune
        bool deep = s.colorA.w > 0.5; float w = fbm(t, float3(q.xy * 2.6, q.z * 8), 4, 0.55).w, lat = q.z + 0.02 * w;
        float band = noise(t, float3(2.2, 5.1, lat * 9)).w * 0.8 + noise(t, float3(6.2, 1.1, lat * 26)).w * 0.4;
        o.albedo = mix(s.colorA.rgb, s.colorB.rgb, saturate(0.5 + band * (deep ? 1.0 : 0.35) + 0.15 * w));
        o.albedo = mix(o.albedo, s.colorC.rgb, smoothstep(0.35, 0.95, n.z) * (deep ? 0.12 : 0.55));
        if (deep) {
            float lon = atan2(q.y, q.x) - 0.6; lon -= 2 * M_PI_F * round(lon / (2 * M_PI_F));
            float d = length(float2(lon / 0.30, (n.z + 0.34) / 0.12)); o.albedo *= 1 - 0.55 * (1 - smoothstep(0.6, 1.15, d));
            float wisps = 0.6 * smoothstep(0.24, 0.50, fbm(t, float3(q.xy * 4.5, q.z * 46) + w * 0.7, 5, 0.62).w) * smoothstep(0.75, 0.2, abs(n.z));
            float hood = exp(-pow((n.z + 0.50) * 26, 2.0)) * smoothstep(0.9, 0.2, abs(lon + 0.05));
            o.albedo += float3(0.80, 0.90, 1.0) * saturate(wisps * 0.75 + hood * 0.6);
        }
    } else {                    // Venus and Titan
        bool titan = s.colorA.w > 0.5;
        float shear = abs(n.z) * 2.2 + time * 0.0008; float3 v = float3(n.x * cos(shear) - n.y * sin(shear), n.x * sin(shear) + n.y * cos(shear), n.z);
        float4 w1 = fbm(t, float3(v.xy * 1.6, v.z * 3.4) + 1.1, 4, 0.55); float w2 = fbm(t, float3(v.xy * 2.8, v.z * 9.5) + w1.xyz * 0.42, 5, 0.58).w;
        o.albedo = mix3(s.colorB.rgb, s.colorA.rgb, s.colorC.rgb, saturate(0.5 + (titan ? 0.35 : 1.35) * w2 + 0.4 * w1.w));
        if (titan) o.albedo = mix(o.albedo, s.colorB.rgb * 0.8, smoothstep(0.7, 0.95, n.z) * 0.5);
    }
    return o;
}

/// Ring brightness (rgb) and opacity (a) at a distance in planet radii.
static float4 ringProfile(constant Sphere &s, float r, float pixel) {
    float inner = s.ring.x, outer = s.ring.y; if (r < inner || r > outer) return 0;
    if (s.ring.w > 0.5) {       // Uranus: a few narrow dark threads and the bright epsilon ring
        float radii[6] = { 1.64, 1.67, 1.75, 1.79, 1.87, 2.00 }, a = 0;
        for (int i = 0; i < 6; i++) { float w = max(i == 5 ? 0.007 : 0.0028, pixel * 0.7); a += (i == 5 ? 0.85 : 0.4) * (i == 5 ? 0.007 : 0.0028) / w * exp(-pow((r - radii[i]) / w, 2.0)); }
        return float4(float3(0.62, 0.72, 0.76), saturate(a));
    }
    return 0;
}

constexpr sampler bandSampler(filter::linear, mip_filter::linear, address::clamp_to_edge);
/// Saturn's rings from the band table: colour and normal optical depth. The table runs from the inner to the outer edge.
static float4 saturnRing(texture2d<float> bands, texture3d<float> t, constant Sphere &s, float r, float pixel) {
    float x = (r - s.ring.x) / (s.ring.y - s.ring.x); if (x <= 0 || x >= 1) return 0;
    float4 b = bands.sample(bandSampler, float2(x, 0.5), level(max(log2(pixel / (s.ring.y - s.ring.x) * float(bands.get_width())), 0.0)));
    // Up close the table runs out of detail, so finer ringlets take over.
    float km = r * s.center.w, wide = pixel * s.center.w, more = 0; float sizes[4] = { 6, 1.7, 0.5, 0.14 }; for (int i = 0; i < 4; i++) { float fade = 1 - smoothstep(0.15, 0.6, wide / sizes[i]); if (fade <= 0) break; more += noise(t, float3(fract(km / sizes[i] / 64) * 64, 1.7 + i * 2.3, 3.1), 0.0).w * 0.22 * fade; }
    b.a *= max(1 + more, 0.05); return b;
}

struct EarthMaps { texture2d<float> day; texture2d<float> mask; texture2d<float> lights; };

static float cloudCover(texture3d<float> t, float3 n, float time, int octaves) {
    float turn = time * 0.0006; float3 p = float3(n.x * cos(turn) - n.y * sin(turn), n.x * sin(turn) + n.y * cos(turn), n.z);
    float4 w = noise(t, p * 2.1 + 1.9); float3 q = p * 5.2 + cross(w.xyz, n) * 0.62;
    float v = fbm(t, float3(q.xy, q.z * 1.5) + 6.1, octaves, 0.66).w + 0.30 * noise(t, p * 3.1 + 4.0).w;
    // Storm tracks and the equatorial belt are cloudier than the subtropics.
    float lat = abs(p.z), wet = 0.16 * exp(-lat * lat * 90) + 0.17 * exp(-pow((lat - 0.80) * 4.2, 2.0)) - 0.10 * exp(-pow((lat - 0.40) * 6, 2.0));
    return smoothstep(0.02, 0.46, v + wet);
}

static float3 earthColor(constant Sphere &s, float3 n, float3 world, float3 view, float2 uv, float2 dx, float2 dy, float pixel, EarthMaps m, texture2d<float> relief, texture3d<float> t, float3 sunlight) {
    float3 day = m.day.sample(mapSampler, uv, gradient2d(dx, dy)).rgb; float2 mask = m.mask.sample(mapSampler, uv, gradient2d(dx, dy)).rg;
    float city = m.lights.sample(mapSampler, uv, gradient2d(dx, dy)).r;
    float land = mask.r, line = mask.g, ndl = dot(world, s.sun.xyz), time = s.sun.w;
    float4 fine = fbm(t, n * 42, 3, 0.6), broad = fbm(t, n * 6, 3, 0.55);
    float depthTone = saturate(dot(day, float3(0.2, 0.7, 1.3)) * 2.6);
    float3 sea = mix(float3(0.0030, 0.014, 0.055), float3(0.010, 0.070, 0.150), depthTone) * (1 + 0.35 * broad.w);
    float3 ground = pow(day, float3(0.92)) * float3(1.08, 1.03, 0.92) * (1 + 0.30 * fine.w);
    float3 albedo = mix(sea, ground, land);
    float ice = smoothstep(0.45, 0.8, min(day.r, day.b)); albedo = mix(albedo, float3(0.86, 0.91, 0.96), ice * 0.7);
    // Clouds float over the ground. The view ray meets them before it lands, and the ray to the Sun leaves the ground under others, whose shadow falls here.
    float3x3 body = float3x3(s.axisX.xyz, s.axisY.xyz, s.axisZ.xyz); float3 eye = -view * body, toSun = s.sun.xyz * body; float high = 0.0019, rise = max(dot(n, toSun), 0.10), lean = max(dot(n, eye), 0.16);
    float cloud = cloudCover(t, normalize(n + (eye - n * dot(n, eye)) * high / lean), time, 6), shade = ndl > -0.12 ? cloudCover(t, normalize(n + (toSun - n * dot(n, toSun)) * high / rise), time, 5) : 0.0;
    float3 bumped = normalize(world - land * 0.05 * (s.axisX.xyz * fine.x + s.axisY.xyz * fine.y + s.axisZ.xyz * fine.z) * 0.5);
    if (pixel < 0.02) { float3 g = mapRelief(relief, n, pixel, 6371).xyz * 5; g /= 1 + length(g); bumped = normalize(bumped - land * (s.axisX.xyz * g.x + s.axisY.xyz * g.y + s.axisZ.xyz * g.z)); }
    float lit = saturate(dot(bumped, s.sun.xyz)), dayside = smoothstep(-0.10, 0.12, ndl);
    // Low sunlight crosses many times more air, which takes out the blue and then the green.
    float air = airMass(700, ndl); float3 sunset = exp(-float3(0.018, 0.058, 0.150) * (min(air, 34.0) - 1));
    float3 color = albedo * lit * sunset * 1.25 * (1 - 0.74 * smoothstep(0.08, 0.85, shade));
    // Sun glint: calm water draws a small bright spot and wind-roughened sea a wide sheen. Currents and slicks change it from place to place.
    float wind = saturate(0.55 + 0.9 * broad.w + 0.35 * fine.w); float3 glint = (ggx(world, -view, s.sun.xyz, mix(0.20, 0.30, wind), 0.02) * 1.5 + ggx(world, -view, s.sun.xyz, 0.50, 0.02) * 2.6) * sunset;
    color += glint * (1 - land) * (1 - ice) * (1 - 0.85 * smoothstep(0.08, 0.85, shade)); color += float3(0.10, 0.21, 0.42) * pow(1 - saturate(dot(world, -view)), 5) * (1 - land) * saturate(ndl * 3) * 0.35;
    // Banks are bright on the side of the Sun and grey on the other.
    float cloudLit = saturate(ndl * 0.92 + 0.08) * dayside * (0.86 + 0.42 * clamp(cloud - shade, -0.6, 0.45));
    color = mix(color, float3(0.93, 0.96, 1.0) * cloudLit * sunset * 0.92, cloud * 0.92);
    color *= sunlight;
    // Night side: moonlit relief, gold city lights and a fine coastline.
    float night = 1 - smoothstep(-0.16, 0.05, ndl);
    float tone = dot(day, float3(0.3, 0.5, 0.2)); float3 moonlit = mix(float3(0.0025, 0.0085, 0.036) * (0.75 + 1.1 * depthTone), float3(0.015, 0.033, 0.062) * (0.25 + 3.4 * tone) , land);
    moonlit = mix(moonlit, float3(0.05, 0.12, 0.20), ice * 0.65) + float3(0.012, 0.022, 0.045) * cloud * 1.25;
    float glow = (city * city * 2.0 + city * 0.55) * smoothstep(0.05, 0.45, land);
    float3 gold = mix(float3(1.0, 0.52, 0.18), float3(1.0, 0.84, 0.58), smoothstep(0.35, 1.0, city)) * glow * 1.9;
    float seeLines = saturate(1.6 - 260 * length(dx));
    color += night * (moonlit + gold * (1 - 0.72 * cloud) + float3(0.24, 0.42, 0.66) * line * 0.34 * (0.35 + 0.65 * seeLines) * (1 - 0.6 * cloud));
    return color;
}

fragment SurfaceOut surfaceFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]],
                                    texture3d<float> noiseMap [[texture(0)]], texture2d<float> earthDay [[texture(1)]], texture2d<float> earthMask [[texture(2)]], texture2d<float> earthLights [[texture(3)]],
                                    texture2d<float> earthRelief [[texture(8)]], texture2d<float> marsRelief [[texture(9)]], texture2d<float> moonRelief [[texture(10)]], texture2d<float> bands [[texture(11)]], constant Landform *landforms [[buffer(5)]]) {
    constant Sphere &s = spheres[in.id];
    float3 d = normalize(in.ray), c = s.center.xyz / s.center.w; float squash = s.ground.w, stretch = 1;
    // A flattened planet is a ball in a space stretched along its axis.
    if (squash > 0) { float k = 1 / (1 - squash) - 1; d += s.axisZ.xyz * dot(d, s.axisZ.xyz) * k; c += s.axisZ.xyz * dot(c, s.axisZ.xyz) * k; stretch = length(d); d /= stretch; }
    float b = dot(c, d);
    // Distance from the centre to the ray, kept separate from b so far spheres stay round.
    float3 p = c - b * d; float m = length(p), edge = max(fwidth(m), 1e-6), cover = saturate((1 - m) / edge + 0.5);
    float h = sqrt(max(1 - m * m, 0.0)); float3 world = normalize(d * -h - p);
    float3 n = float3(dot(world, s.axisX.xyz), dot(world, s.axisY.xyz), dot(world, s.axisZ.xyz));
    float pixel = length(fwidth(n)); int kind = bodyKind(s); float2 uv = 0, dx = 0, dy = 0;
    if (kind == 1) {
        // The map wraps, so slopes across the seam are taken from the nearest copy.
        uv = float2(atan2(n.y, n.x) / (2 * M_PI_F) + 0.5, acos(clamp(n.z, -1.0, 1.0)) / M_PI_F);
        dx = dfdx(uv); dy = dfdy(uv); dx.x -= round(dx.x); dy.x -= round(dy.x);
    }
    // Texture detail comes from the neighbouring pixels, so the first pixels past the edge are worked out too and dropped at the end.
    if (m > 1 + 3 * edge || b < 0) discard_fragment();
    if (squash > 0) { float k = 1 / (1 - squash) - 1; world = normalize(world + s.axisZ.xyz * dot(world, s.axisZ.xyz) * k); d = normalize(in.ray); }
    float ndl = dot(world, s.sun.xyz); float3 color;
    SurfaceOut out; float depth = (b - h) / stretch * s.center.w * dot(d, frame.forward.xyz); out.depth = saturate(frame.forward.w / max(depth, frame.forward.w));

    if (kind == 0) {            // Sol
        float time = s.sun.w; float4 slow = fbm(noiseMap, n * 2.6 + time * 0.006, 4, 0.55);
        float cells = ridged(noiseMap, n * 11 + slow.xyz * 0.20 + time * 0.020, 4), grain = fbm(noiseMap, n * 46 + slow.xyz * 0.4 - time * 0.05, 3, 0.6).w;
        float heat = 0.40 + 0.62 * (cells - 0.45) + 0.62 * slow.w + 0.42 * grain;
        float spots = smoothstep(0.30, 0.46, noise(noiseMap, n * 3.3 + 4.4).w + 0.10 * slow.w) * smoothstep(0.62, 0.30, abs(n.z)); heat -= spots * 0.42;
        float fire = ridged(noiseMap, n * 4.2 + slow.xyz * 0.5 + time * 0.01, 3); heat += 0.34 * smoothstep(0.62, 0.95, fire);
        heat = saturate(heat); float limb = mix(0.34, 1.0, pow(max(h, 0.0), 0.55));
        color = heat < 0.5 ? mix(float3(0.30, 0.020, 0.002), float3(1.35, 0.235, 0.016), heat * 2) : mix(float3(1.35, 0.235, 0.016), float3(4.4, 2.1, 0.46), pow((heat - 0.5) * 2, 1.5));
        color = color * limb * 1.15 + float3(1.6, 0.42, 0.06) * pow(1 - h, 3.5) * 1.3;
        color *= s.colorA.w;
    } else if (kind == 1) {
        color = earthColor(s, n, world, d, uv, dx, dy, pixel, { earthDay, earthMask, earthLights }, earthRelief, noiseMap, sunlightAt(s, world));
    } else {
        Surface f;
        if (kind == 2) f = rocky(s, n, noiseMap, pixel, s.axisX.w);
        else if (kind == 3) f = marsSurface(s, n, noiseMap, pixel, marsRelief);
        else if (kind == 11) f = moonSurface(s, n, noiseMap, pixel, moonRelief);
        else if (kind >= 7 && kind <= 9) f = icySurface(s, n, noiseMap, pixel, kind);
        else if (kind == 10) f = ioSurface(s, n, noiseMap);
        else if (kind == 12) f = plutoSurface(s, n, noiseMap, pixel);
        else if (kind == 14) f = iapetusSurface(s, n, noiseMap, pixel);
        else f = gasGiant(s, n, noiseMap, kind);
        if (pixel < 0.02 && s.ground.y > 0) {
            // Named landforms, pressed deeper than they are so they show from orbit.
            float a = 0, sea = 0, lava = 0; bool touched = false;
            for (int i = 0; i < int(s.ground.y); i++) {
                constant Landform &l = landforms[int(s.ground.x) + i]; float3 e = n - l.direction.xyz; if (dot(e, e) > 4 * l.direction.w * l.direction.w) continue;
                touched = true; landform(l, e, a, sea); lava = max(lava, landformTint(l, e, f.albedo));
            }
            // The neighbouring pixels give the slope, which saves working the shapes out three times.
            float3 nx = dfdx(n), ny = dfdy(n), across = cross(ny, n), down = cross(n, nx); float area = dot(nx, across), ax = dfdx(a), ay = dfdy(a);
            if (touched && abs(area) > 1e-14) { float3 g = (across * ax + down * ay) / (area * s.ground.z * 1000) * 2.6; f.slope += g / (1 + 0.6 * length(g)); f.glow += float3(1.7, 0.42, 0.06) * lava * 1.3; }
        }
        if (pixel < 0.0035 && kind != 13 && !(kind >= 4 && kind <= 6)) {
            float young_ = 0, icy = kind >= 7 && kind <= 9 ? 0.6 : 1.0; float4 g = fineRelief(noiseMap, n, pixel, kind == 10 || kind == 7 ? 0.0 : kind == 3 ? 0.22 : kind == 12 ? 0.25 : 0.46, icy, young_); f.slope += g.xyz * 0.85; f.albedo *= 1 + clamp(g.w, -0.5, 0.35) * 0.6 + young_ * 0.12;
        }
        float3 slope = f.slope.x * s.axisX.xyz + f.slope.y * s.axisY.xyz + f.slope.z * s.axisZ.xyz; slope -= dot(slope, world) * world;
        float3 normal = normalize(world - slope * f.relief); float lit = dot(normal, s.sun.xyz);
        bool soft = (kind >= 4 && kind <= 6) || kind == 13;
        float light = soft ? pow(saturate((ndl + 0.10) / 1.10), 0.85) : saturate(lit) * smoothstep(-0.06, 0.10, ndl);
        float3 sunlight = sunlightAt(s, world);
        if (s.ring.y > 0) {     // Shadow of the rings on the planet, softer the farther it falls
            float3 sun = float3(dot(s.sun.xyz, s.axisX.xyz), dot(s.sun.xyz, s.axisY.xyz), dot(s.sun.xyz, s.axisZ.xyz)); float3 at = n * float3(1, 1, 1 - squash); float u = -at.z / sun.z;
            if (u > 0 && s.ring.w < 1.5) {
                float far = length((at + sun * u).xy), soft = max(pixel * 1.5, u * s.disc.x * 1.6);
                light *= s.ring.w < 0.5 ? mix(0.05, 1.0, exp(-min(saturnRing(bands, noiseMap, s, far, soft).a / max(abs(sun.z), 0.02), 30.0))) : 1 - 0.75 * ringProfile(s, far, soft).a;
            }
        }
        float3 view = -d; float spec = f.gloss * pow(saturate(dot(normal, normalize(s.sun.xyz + view))), 28) * saturate(lit);
        float facing = saturate(dot(world, view)) * frame.options.w;
        color = f.albedo * (light * 0.98 * sunlight + 0.008 + facing) + spec * 0.35 * sunlight + f.glow * (0.25 + 1.15 * (1 - light * sunlight.r));
        if (soft) color *= mix(0.62, 1.0, pow(saturate(dot(world, view)), 0.45));
    }
    if (cover <= 0) discard_fragment();
    out.color = float4(color * cover, cover);
    return out;
}

// MARK: - Atmospheres

static float shellRadius(constant Sphere &s) { return 1 + max(s.airShape.x * 6, s.airShape.y * 4.6); }

vertex SphereOut airVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, spheres[instance].center.xyz, spheres[instance].center.w * shellRadius(spheres[instance]));
}

/// Single scattering through an exponential shell, then a wide Fresnel halo for the outer layers.
fragment SurfaceOut airFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    constant Sphere &s = spheres[in.id]; float3 L = s.sun.xyz;
    float3 d = normalize(in.ray), c = s.center.xyz / s.center.w; float stretch = 1;
    if (s.ground.w > 0) { float k = 1 / (1 - s.ground.w) - 1; d += s.axisZ.xyz * dot(d, s.axisZ.xyz) * k; c += s.axisZ.xyz * dot(c, s.axisZ.xyz) * k; stretch = length(d); d /= stretch; L = normalize(L + s.axisZ.xyz * dot(L, s.axisZ.xyz) * k); }
    float b = dot(c, d); float3 p = c - b * d; float m = length(p), top = shellRadius(s);
    if (m >= top || (b < 0 && dot(c, c) > top * top)) discard_fragment();
    float reach = sqrt(top * top - m * m), start = max(-reach, -b), end = reach; bool hit = m < 1 && b > 0 && dot(c, c) > 1; float nearest = b > 0 ? m : length(c);
    if (hit) end = -sqrt(1 - m * m);
    if (end <= start) discard_fragment();
    // A trace of gas shows at the edge of the disc only.
    if (hit && s.airShape.z * s.air.w < 0.25 && m < 0.90) discard_fragment();
    float scale = s.airShape.x, shell = 1 + scale * 6; int steps = int(frame.options.x);
    // Looking straight down there is little air to cross, so fewer samples do.
    if (hit) steps = clamp(int(steps * 1.3 * m * m * m + 0.5), min(steps, 5), steps);
    // The samples crowd together where the air is thickest, so half of them give the same picture. Traces of air need very few.
    steps = s.airShape.z * s.air.w < 0.25 ? 3 : hit ? clamp(steps / 2, 3, 6) : max((steps + 1) / 2, 4);
    // Samples only cover the dense layer; the halo beyond it is analytic.
    float dense = m < shell ? sqrt(shell * shell - m * m) : 0; float s0 = max(start, -dense), s1 = min(end, dense);
    // Two layers that thin out on their own: clear air, and dust or haze that hugs the ground. Over the Earth, ozone high up drinks orange light and turns the late twilight blue.
    float3 rayleigh = s.air.rgb * s.airShape.z, mie = s.haze.rgb * s.haze.w * s.airShape.z, clear = 0, dusty = 0, lost = 0; float depth = 0, low = 0.34, reachR = 1 / scale; float3 ozone = int(s.axisY.w + 0.5) == 1 ? float3(0.42, 1.05, 0.05) : float3(0);
    float cosine = dot(d, L), phaseR = 0.75 * (1 + cosine * cosine), g = 0.74, phaseM = 0.45 * (1 - g * g) / pow(1 + g * g - 2 * g * cosine, 1.5) + 0.35;
    if (s1 > s0) {
        float jitter = hash12(in.position.xy) , foot = hit ? s1 : 0, a0 = sign(s0 - foot) * sqrt(abs(s0 - foot)), a1 = sign(s1 - foot) * sqrt(abs(s1 - foot)), da = (a1 - a0) / steps;
        for (int i = 0; i < steps; i++) {
            float a = a0 + (i + 0.35 + 0.3 * jitter) * da, x = foot + a * abs(a), step_ = 2 * abs(a) * da; float3 q = d * x - p; float r = length(q), up = max(r - 1, 0.0), rho = exp(-up / scale), dust = exp(-up / (scale * low)), layer = max(0.0, 1 - abs(up / scale - 2.9) / 1.7);
            // The way to the Sun grows without a jump through sunset, so the shadow of the world itself rises into the air.
            float mu = dot(q, L) / r, lit = smoothstep(-0.30, 0.02, mu); if (lit <= 0) { lost += (rayleigh * rho + mie * dust + ozone * layer) * step_; depth += rho * step_; continue; }
            float mass = airMass(r * reachR, mu) * scale; float3 sunlight = exp(-(rayleigh * rho * 3.4 + mie * dust * low * 2.2 + ozone * 1.9 * (mu < 0.12 ? 0.7 : 0.25)) * mass) * lit, through = sunlight * exp(-lost);
            clear += rho * step_ * through; dusty += dust * step_ * through; lost += (rayleigh * rho + mie * dust + ozone * layer) * step_; depth += rho * step_;
        }
    }
    float3 color = (clear * rayleigh * phaseR + dusty * mie * phaseM * 1.7) * s.air.w * 0.78;
    float alpha = 1 - exp(-dot(rayleigh + mie, float3(0.33)) * depth * 0.9);
    // Closest point to the ray decides how sunlit the halo is there.
    float3 rim = hit ? normalize(d * end - p) : b > 0 ? -p / max(m, 1e-4) : -normalize(c); float side = smoothstep(-0.65, 0.75, dot(rim, L)), lift = mix(s.airShape.w, 1.0, side * side);
    // Air in another body's shadow is dark too.
    float3 sunlight_ = s.disc.z > 0.5 ? sunlightAt(s, rim) : float3(1); color *= sunlight_; lift *= max(sunlight_.r, 0.06);
    if (!hit) {
        float x = (nearest - 1) / s.airShape.y, halo = 0.62 * exp(-x * 3.4) + 0.30 * exp(-x * 1.15) + 0.9 * exp(-x * 16); halo *= smoothstep(4.6, 2.6, x);
        // Near the terminator the lowest air glows orange and red under the blue.
        float dusk = exp(-pow((dot(rim, L) + 0.02) / 0.16, 2.0)) * exp(-x * 9) * saturate(s.airShape.z - 0.6); float3 warm = mix(float3(1), exp(-s.air.rgb * float3(0.5, 1.4, 2.6)) * 1.9, dusk * saturate(s.air.b * 1.4));
        color += mix(s.air.rgb, float3(1), 0.35 * exp(-x * 20)) * warm * halo * lift * s.air.w * 0.62;
    } else if (hit) {
        float f = 1 - saturate(dot(rim, -d)), fresnel = pow(f, 5) * 0.80 + pow(f, 2.4) * 0.10;
        color += s.air.rgb * fresnel * lift * s.air.w * 0.72; alpha = max(alpha, 0.35 * pow(f, 6));
    }
    float at = hit ? (b + end) * 0.9995 : (b > 0 ? b * 0.999 : reach * 0.5);
    SurfaceOut out; out.color = float4(color, saturate(alpha));
    out.depth = saturate(frame.forward.w / max(at / stretch * s.center.w * dot(normalize(in.ray), frame.forward.xyz), frame.forward.w));
    return out;
}

// MARK: - Corona

vertex SphereOut coronaVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, spheres[instance].center.xyz, spheres[instance].center.w * 6);
}

fragment SurfaceOut coronaFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant Sphere &s = spheres[in.id]; float3 d = normalize(in.ray), c = s.center.xyz / s.center.w; float b = dot(c, d); float3 p = c - b * d; float m = length(p), time = s.sun.w;
    if (b < 0 || m > 6) discard_fragment();
    float3 dir = -p / max(m, 1e-4); float x = max(m - 1, 0.0);
    float rays = fbm(noiseMap, dir * 5.5 + float3(0, 0, time * 0.006), 4, 0.6).w, fine = fbm(noiseMap, dir * 19 + x * 0.35 - time * 0.01, 3, 0.6).w;
    float glow = 0.75 * exp(-x * 13) + 0.20 * exp(-x * 3.2) * (1 + 1.5 * rays + 0.7 * fine) + 0.034 * exp(-x * 0.95) * (1 + 1.3 * rays);
    glow *= smoothstep(6.0, 3.2, m) * smoothstep(0.94, 1.004, m);
    float3 color = mix(float3(1.0, 0.36, 0.07), float3(1.0, 0.70, 0.36), exp(-x * 5)) * glow * 1.9;
    // Prominences: loops of plasma standing on the limb.
    float3 e1 = frame.right.xyz, e2 = frame.up.xyz; float2 q = float2(dot(dir, e1), dot(dir, e2)) * m;
    for (int i = 0; i < 9; i++) {
        float k = i, life = fract(time * 0.004 + hash11(k + 3.1)), a = 6.2831853 * hash11(k * 7.3 + floor(time * 0.004 + hash11(k + 3.1)) * 1.7), size = mix(0.05, 0.19, pow(hash11(k * 3.7 + 1.2), 2.0));
        float2 u = float2(cos(a), sin(a)), v = float2(-u.y, u.x); float2 l = float2(dot(q, v), dot(q, u) - 0.985);
        l += 0.012 * float2(fine, rays); float r = length(l * float2(1.0, 0.72 + 0.5 * hash11(k + 8.8))), w = size * 0.16;
        float arc = exp(-pow((r - size) / w, 2.0)) * smoothstep(-0.01, 0.02, l.y), veil = exp(-r / size * 2.2) * step(0.0, l.y) * 0.35;
        color += float3(2.4, 0.62, 0.12) * (arc + veil) * sin(3.14159 * life) * 1.1 * smoothstep(0.985, 1.0, m);
    }
    // Volumetric magnetic coronal filaments and bold curved CME flux-rope arch + detached bow-shock crescent.
    float cmePower = max(s.colorB.w, 0.20);
    float theta = atan2(q.y, q.x);
    float streamer = pow(saturate(0.5 + 0.5 * sin(theta * 5.0 + rays * 2.2 - time * 0.05)), 3.0) * exp(-x * 1.35);
    color += float3(1.05, 0.58, 0.22) * streamer * (0.28 + 0.35 * cmePower) * smoothstep(5.2, 1.3, m) * smoothstep(0.98, 1.04, m);
    // Primary erupting curved magnetic flux-rope arch on the upper-left solar limb (distinctly curved loop + detached shock front).
    float cmePulse = 0.85 + 0.15 * sin(time * 0.18);
    float a1 = 0.88;
    float2 u1 = float2(cos(a1), sin(a1)), v1 = float2(-u1.y, u1.x);
    float2 l1 = float2(dot(q, v1), dot(q, u1) - 0.94);
    l1 += 0.025 * float2(fine - 0.5, rays - 0.5);
    float r1 = length(l1 * float2(0.86, 0.72));
    float loopSize = 0.68 * cmePulse;
    float archMask = smoothstep(-0.04, 0.08, l1.y) * smoothstep(0.97, 1.02, m);
    float loopCore = exp(-pow((r1 - loopSize) / 0.052, 2.0)) * archMask;
    float loopSheath = exp(-pow((r1 - loopSize) / 0.145, 2.0)) * archMask;
    float braid = 0.70 + 0.30 * sin(atan2(l1.y, l1.x) * 16.0 - time * 0.7 + fine * 3.0);
    float cavity = exp(-pow(r1 / (loopSize * 0.82), 2.0)) * archMask * 0.22 * (0.6 + 0.4 * rays);
    // Detached curved CME bow-shock crescent leading ahead of the flux rope (~1.08 R_sun off the limb).
    float shockSize = 1.08 * cmePulse;
    float shockLead = smoothstep(0.18, 0.72, l1.y / max(r1, 1e-3));
    float shockArc = exp(-pow((r1 - shockSize) / 0.068, 2.0)) * archMask * shockLead;
    float shockHalo = exp(-pow((r1 - shockSize) / 0.18, 2.0)) * archMask * shockLead * 0.45;
    float3 cmeCol = float3(3.6, 2.1, 0.85) * loopCore * braid
                  + float3(2.5, 0.68, 0.18) * loopSheath * (0.75 + 0.45 * fine)
                  + float3(1.4, 0.34, 0.12) * cavity
                  + float3(3.2, 1.45, 0.55) * shockArc * (0.8 + 0.4 * fine)
                  + float3(2.1, 0.42, 0.24) * shockHalo;
    color += cmeCol * (0.25 + 1.45 * cmePower);
    // Secondary curved magnetic prominence arch on the lower-left limb.
    float a2 = 2.45;
    float2 u2 = float2(cos(a2), sin(a2)), v2 = float2(-u2.y, u2.x);
    float2 l2 = float2(dot(q, v2), dot(q, u2) - 0.96);
    float r2 = length(l2 * float2(0.92, 0.78));
    float archMask2 = smoothstep(-0.02, 0.06, l2.y) * smoothstep(0.97, 1.02, m);
    float loop2 = exp(-pow((r2 - 0.40) / 0.045, 2.0)) * archMask2;
    float sheath2 = exp(-pow((r2 - 0.40) / 0.11, 2.0)) * archMask2;
    color += (float3(3.0, 1.5, 0.55) * loop2 + float3(2.2, 0.55, 0.16) * sheath2 * 0.65) * (0.20 + 1.05 * cmePower);
    color *= s.colorA.w;
    SurfaceOut out; out.color = float4(color, 0); out.depth = saturate(frame.forward.w / max(b * s.center.w * dot(d, frame.forward.xyz), frame.forward.w)); return out;
}

// MARK: - Rocks

struct Rock { float4 position; float4 spin; };      // w: size; rotation axis and angle
struct RockOut { float4 position [[position]]; float3 normal; float3 world; float3 sun; float tone; };

vertex RockOut rockVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Rock *rocks [[buffer(1)]], constant packed_float3 *mesh [[buffer(2)]], constant float4 &sunPosition [[buffer(3)]]) {
    Rock r = rocks[instance]; float3 axis = r.spin.xyz; float ca = cos(r.spin.w), sa = sin(r.spin.w);
    float3 v = mesh[id * 2], n = mesh[id * 2 + 1], squash = 0.62 + 0.38 * abs(axis.yzx); v *= squash; n = normalize(n / squash);
    float3 a = normalize(axis); v = v * ca + cross(a, v) * sa + a * dot(a, v) * (1 - ca); n = n * ca + cross(a, n) * sa + a * dot(a, n) * (1 - ca);
    RockOut o; o.world = r.position.xyz + v * r.position.w; o.position = frame.viewProjection * float4(o.world, 1); o.normal = n; o.sun = normalize(sunPosition.xyz - r.position.xyz); o.tone = 0.55 + 0.45 * fract(r.spin.w * 7.7);
    return o;
}

fragment float4 rockFragment(RockOut in [[stage_in]]) {
    float l = saturate(dot(normalize(in.normal), in.sun)); return float4(float3(0.62, 0.52, 0.42) * in.tone * (l * 1.5 + 0.05), 1);
}

// MARK: - Comets

struct Comet { float4 bounds, head, axis, bend, color; };   // w: radius, coma radius, kind (0 dust, 1 ions, 2 coma), seed, brightness

vertex SphereOut cometVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Comet *comets [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, comets[instance].bounds.xyz, comets[instance].bounds.w);
}

/// A tail is a widening tube of glowing dust or ions around the curve head + axis s + bend s². The coma is a halo whose density falls with the square of distance.
fragment SurfaceOut cometFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Comet *comets [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant Comet &q = comets[in.id]; float3 d = normalize(in.ray), h = q.head.xyz, color = 0; float coma = q.head.w, at = 0, pixel = length(fwidth(d)) * 0.7;
    if (q.axis.w > 1.5) {
        float b = dot(h, d), x = max(length(h - b * d) / coma, 0.0025), start = -b / coma; if (x > 6) discard_fragment();
        float column = (M_PI_F / 2 - atan(start / x)) / x * 0.030; column /= 1 + 0.12 * column;
        // From inside, the haze thins out so that the nucleus stays in view.
        float near = saturate(length(h) / (coma * 0.6)), veil = exp(-x * x * 0.16) * smoothstep(6.0, 2.0, x);
        color = (mix(float3(0.22, 0.85, 0.62), float3(1.0, 0.93, 0.78), exp(-x * 1.6)) * column) * veil * q.color.w * mix(0.012, 1.0, near * near); at = max(b, length(h) * 0.5);
    } else {
        bool ions = q.axis.w > 0.5; float3 A = q.axis.xyz, B = q.bend.xyz; float len2 = dot(A, A), len = sqrt(len2), lo = 1e30, hi = -1e30;
        float root = coma * (ions ? 0.42 : 0.62), widen = len * (ions ? 0.035 : 0.105);
        // Where does the ray pass the tail? Each stretch of the curve is a tube that fits it closely, so the steps below fall inside the glow.
        float3 from = h; float bow = length(B) * 0.25;
        for (int i = 1; i <= 7; i++) {
            float s0 = float(i - 1) / 7.0, s = float(i) / 7.0; s0 *= s0; s *= s; float3 to = h + A * s + B * s * s, u = to - from; float L = length(u); u /= L;
            float reach = 2.5 * (root + widen * s) + bow * (s - s0) * (s - s0), c = dot(d, u), mu = -dot(from, u); float3 m = -from - u * mu, a = d - u * c; float aa = max(dot(a, a), 1e-9), mid = -dot(a, m) / aa, room = reach * reach - length_squared(m + a * mid);
            if (room > 0) {
                float half_ = sqrt(room / aa), k = c < 0 ? min(c, -1e-6) : max(c, 1e-6), t0 = (-reach - mu) / k, t1 = (L + reach - mu) / k;
                float near = max(mid - half_, min(t0, t1)), far = min(mid + half_, max(t0, t1)); if (far > near) { lo = min(lo, near); hi = max(hi, far); }
            }
            from = to;
        }
        lo = max(lo, 0.0); if (hi <= lo) discard_fragment();
        const int steps = length(h) < coma * 60 ? 22 : 8; float dt = (hi - lo) / steps, jitter = hash12(in.position.xy), sum = 0, inner = 0, weight = 0;     // seen from close by the ray crosses more of the tail
        float3 e = normalize(cross(A, abs(A.z) < 0.9 * len ? float3(0, 0, 1) : float3(1, 0, 0))), k = cross(A / len, e); float skew = dot(A, B) / len2, tight = ions ? 2.308 : 1.875, fade = ions ? 1.1 : 1.7;
        for (int i = 0; i < steps; i++) {
            float t = lo + (i + 0.25 + 0.5 * jitter) * dt; float3 p = d * t - h; float s = dot(p, A) / len2; s = 2 * s / (1 + sqrt(max(1 + 4 * skew * s, 0.0))); if (s <= -0.01) continue;
            s = max(s, 0.0); float3 off = p - A * s - B * s * s; float R = root + widen * s, r2 = dot(off, off) / (R * R); if (s >= 1 || r2 > 9) continue;
            // The same matter spreads over a wider tube, so it thins out.
            float body = exp2(fade * log2(1 - s) - r2 * tight) * sqrt(root / R) / R * smoothstep(0.0, 0.004, s + 0.001);
            sum += body; inner += body * s; weight += body * t;
        }
        if (sum <= 0) discard_fragment(); float s = inner / sum; at = weight / sum;
        float3 p = d * at - h - A * s - B * s * s; float R = root + widen * s; float2 side = float2(dot(p, e), dot(p, k)) / R; pixel *= at / R;
        // Ion tails split into straight rays and knots. Dust shows faint bands.
        float rays = ions ? 0.55 + 1.5 * saturate(0.35 + noise(noiseMap, float3(side * 2.6, s * 1.1 - frame.sun.w * 0.004) + q.bend.w, pixel * 2.6).w * 1.1) + 0.5 * noise(noiseMap, float3(side * 6.0, s * 3.0 - frame.sun.w * 0.01) + 3.1, pixel * 6.0).w
                          : 1 + 0.42 * noise(noiseMap, float3(side * 1.5, s * 4.5) + q.bend.w, pixel * 1.5).w + 0.18 * noise(noiseMap, float3(side * 4.2, s * 9.0) + 1.7, pixel * 4.2).w;
        color = q.color.rgb * sum * dt * max(rays, 0.05) * q.color.w;
        color /= 1 + 0.55 * max3(color.r, color.g, color.b);
        // Close to the nucleus the haze is too thin to hide anything.
        float near = saturate(length(h) / (coma * 0.9)); color *= mix(0.010, 1.0, near * near); if (ions) color *= mix(0.42, 1.0, smoothstep(0.0, 0.12, s));
        color = ions ? mix(color, color * float3(1.35, 1.12, 1.0), exp(-s * 12)) : color * mix(float3(1.0, 0.97, 0.88), float3(1.0, 0.84, 0.62), saturate(s * 1.6));
    }
    SurfaceOut out; out.color = float4(min(color, 6.0), 0); out.depth = saturate(frame.forward.w / max(at * dot(d, frame.forward.xyz), frame.forward.w)); return out;
}

// MARK: - Auroras

struct Aurora { float4 center, axis, low, high, shape, sun; };  // w: body radius, angle from the pole, brightness, height; shape: seed, strength of the solar wind from 0 to 1, place of the running fold

vertex SphereOut auroraVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Aurora *lights [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, lights[instance].center.xyz, lights[instance].center.w * (1 + lights[instance].high.w * 1.05));
}

/// Curtains of light stand in an oval around each magnetic pole. Each curtain is a thin sheet, so the view ray meets it at two points at most.
fragment SurfaceOut auroraFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Aurora *lights [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant Aurora &a = lights[in.id]; float3 d = normalize(in.ray), c = a.center.xyz / a.center.w; float b = dot(c, d), H = a.high.w, time = frame.sun.w; float3 p = c - b * d; float m2 = dot(p, p), top = 1 + H, pixel = length(fwidth(d)) * 0.7 * length(c) / max(sin(a.axis.w), 0.05);
    if (m2 >= top * top || (b < 0 && dot(c, c) > top * top)) discard_fragment();
    float wall = m2 < 1 && b > 0 && dot(c, c) > 1 ? -sqrt(1 - m2) : 1e9; float3 A = a.axis.xyz, e = normalize(cross(A, abs(A.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), k = cross(A, e), color = 0;
    float da = dot(d, A), pa = dot(p, A), drift = time * 0.006, cd = cos(drift), sd = sin(drift);
    // Skip rays that hit the planet far from either polar oval before testing any sheet.
    if (wall < 1e8) {
        float xIn = max(-sqrt(top * top - m2), -b), z0 = da * xIn - pa, z1 = da * wall - pa;
        if (max(abs(z0), abs(z1)) < cos(min(a.axis.w + 0.17, 1.55))) discard_fragment();
    }
    // Both poles share one double cone, so each place where the ray meets it belongs to one pole.
    {
        for (int sheet = 0; sheet < 3; sheet++) for (int root = 0; root < 2; root++) {
            float angle = a.axis.w + (sheet - 1) * 0.026, x = 0, sign_ = 1; float2 ring = 0; float3 q = 0; bool found = true;
            for (int pass = 0; pass < 2 && found; pass++) {
                float ca = cos(angle), kk = ca * ca, A2 = da * da - kk, B2 = da * pa, C2 = pa * pa - kk * m2, disc = B2 * B2 - A2 * C2; found = disc >= 0 && abs(A2) > 1e-6; if (!found) break;
                x = (B2 + (root ? 1 : -1) * sqrt(disc)) / A2; q = d * x - p;
                if (pass == 0) { float rough = length_squared(q); if (x <= -b - 0.12 || x > wall + 0.12 || rough < 0.64 || rough > (1.25 + H) * (1.25 + H)) { found = false; break; } sign_ = dot(q, A) < 0 ? -1 : 1; }
                ring = normalize(float2(dot(q, e), dot(q, k)));
                if (pass == 0) angle += (0.026 + 0.034 * a.shape.y) * noise(noiseMap, float3(ring * 1.7, sheet * 2.3 + a.shape.x + time * 0.016), pixel * 1.7).w + (sheet == 1 ? (0.006 + 0.020 * a.shape.y) * noise(noiseMap, float3((ring.x * cd + ring.y * sd) * 7, (ring.y * cd - ring.x * sd) * 7, sheet * 1.3 + time * 0.040), pixel * 7).w : 0.0);
            }
            if (!found || dot(q, A) * sign_ <= 0 || x <= -b || x > wall) continue;
            float r = length(q), h = (r - 1) / H; if (h < 0.10 || h > 1) continue;
            float3 out = q / r, flat_ = normalize(A * sign_ - dot(A * sign_, out) * out);
            float grain = saturate(0.50 + 0.9 * noise(noiseMap, float3(ring * 21, sheet * 3.7 + time * 0.07), pixel * 21).w + (sheet == 1 ? 0.5 * noise(noiseMap, float3(ring * 60, sheet * 5.1 - time * 0.12), pixel * 60).w : 0.0)), patch_ = saturate(0.45 + 1.4 * noise(noiseMap, float3(ring * 1.3, a.shape.x + sheet + time * 0.018), pixel * 1.3).w);
            // In a gust a bright fold runs along the curtain, away from midnight.
            float run = a.shape.z + time * 0.05, fold = ring.x * cos(run) + ring.y * sin(run), surge = a.shape.y * pow(max(fold, 0.0), 14.0); patch_ = saturate(patch_ + surge * 0.8) * (1 + surge * 0.9);
            float rise = smoothstep(0.10, 0.20, h) * exp(-(h - 0.18) * mix(9.0, 3.2, grain)), slant = min(1 / max(abs(dot(d, flat_)), 0.10), 5.0), night = mix(1.0, 0.16, smoothstep(-0.12, 0.35, dot(out, a.sun.xyz)));
            color += mix(a.low.rgb, a.high.rgb, smoothstep(0.16, 0.62, h)) * rise * grain * patch_ * slant * night * (sheet == 1 ? 1.0 : 0.55);
        }
    }
    // A soft glow fills the oval between the curtains.
    float shell = 1 + H * 0.2; if (m2 < shell * shell) {
        float x = -sqrt(shell * shell - m2); if (x > -b) { float3 out = (d * x - p) / shell; float from = acos(clamp(abs(dot(out, A)), 0.0, 1.0)), w = (from - a.axis.w) / 0.060; color += a.low.rgb * exp(-w * w) * 0.085 * mix(1.0, 0.10, smoothstep(-0.12, 0.30, dot(out, a.sun.xyz))); }
    }
    float at = wall < 1e8 ? (b + wall) * 0.999 : max(b, 1e-3);
    SurfaceOut out; out.color = float4(color * a.low.w, 0); out.depth = saturate(frame.forward.w / max(at * a.center.w * dot(d, frame.forward.xyz), frame.forward.w)); return out;
}
