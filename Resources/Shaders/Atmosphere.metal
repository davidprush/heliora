// Air close to the camera: scattering tables after Hillaire (2020), and volumetric clouds. Follows Heliora.metal in one library.

struct AirFrame {
    float4 rayleigh;        // scattering for each km; w: scale height in km
    float4 dust;            // the same for dust and haze
    float4 absorbed;        // absorption by dust; w: share of light thrown back
    float4 throwing;        // forward throw for red, green and blue
    float4 layer;           // absorption in a layer; w: its middle height
    float4 shape;           // radius of the ground, top of the air, half width of the layer, ground albedo
    float4 up;              // away from the ground at the camera; w: height in km
    float4 east, side;      // level axes, the first one towards the Sun; w: opacity, brightness of full sunlight
    float4 sun;             // direction; w: share that no moon hides
    float4 reach;           // length of the haze volume in km, the Sun's angular radius, seconds, near plane
    float4 bodyX, bodyY, bodyZ;     // body axes in the world; w: where the camera is in the cloud pattern, in km
    float4 deck;            // base, top, density for each km, kind of cloud
    float4 cloud;           // colour; w: extra cover
    float4 puff;            // size of puffs in km, strength of high cloud, width of the weather map in km, strength of shadows
    float4 sky;             // light from the whole sky at the clouds; w: height of high cloud
    float4 pick;            // body axes of the camera's zenith; w: 1 for the Earth's weather
    float4 mapX, mapY;      // rows that turn a level place around the camera into one on the weather map; z: shift in km; w of the first: width of the map
};

struct Medium { float3 rayleigh, dust, lost; };

static Medium airAt(constant AirFrame &a, float h) {
    h = max(h, 0.0); Medium m; m.rayleigh = a.rayleigh.rgb * exp(-h / a.rayleigh.w); float d = exp(-h / a.dust.w); m.dust = a.dust.rgb * d;
    m.lost = m.rayleigh + m.dust + a.absorbed.rgb * d + a.layer.rgb * max(0.0, 1 - abs(h - a.layer.w) / a.shape.z); return m;
}

/// Distance to a sphere around the body's centre, or -1. The nearest hit in front counts.
static float toShell(float r, float mu, float radius) {
    float disc = r * r * (mu * mu - 1) + radius * radius; if (disc < 0) return -1;
    float q = sqrt(disc), b = r * mu, near = -b - q, far = -b + q; return near > 0 ? near : far > 0 ? far : -1;
}

constexpr sampler tableSampler(filter::linear, address::clamp_to_edge);
constexpr sampler nearestSampler(filter::nearest, address::clamp_to_edge);

/// Light that comes from space down to a height, by the slope of the way out.
static float3 lightFromSpace(constant AirFrame &a, texture2d<float> table, float r, float mu) {
    float R = a.shape.x, T = a.shape.y, H = sqrt(T * T - R * R); r = clamp(r, R, T); float rho = sqrt(max(r * r - R * R, 0.0)), d = max(-r * mu + sqrt(max(r * r * (mu * mu - 1) + T * T, 0.0)), 0.0), lo = T - r, hi = rho + H;
    float2 uv = float2((d - lo) / max(hi - lo, 1e-3), rho / H); return table.sample(tableSampler, uv * float2(255.0 / 256, 63.0 / 64) + float2(0.5 / 256, 0.5 / 64), level(0)).rgb;
}
/// The same, with the ground in the way and the Sun's disc sinking behind it bit by bit.
static float3 sunFromSpace(constant AirFrame &a, texture2d<float> table, float r, float mu) {
    float dip = -sqrt(max(1 - a.shape.x * a.shape.x / (r * r), 0.0)); return lightFromSpace(a, table, r, max(mu, dip)) * smoothstep(-a.reach.y, a.reach.y, mu - dip);
}

kernel void airTransmittance(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], texture2d<float, access::write> out [[texture(0)]]) {
    float R = a.shape.x, T = a.shape.y, H = sqrt(T * T - R * R); float2 uv = float2(id) / float2(255, 63); float rho = uv.y * H, r = sqrt(rho * rho + R * R), lo = T - r, hi = rho + H, d = lo + uv.x * (hi - lo);
    float mu = d < 1e-3 ? 1 : clamp((H * H - rho * rho - d * d) / (2 * r * d), -1.0, 1.0); float3 depth = 0; const int steps = 48;
    for (int i = 0; i < steps; i++) { float t = (i + 0.5) / steps * d; depth += airAt(a, sqrt(r * r + t * t + 2 * r * mu * t) - R).lost * (d / steps); }
    out.write(float4(exp(-depth), 1), id);
}

/// Light scattered more than once, from the sums over all directions of the second scattering and of the share passed on.
kernel void airManyScatter(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], texture2d<float, access::write> out [[texture(0)]], texture2d<float> table [[texture(1)]]) {
    float2 uv = float2(id) / 31; float mu = uv.x * 2 - 1, r = a.shape.x + max(uv.y * (a.shape.y - a.shape.x), 0.01); float3 L = float3(sqrt(max(1 - mu * mu, 0.0)), 0, mu), sum = 0, pass = 0; const int turns = 8, steps = 20;
    for (int i = 0; i < turns; i++) for (int j = 0; j < turns; j++) {
        float z = 1 - 2 * (j + 0.5) / turns, f = 6.2831853 * (i + 0.5) / turns; float3 d = float3(sqrt(1 - z * z) * cos(f), sqrt(1 - z * z) * sin(f), z);
        float ground = z < 0 ? toShell(r, z, a.shape.x) : -1, end = ground > 0 ? ground : toShell(r, z, a.shape.y), dt = end / steps; float3 through = 1;
        for (int k = 0; k < steps; k++) {
            float t = (k + 0.5) * dt; float3 p = float3(0, 0, r) + d * t; float q = length(p); Medium m = airAt(a, q - a.shape.x); float3 step_ = exp(-m.lost * dt), all = m.rayleigh + m.dust, part = through * (1 - step_) / max(m.lost, 1e-7);
            sum += part * all * sunFromSpace(a, table, q, dot(p, L) / q) / (4 * M_PI_F); pass += part * all; through *= step_;
        }
        if (ground > 0) { float3 p = float3(0, 0, r) + d * ground; float c = dot(p, L) / a.shape.x; sum += through * a.shape.w / M_PI_F * saturate(c) * sunFromSpace(a, table, a.shape.x + 0.01, c); }
    }
    float share = 1.0 / float(turns * turns); out.write(float4(sum * share / (1 - min(pass * share, 0.97)), 1), id);
}

static float3 dustPhase(float3 g, float c, float back) { float3 f = (1 - g * g) / (4 * M_PI_F * pow(1 + g * g - 2 * g * c, 1.5)); float b = 0.3, k = (1 - b * b) / (4 * M_PI_F * pow(1 + b * b + 2 * b * c, 1.5)); return mix(f, float3(k), back); }

/// Light scattered towards the camera over one stretch of a ray. Positions are level with the camera: x to the Sun's side, z up.
static float3 airStretch(constant AirFrame &a, texture2d<float> table, texture2d<float> many, float3 from, float3 d, float t0, float t1, int steps, thread float3 &through) {
    float3 L = float3(dot(a.sun.xyz, a.east.xyz), 0, dot(a.sun.xyz, a.up.xyz)), sum = 0; float c = dot(d, L), dt = (t1 - t0) / steps; float3 round_ = 3 / (16 * M_PI_F) * (1 + c * c), dusty = dustPhase(a.throwing.rgb, c, a.absorbed.w);
    for (int i = 0; i < steps; i++) {
        float3 p = from + d * (t0 + (i + 0.35) * dt); float r = length(p), mu = dot(p, L) / r, h = r - a.shape.x; Medium m = airAt(a, h);
        float3 sun = sunFromSpace(a, table, r, mu) * a.sun.w, more = many.sample(tableSampler, (float2(mu * 0.5 + 0.5, saturate(h / (a.shape.y - a.shape.x))) * 31 + 0.5) / 32, level(0)).rgb, step_ = exp(-m.lost * dt);
        sum += through * (1 - step_) / max(m.lost, 1e-7) * (sun * (m.rayleigh * round_ + m.dust * dusty) + more * (m.rayleigh + m.dust)); through *= step_;
    }
    return sum;
}

/// Sky-view table: the lower half is under the horizon. Rows crowd towards the horizon, where the light changes fastest.
static float2 skyPlace(constant AirFrame &a, float3 d) {
    float r = a.shape.x + a.up.w, dip = acos(clamp(sqrt(max(r * r - a.shape.x * a.shape.x, 0.0)) / r, -1.0, 1.0)), horizon = M_PI_F - dip, angle = acos(clamp(d.z, -1.0, 1.0)); float v;
    if (angle < horizon) v = 0.5 * (1 - sqrt(max(1 - angle / horizon, 0.0))); else v = 0.5 + 0.5 * sqrt(saturate((angle - horizon) / dip));
    float level_ = length(d.xy), u = sqrt(saturate(0.5 - 0.5 * (level_ < 1e-5 ? 1 : d.x / level_))); return float2(u * 191.0 / 192 + 0.5 / 192, v * 107.0 / 108 + 0.5 / 108);
}
kernel void airSkyView(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], texture2d<float, access::write> out [[texture(0)]], texture2d<float> table [[texture(1)]], texture2d<float> many [[texture(2)]]) {
    float2 uv = float2(id) / float2(191, 107); float r = a.shape.x + a.up.w, dip = acos(clamp(sqrt(max(r * r - a.shape.x * a.shape.x, 0.0)) / r, -1.0, 1.0)), horizon = M_PI_F - dip, x = uv.y < 0.5 ? 1 - uv.y * 2 : uv.y * 2 - 1;
    float angle = uv.y < 0.5 ? horizon * (1 - x * x) - 1e-4 : horizon + dip * x * x + 1e-4, cosine = 1 - 2 * uv.x * uv.x, s = sin(angle); float3 d = float3(s * cosine, s * sqrt(max(1 - cosine * cosine, 0.0)), cos(angle));
    float top = a.shape.y, start = 0; if (r > top) { start = toShell(r, d.z, top); if (start < 0) { out.write(float4(0, 0, 0, 1), id); return; } }
    float ground = toShell(r, d.z, a.shape.x), end; if (ground > 0) end = ground; else { float b = r * d.z; end = -b + sqrt(max(b * b - r * r + top * top, 0.0)); }
    float3 through = 1, sum = 0, from = float3(0, 0, r); float length_ = end - start; const int parts = 32; float last = start;
    // Longer steps farther out, except from space, where the dense air is at the far end.
    for (int i = 1; i <= parts; i++) { float f = float(i) / parts, t = start + length_ * (r > top ? 1 - (1 - f) * (1 - f) : f * f); sum += airStretch(a, table, many, from, d, last, t, 1, through); last = t; }
    out.write(float4(sum * a.side.w, dot(through, float3(0.3333))), id);
}

constant int hazeSide = 32;
/// Haze between the camera and what it sees, in a box that fills the picture. Slices crowd towards the camera.
kernel void airHaze(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], constant Frame &frame [[buffer(1)]], texture3d<float, access::write> out [[texture(0)]], texture2d<float> table [[texture(1)]], texture2d<float> many [[texture(2)]]) {
    float2 q = (float2(id) + 0.5) / hazeSide * 2 - 1; float3 w = normalize(frame.forward.xyz + frame.right.xyz * q.x * frame.right.w - frame.up.xyz * q.y * frame.up.w), d = float3(dot(w, a.east.xyz), dot(w, a.side.xyz), dot(w, a.up.xyz));
    float3 from = float3(0, 0, a.shape.x + a.up.w), through = 1, sum = 0; float last = 0;
    for (int k = 0; k < hazeSide; k++) { float f = float(k + 1) / hazeSide, t = a.reach.x * f * f; sum += airStretch(a, table, many, from, d, last, t, 2, through); last = t; out.write(float4(sum * a.side.w, dot(through, float3(0.3333))), uint3(id, k)); }
}
static float4 hazeAt(constant AirFrame &a, texture3d<float> haze, float2 uv, float far) {
    float w = sqrt(saturate(far / a.reach.x)) * hazeSide; float4 h = haze.sample(tableSampler, float3(uv, (w - 0.5) / hazeSide), level(0)); return mix(float4(0, 0, 0, 1), h, saturate(w));
}

struct SkyOut { float4 color [[color(0), index(0)]]; float4 through [[color(0), index(1)]]; };

/// The whole sky, over the stars, the Sun and everything beyond the air.
fragment SkyOut airSkyFragment(ScreenOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant AirFrame &a [[buffer(1)]], texture2d<float> table [[texture(12)]], texture2d<float> sky [[texture(13)]], texture3d<float> haze [[texture(14)]]) {
    float2 q = in.uv * 2 - 1; float3 w = normalize(frame.forward.xyz + frame.right.xyz * q.x * frame.right.w - frame.up.xyz * q.y * frame.up.w), d = float3(dot(w, a.east.xyz), dot(w, a.side.xyz), dot(w, a.up.xyz)); float r = a.shape.x + a.up.w, open = a.east.w;
    float ground = d.z < 0 ? toShell(r, d.z, a.shape.x) : -1, enters = r > a.shape.y ? toShell(r, d.z, a.shape.y) : 0; float3 light = 0, through = 1;
    if (enters >= 0) {
        light = sky.sample(tableSampler, skyPlace(a, d), level(0)).rgb;
        if (ground > 0) through = float3(hazeAt(a, haze, in.uv, ground).a); else { float x = r > a.shape.y ? a.shape.y : r, mu = r > a.shape.y ? (r * d.z + enters) / x : d.z; through = lightFromSpace(a, table, x, mu); if (r > a.shape.y) through = lightFromSpace(a, table, x, -mu); }
    }
    if (ground <= 0) { float away = acos(clamp(dot(w, a.sun.xyz), -1.0, 1.0)); light += through * 34 * a.sun.w * smoothstep(a.reach.y * 1.12, a.reach.y * 0.92, away); }
    SkyOut o; o.color = float4(light * open, 0); o.through = float4(mix(float3(1), through, open), 1); return o;
}

// MARK: - Clouds

static float cell(float3 p, int wrap) {
    float3 i = floor(p), f = p - i; float best = 2;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float3 g = float3(x, y, z), c = i + g; c -= floor(c / wrap) * wrap; float3 e = g + hash33(c + 17.3 * wrap) - f; best = min(best, dot(e, e)); }
    return 1 - saturate(sqrt(best));
}
/// Tiling cloud noise: billows joined with soft noise, then three finer layers of billows.
kernel void cloudNoise(uint3 id [[thread_position_in_grid]], texture3d<float, access::write> out [[texture(0)]], texture3d<float> noiseMap [[texture(1)]]) {
    float3 p = (float3(id) + 0.5) / 128; float a = cell(p * 4, 4), b = cell(p * 8, 8), c = cell(p * 16, 16), d = cell(p * 32, 32); float soft = 0, gain = 0.55; for (int i = 0; i < 4; i++) { soft += noiseMap.sample(wrapSampler, p * float(1 << i), level(0)).w * gain; gain *= 0.52; }
    float billow = a * 0.625 + b * 0.25 + c * 0.125; soft = saturate(0.5 + 0.75 * soft); out.write(float4(saturate((soft - (billow - 1)) / (2 - billow)), b * 0.625 + c * 0.25 + d * 0.125, c * 0.6 + d * 0.4, d), id);
}

/// Cover around the camera on a round map that is finest under it.
static float2 weatherPlace(constant AirFrame &a, float3 p) { float2 q = float2(dot(a.mapX.xy, p.xy) + a.mapX.z, dot(a.mapY.xy, p.xy) + a.mapY.z); float far = length(q); return 0.5 + (far < 1e-4 ? float2(0) : q / far) * 0.5 * sqrt(saturate(far / a.mapX.w)); }
kernel void cloudWeather(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], texture2d<float, access::write> out [[texture(0)]], texture3d<float> noiseMap [[texture(1)]]) {
    float2 q = (float2(id) + 0.5) / 512 * 2 - 1; float rho = length(q), far = min(rho * rho, 1.0) * a.puff.z; float2 way = rho < 1e-4 ? float2(0) : q / rho; float angle = far / a.shape.x;
    float3 u = a.up.xyz * cos(angle) + (a.east.xyz * way.x + a.side.xyz * way.y) * sin(angle), n = float3(dot(u, a.bodyX.xyz), dot(u, a.bodyY.xyz), dot(u, a.bodyZ.xyz)); float cover, high;
    if (a.pick.w > 0.5) {
        cover = cloudCover(noiseMap, n, a.reach.z, 6); float4 patches = noise(noiseMap, n * 260 + 3.3), wide = noise(noiseMap, n * 61 + 9.1); cover = saturate(cover * (0.50 + 0.60 * patches.w + 0.40 * wide.w) + 0.62 * smoothstep(-0.10, 0.60, patches.w + 0.6 * wide.w));
        high = smoothstep(0.05, 0.55, fbm(noiseMap, float3(n.xy * 30, n.z * 70) + 0.8 * noise(noiseMap, n * 24).xyz, 4, 0.6).w + 0.12);
    } else {
        float bands = sin(n.z * 46 + 2.4 * noise(noiseMap, n * 7).w) * 0.18, size = a.shape.x / (a.puff.x * 7); cover = saturate(a.cloud.w + bands * step(1.5, a.deck.w) * step(20000.0, a.shape.x) + 0.62 * fbm(noiseMap, float3(n.xy, n.z * 1.8) * size + 2.2, 4, 0.55).w);
        high = smoothstep(0.0, 0.6, fbm(noiseMap, float3(n.xy * 24, n.z * 90) + 5.1, 4, 0.6).w + 0.10);
    }
    out.write(float4(cover, high, 0, 0), id);
}

/// How thick a cloud is at a point, in shares of full density.
static float coverAt(constant AirFrame &a, texture2d<float> weather, float3 p) { return saturate(weather.sample(tableSampler, weatherPlace(a, p), level(0)).r); }
static float cloudAt(constant AirFrame &a, texture3d<float> puffs, float cover, float3 pattern, float h, float fine) {
    float x = (h - a.deck.x) / (a.deck.y - a.deck.x); if (x <= 0 || x >= 1) return 0;
    if (cover < 0.02) return 0;
    // Puffs have flat bases and round heads. Heads grow taller where the cover is thick.
    float tall = a.deck.w > 1.5 ? 0.75 + 0.25 * cover : 0.30 + 0.70 * cover, shape = smoothstep(0.0, a.deck.w > 1.5 ? 0.25 : 0.07, x) * (1 - smoothstep(tall * 0.45, tall, x)); float3 q = pattern / (a.puff.x * 4); float4 n = puffs.sample(wrapSampler, q, level(0));
    float body = n.r * 0.80 + n.g * 0.20, d = saturate((body * shape - (1 - cover) * 0.92) / max(cover, 0.05)); if (d <= 0) return 0;
    if (fine > 0) { float4 e = puffs.sample(wrapSampler, q * 5.3 + 0.37, level(0)); float edge = mix(e.g, 1 - e.g, saturate(x * 4)) * 0.34 + (1 - e.b) * 0.10; d = saturate((d - edge * (1 - d)) / (1 - edge * 0.6));
        // Close by, wisps come loose from the edges.
        if (fine > 1 && d > 0) { float w = 1 - puffs.sample(wrapSampler, q * 19.7 + 0.71, level(0)).g; d = saturate(d - w * (fine - 1) * 0.42 * (1 - d)); } }
    return d * sqrt(d) * mix(0.55, 1.0, x);
}

static float gap_(float n) { return n > 6 ? 2.0 : n > 2 ? 1.4 : 1.0; }
struct CloudStep { float4x4 back; uint4 place; float4 size; };        // from this view to the last picture; place of the pixel among four, number of the step, whether the last picture may be used; size of the picture, share of a new pixel, clamp

/// Marches through the cloud layer for one of every four pixels of the half-size picture. The second picture holds how far away the clouds are.
kernel void cloudMarch(uint2 id [[thread_position_in_grid]], constant AirFrame &a [[buffer(0)]], constant Frame &frame [[buffer(1)]], constant CloudStep &step [[buffer(2)]], texture2d<float, access::write> out [[texture(0)]], texture2d<float, access::write> far [[texture(1)]],
                       texture2d<float> table [[texture(2)]], texture2d<float> weather [[texture(3)]], texture3d<float> puffs [[texture(4)]], texture3d<float> haze [[texture(5)]], texture3d<float> noiseMap [[texture(6)]]) {
    float2 uv = (float2(id * 2 + step.place.xy) + 0.5) / step.size.xy, s = uv * 2 - 1; float3 w = normalize(frame.forward.xyz + frame.right.xyz * s.x * frame.right.w - frame.up.xyz * s.y * frame.up.w), d = float3(dot(w, a.east.xyz), dot(w, a.side.xyz), dot(w, a.up.xyz));
    float r = a.shape.x + a.up.w, low = a.shape.x + a.deck.x, high = a.shape.x + a.deck.y, h = a.up.w, ground = d.z < 0 ? toShell(r, d.z, a.shape.x) : -1, t0 = 0, t1 = -1; bool inside = false;
    if (h < a.deck.x) { if (ground < 0) { t0 = toShell(r, d.z, low); t1 = toShell(r, d.z, high); } }
    else if (h > a.deck.y) { t0 = d.z < 0 ? toShell(r, d.z, high) : -1; if (t0 >= 0) { t1 = toShell(r, d.z, low); if (t1 < 0) { float b = r * d.z; t1 = -b + sqrt(max(b * b - r * r + high * high, 0.0)); } } else t0 = 0; }
    else { inside = true; t1 = d.z < 0 ? toShell(r, d.z, low) : -1; if (t1 < 0) t1 = toShell(r, d.z, high); if (ground > 0 && a.deck.x < 0) t1 = ground; }
    float limit = a.puff.z * 0.96, thick = a.deck.y - a.deck.x; t1 = min(t1, min(limit, t0 + thick * 18));
    float3 L = float3(dot(a.sun.xyz, a.east.xyz), 0, dot(a.sun.xyz, a.up.xyz)), body = float3(a.bodyX.w, a.bodyY.w, a.bodyZ.w), dBody = float3(dot(w, a.bodyX.xyz), dot(w, a.bodyY.xyz), dot(w, a.bodyZ.xyz)), sBody = float3(dot(a.sun.xyz, a.bodyX.xyz), dot(a.sun.xyz, a.bodyY.xyz), dot(a.sun.xyz, a.bodyZ.xyz));
    float c = dot(d, L), through = 1, reach = 0, weight = 0; float3 sum = 0, from = float3(0, 0, r); float jitter = fract(52.9829189 * fract(0.06711056 * id.x + 0.00583715 * id.y) + 0.61803399 * float(step.place.z >> 2));
    float ph[3]; for (int k = 0; k < 3; k++) { float f = pow(0.55, float(k)), g1 = 0.80 * f, g2 = -0.25 * f; ph[k] = mix((1 - g1 * g1) / pow(1 + g1 * g1 - 2 * g1 * c, 1.5), (1 - g2 * g2) / pow(1 + g2 * g2 - 2 * g2 * c, 1.5), 0.42) * 0.25 * pow(0.62, float(k)); }
    ph[0] += 0.05 * (1 - 0.94 * 0.94) / pow(1 + 0.94 * 0.94 - 2 * 0.94 * c, 1.5);        // the silver lining around the Sun
    if (t1 > t0 && t0 < limit && a.deck.z > 0) {
        const int steps = 84; float full = a.deck.z, size = a.puff.x / 3.2, way = t0, gap = 0, slim = inside ? 1e6 : thick / ((h > 25 ? 4.0 : 11.0) * max(abs(dot(from + d * t0, d) / length(from + d * t0)), 0.09));
        for (int i = 0; i < steps; i++) {
            // Steps grow with distance, and long ones pass over clear air.
            float dt = min(clamp(way * 0.018, 0.055 * size, 3.0 * size) * gap_(gap), slim), t = way + dt * jitter; way += dt; if (t > t1) break; float3 p = from + d * t; float height = length(p) - a.shape.x, cover = coverAt(a, weather, p), dense = cloudAt(a, puffs, cover, body + dBody * t, height, t < 30 * size ? 1 + saturate(1.25 - t / (6 * size)) : 0); if (dense <= 0.001) { gap += 1; continue; } gap = 0;
            // Steps towards the Sun, each longer than the one before, so clouds stand in their own shade and in that of their neighbours.
            float shade = 0, at = 0, next = thick * (h > 40 ? 0.08 : h > 25 ? 0.05 : 0.035); for (int k = 0; k < (h > 40 ? 2 : h > 25 ? 3 : 4); k++) { float m = at + next * 0.5; float3 g = p + L * m; shade += cloudAt(a, puffs, cover, body + dBody * t + sBody * m, length(g) - a.shape.x, 0) * next; at += next; next *= 2.6; }
            float up = length(p), depth = shade * full; float3 sun = sunFromSpace(a, table, up, dot(p, L) / up) * a.sun.w * a.side.w / M_PI_F; float glow = 0; for (int k = 0; k < 3; k++) glow += ph[k] * exp(-depth * pow(0.38, float(k)));
            float powder = 1 - 0.55 * exp(-dense * full * 0.5 - depth * 1.4); float x = saturate((height - a.deck.x) / thick); float3 light = sun * glow * powder * 4.6 + a.sky.rgb * (0.38 + 0.62 * x);
            float step_ = exp(-dense * full * dt), part = through * (1 - step_); sum += a.cloud.rgb * light * part; reach += t * part; weight += part; through *= step_; if (through < 0.05) { through = 0; break; }
        }
    }
    // Thin high cloud is one sheet of ice.
    if (a.puff.y > 0) {
        float at = h < a.sky.w ? (ground > 0 ? -1 : toShell(r, d.z, a.shape.x + a.sky.w)) : d.z < 0 ? toShell(r, d.z, a.shape.x + a.sky.w) : -1;
        if (at > 0 && at < limit) {
            float3 p = from + d * at, q = body + dBody * at; float cover = weather.sample(tableSampler, weatherPlace(a, p), level(0)).g, fibre = noise(noiseMap, float3(q.x * 0.10, q.y * 0.10 + q.x * 0.03, q.z * 0.55) , at * 0.0012).w * 0.6 + noise(noiseMap, q * float3(0.7, 0.35, 1.3), at * 0.003).w * 0.35;
            float slant = max(abs(dot(p, d) / length(p)), 0.10), alpha = saturate(cover * (0.75 + 0.9 * fibre)) * a.puff.y; alpha = (1 - exp(-alpha * 0.7 / slant)) * smoothstep(limit, limit * 0.4, at); float3 light = (sunFromSpace(a, table, length(p), dot(p, L) / length(p)) * a.sun.w * a.side.w / M_PI_F * (0.42 + 0.35 * ph[0] * 4) + a.sky.rgb * 0.5) * a.cloud.rgb;
            if (h < a.sky.w) { sum += through * light * alpha; reach += through * alpha * at; weight += through * alpha; through *= 1 - alpha; } else { sum = sum * (1 - alpha) + light * alpha; reach = reach * (1 - alpha) + at * alpha; weight = weight * (1 - alpha) + alpha; through *= 1 - alpha; }
        }
    }
    float mean = weight > 1e-4 ? reach / weight : limit; float4 air = hazeAt(a, haze, uv, mean); float alpha = 1 - through; sum = sum * air.a + air.rgb * alpha;
    // Far clouds sink into the haze at the edge of the weather map.
    float fade = smoothstep(limit, limit * 0.72, mean); out.write(float4(sum, alpha) * fade, id); far.write(float4(mean), id);
}

/// Joins the new pixels with the picture of the last frame, which is moved to where its clouds are now.
kernel void cloudResolve(uint2 id [[thread_position_in_grid]], constant Frame &frame [[buffer(1)]], constant CloudStep &step [[buffer(2)]], texture2d<float, access::write> out [[texture(0)]], texture2d<float, access::write> outFar [[texture(1)]],
                         texture2d<float> fresh [[texture(2)]], texture2d<float> freshFar [[texture(3)]], texture2d<float> last [[texture(4)]], texture2d<float> lastFar [[texture(5)]]) {
    int2 most = int2(fresh.get_width(), fresh.get_height()) - 1, c = min(int2(id / 2), most); bool own = all((id & 1) == step.place.xy);
    // The spread of the new pixels around this one tells which old colours can still be right.
    float4 mean = 0, square = 0, least = 1e9, top = -1e9; float near = 1e9; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { int2 q = clamp(c + int2(x, y), int2(0), most); float4 v = fresh.read(uint2(q)); mean += v; square += v * v; least = min(least, v); top = max(top, v); near = min(near, freshFar.read(uint2(q)).r); }
    mean /= 9; float4 spread = sqrt(max(square / 9 - mean * mean, 0.0)); float4 now; float far;
    if (own) { now = fresh.read(uint2(c)); far = freshFar.read(uint2(c)).r; }
    else { float2 at = (float2(id) - float2(step.place.xy)) * 0.5 + 0.5; now = fresh.sample(tableSampler, at / float2(fresh.get_width(), fresh.get_height()), level(0)); far = freshFar.read(uint2(clamp(int2(at), int2(0), most))).r; }
    float4 color = now; float2 s = (float2(id) + 0.5) / step.size.xy * 2 - 1; float3 w = normalize(frame.forward.xyz + frame.right.xyz * s.x * frame.right.w - frame.up.xyz * s.y * frame.up.w);
    if (step.place.w > 0) {
        float4 p = step.back * float4(w * (now.a > 0.02 ? far : near), 1); float2 uv = p.xy / p.w * float2(0.5, -0.5) + 0.5;
        if (p.w > 0 && all(uv > 0) && all(uv < 1)) {
            float4 old = last.sample(tableSampler, uv, level(0));
            if (step.size.w > 0) old = clamp(old, max(least - 0.02, mean - spread * 1.6), min(top + 0.02, mean + spread * 1.6));
            color = mix(old, now, own ? step.size.z : step.size.w * 0.06); float before = lastFar.sample(nearestSampler, uv, level(0)).r; if (!own && step.size.w <= 0) far = before;
            // A pixel that shows an older cloud also keeps its distance, or the ground would hide it.
            if (now.a <= 0.02 && color.a > 0.002) far = min(far, min(before, near));
        }
    }
    out.write(color, id); outFar.write(float4(far), id);
}

struct CloudOut { float4 color [[color(0)]]; float depth [[depth(any)]]; };
fragment CloudOut cloudFragment(ScreenOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant AirFrame &a [[buffer(1)]], texture2d<float> clouds [[texture(15)]], texture2d<float> far [[texture(16)]]) {
    float2 px = 0.72 / float2(clouds.get_width(), clouds.get_height()), taps[4] = { float2(-0.6, -0.9), float2(0.9, -0.6), float2(0.6, 0.9), float2(-0.9, 0.6) }; float4 c = clouds.sample(tableSampler, in.uv, level(0)) * 2; for (int i = 0; i < 4; i++) c += clouds.sample(tableSampler, in.uv + taps[i] * px, level(0)); c /= 6;
    if (c.a < 0.0004) discard_fragment();
    float4 around = far.gather(tableSampler, in.uv); float nearest_ = min(min(around.x, around.y), min(around.z, around.w));
    float2 q = in.uv * 2 - 1; float3 w = normalize(frame.forward.xyz + frame.right.xyz * q.x * frame.right.w - frame.up.xyz * q.y * frame.up.w); CloudOut o; o.color = c * a.east.w; o.depth = saturate(frame.forward.w / max(nearest_ * dot(w, frame.forward.xyz), frame.forward.w)); return o;
}

/// Share of sunlight left under the clouds at a place on the ground.
static float underClouds(constant AirFrame &a, texture2d<float> weather, float3 view) {
    if (a.puff.w <= 0) return 1;
    float3 L = a.sun.xyz; float mu = max(dot(L, a.up.xyz), 0.12), rise = max(mix(a.deck.x, a.deck.y, 0.35) - (a.up.w + dot(view, a.up.xyz)), 0.0); float3 p = view + L * (rise / mu); float2 q = float2(dot(p, a.east.xyz), dot(p, a.side.xyz));
    float cover = weather.sample(tableSampler, weatherPlace(a, float3(q, 0)), level(0)).r; return 1 - a.puff.w * smoothstep(0.30, 0.75, cover);
}

// MARK: - Eye adaptation

/// Middle brightness of the picture without black space. The result glides towards what an eye would settle on.
kernel void meterExposure(device float4 &state [[buffer(0)]], constant Frame &frame [[buffer(1)]], texture2d<float> scene [[texture(0)]]) {
    float sum = 0, weight = 0, seen = 0; const int w = 48, h = 30;
    for (int j = 0; j < h; j++) for (int i = 0; i < w; i++) {
        float2 uv = (float2(i, j) + 0.5) / float2(w, h); float l = dot(scene.sample(tableSampler, uv, level(0)).rgb, float3(0.2126, 0.7152, 0.0722)); if (!(l > 0.0008)) continue;
        float2 q = uv - 0.5; float k = (1.2 - dot(q, q) * 1.6) * (0.03 + smoothstep(0.0, 0.08, l));   // dark sky counts for little
        sum += log2(min(l, 8.0)) * k; weight += k; seen += 1;
    }
    float lit = seen / float(w * h), wanted = 1; if (weight > 0) wanted = clamp(exp2(frame.adapt.x * smoothstep(0.10, 0.55, lit) * (log2(0.26) - sum / weight)), frame.adapt.y, frame.adapt.z);
    float now = state.x <= 0 || frame.adapt.w >= 1 ? wanted : exp2(mix(log2(state.x), log2(wanted), frame.adapt.w)); state = float4(now, wanted, lit, 0);
}
