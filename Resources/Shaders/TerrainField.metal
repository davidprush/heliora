#include <metal_stdlib>
using namespace metal;

// Ground height, the same function as HeightField.swift. Big numbers are split on the CPU in double precision: each octave
// arrives as a whole cell and a place inside it for the centre of a tile, and only the small offset from there is worked out here.

struct TerrainOctave {
    int4 cell;                      // w: seed
    float4 place;                   // w: frequency in cells for each radius
    float4 more;                    // height in metres or crater density, crater weight, copy of the orbital craters, order
};
struct Landform {
    float4 direction;               // w: reach in radii
    float4 axis;                    // w: width over length
    float4 shape;                   // kind, height in metres, extra, seed
    float4 tint;                    // w: strength
};
struct TerrainTile {
    float4 out, across, upward;     // cube face axes; w: tangents of the centre angles, length of the unscaled centre
    float4 centre;                  // direction of the centre; w: half width in radians
    float4 longitude;               // cosine and sine of the centre longitude, distance from the axis, height along it
    float4 mapPlace;                // place in the map cell, then cells for each radian across and down
    int4 mapCell;                   // cell, then map size
    float4 scale;                   // radius in km, centre height in km, texel and parent texel in radii
    float4 style;                   // calm, wild, ridges, sea level in metres
    float4 more;                    // complex crater radius in km, km for each map cell, 1 with a map, 1 with a sea
    uint4 counts;                   // octaves, crater layers, landforms, slot
    TerrainOctave octaves[42];
    float4 landforms[16];           // offset of the centre from each landform; w: which one
};

static uint terrainHash(int3 c, uint seed) {
    uint h = uint(c.x) * 0x8da6b343u ^ uint(c.y) * 0xd8163841u ^ uint(c.z) * 0xcb1ab31fu ^ seed;
    h ^= h >> 13; h *= 0x5bd1e995u; h ^= h >> 15; h *= 0x2c1b3c6du; h ^= h >> 14; return h;
}
static float3 terrainRandom(uint h) { return float3(h & 1023, (h >> 10) & 1023, (h >> 20) & 1023) / 1023.0; }

static float terrainNoise(int3 cell, float3 f, uint seed) {
    float3 s = f * f * f * (f * (f * 6 - 15) + 10); float v = 0;
    // The first step of terrainHash is shared by the eight corners. Whole-number products are slow on the GPU.
    const uint3 m = uint3(0x8da6b343u, 0xd8163841u, 0xcb1ab31fu), near = uint3(cell) * m, far = near + m;
    for (int k = 0; k < 8; k++) {
        bool3 o = bool3(k & 1, k & 2, k & 4); uint3 c = select(near, far, o); uint h = c.x ^ c.y ^ c.z ^ seed;
        h ^= h >> 13; h *= 0x5bd1e995u; h ^= h >> 15; h *= 0x2c1b3c6du; h ^= h >> 14;
        float3 g = terrainRandom(h) * 2 - 1, w = select(1 - s, s, o);
        v += w.x * w.y * w.z * dot(g, f - float3(o));
    }
    return v;
}
static float terrainNoise(float3 p, uint seed) { float3 c = floor(p); return terrainNoise(int3(c), p - c, seed); }
static float terrainFbm(float3 p, uint seed, int octaves) { float sum = 0, a = 1, f = 1; for (int i = 0; i < octaves; i++) { sum += a * terrainNoise(p * f, seed + uint(i)); a *= 0.5; f *= 2; } return sum; }

/// The hash of the orbital crater layers, written out so that no step is fused and the CPU gets the same bits.
static float3 orbitHash(float3 id) {
    #pragma METAL fp contract(off)
    float3 p = id * float3(.1031, .1030, .0973); p -= floor(p);
    float a = p.x * (p.y + 33.33), b = p.y * (p.x + 33.33), c = p.z * (p.z + 33.33), s = (a + b) + c;
    p = float3(p.x + s, p.y + s, p.z + s);
    float3 r = float3((p.x + p.y) * p.z, (p.x + p.x) * p.y, (p.y + p.x) * p.x); return r - floor(r);
}

/// Edge distance and value of random cells.
static float2 terrainCells(float3 p, uint seed) {
    float3 base = floor(p); float first = 9, second = 9, value = 0;
    // The middle cell goes first, so that most of the others drop out.
    for (int j = 0; j < 27; j++) {
        int k = (j + 13) % 27; float3 id = base + float3(k % 3 - 1, k / 3 % 3 - 1, k / 9 - 1), gap = max(abs(id + 0.5 - p) - 0.3, 0.0); if (dot(gap, gap) >= second * second) continue;        // its point cannot be near enough
        float3 r = terrainRandom(terrainHash(int3(id), seed)); float d = length(id + 0.2 + 0.6 * r - p);
        if (d < first) { second = first; first = d; value = r.x; } else if (d < second) second = d;
    }
    return float2(second - first, value);
}

/// Presses one landform into the ground. e is the offset from its centre in radii.
static void landform(constant Landform &l, float3 e, thread float &h, thread float &sea) {
    float3 w = e / l.direction.w; float x = length(w); if (x >= 2) return;
    float2 q = float2(dot(w, l.axis.xyz), dot(w, cross(l.direction.xyz, l.axis.xyz))); float H = l.shape.y, p = l.shape.z, ratio = l.axis.w; uint seed = uint(l.shape.w); int kind = int(l.shape.x);
    if ((kind == 3 || kind == 5 || kind == 8) && abs(q.x) >= 1) return;
    // Long and narrow shapes have faded away well before the edge of their circle.
    if ((kind == 3 && abs(q.y) > 5.0 * ratio) || (kind == 5 && abs(q.y) > 4.0 * ratio) || (kind == 8 && abs(q.y) > 3.2 * ratio)) return;
    switch (kind) {
        case 1: {                   // crater
            float y = x * (1 + 0.08 * terrainFbm(w * 3, seed, 3)), rim = y < 1 ? smoothstep(0.72, 1.0, y) : exp(-(y - 1) * 5);
            h += -H * (1 - smoothstep(0.52, 1.0, y)) + 0.24 * H * rim * (1 - smoothstep(1.6, 2.0, x)) + (x < 0.2 ? p * H * (1 - x / 0.2) * (0.8 + 0.5 * terrainNoise(w * 14, seed + 9)) : 0.0); break; }
        case 2: {                   // volcano
            float y = x * (1 + 0.10 * terrainFbm(w * 3, seed, 3)), slope = max(0.0, 1 - y);
            h += H * (slope * (0.75 + 0.25 * slope) + p * (1 - smoothstep(0.90, 1.0, y))) - 0.12 * H * (1 - smoothstep(0.10, 0.13, x)); break; }
        case 3: {                   // canyon
            float v = q.y / ratio + 0.9 * terrainFbm(w * 5, seed, 4), end = 1 - smoothstep(0.75, 1.0, abs(q.x)), t = 1 - smoothstep(0.30, 1.0, abs(v));
            float steps = t * 6, level = floor(steps), stepped = (level + smoothstep(0.45, 1.0, steps - level)) / 6, rim = abs(v) - 1.4;
            h += end * (-H * (0.35 * t + 0.65 * stepped) + p * H * exp(-rim * rim * 4)); break; }
        case 4:                     // basin
            h += -H * (1 - smoothstep(0.15, 1.0, x)) + 0.14 * H * cos(2 * M_PI_F * x * p) * (1 - smoothstep(0.75, 1.35, x)) * smoothstep(0.12, 0.3, x); break;
        case 5: {                   // ridge
            float v = q.y / ratio + 0.25 * terrainFbm(w * 14, seed, 3);
            h += H * exp(-v * v * 2) * (1 - smoothstep(0.8, 1.0, abs(q.x))) * (0.85 + 0.5 * terrainFbm(w * 22, seed + 5, 3)); break; }
        case 6: {                   // massif
            float y = x * (1 + 0.30 * terrainFbm(w * 3, seed, 4)), slope = max(0.0, 1 - y), n = terrainNoise(w * 4, seed + 7), m = terrainNoise(w * 9, seed + 8);
            h += H * slope * (1 - slope * 0.15) * (1 + (0.30 - 1.1 * abs(n) - 0.6 * abs(m)) * smoothstep(0.0, 0.25, x)); break; }
        case 7: case 13: {          // plain, with or without churning cells
            float mask = 1 - smoothstep(0.80, 1.02, x + 0.20 * terrainFbm(w * 3, seed, 4)), level = H + 0.05 * (h - H);
            if (l.shape.x > 12 && mask > 0) level += 90 * (smoothstep(0.0, 0.22, terrainCells(w * p, seed).x) - 0.7);
            h += (level - h) * mask; break; }
        case 8: {                   // cliff
            float window = 1 - smoothstep(0.55, 1.0, abs(q.x)), v = q.y / ratio + 0.35 * terrainFbm(w * 5, seed, 4), up = smoothstep(-0.12, 0.12, v);
            h += H * window * (up * (1 - smoothstep(0.4, 2.6, v)) - p * smoothstep(-2.2, -0.12, v) * (1 - up)); break; }
        case 9: {                   // sea
            float shore = 1 - x - 0.75 * terrainFbm(w * 3.2, seed, 6) * smoothstep(0.25, 0.7, x);
            if (shore > 0) { h = H; sea = 1; } else h = H + (max(h, H + 2) - H) * smoothstep(0.0, 0.22, -shore); break; }
        case 10: {                  // broken ice
            float mask = 1 - smoothstep(0.7, 1.0, x + 0.35 * terrainFbm(w * 3, seed, 3)); if (mask <= 0) break; float2 c = terrainCells(w * p, seed); float top = smoothstep(0.02, 0.10, c.x);
            h += mask * H * ((c.y - 0.35) * top - 0.45 * (1 - top)); break; }
        case 11:                    // lava lake
            h += -H * (1 - smoothstep(0.93, 1.0, x * (1 + 0.14 * terrainFbm(w * 3, seed, 3)))); break;
        default: break;
    }
}

/// Colour of a landform: mixes its tint into the ground and returns the glow of lava.
static float landformTint(constant Landform &l, float3 e, thread float3 &albedo) {
    float3 w = e / l.direction.w; float x = length(w); if (x >= 2 || l.tint.w <= 0) return 0;
    float2 q = float2(dot(w, l.axis.xyz), dot(w, cross(l.direction.xyz, l.axis.xyz))); uint seed = uint(l.shape.w); int kind = int(l.shape.x);
    // Long shapes end at both tips, so most of the ground around them needs no more work.
    if ((kind == 3 || kind == 5 || kind == 8) && abs(q.x) >= 1) return 0;
    if ((kind == 3 && abs(q.y) > 2.95 * l.axis.w) || (kind == 5 && abs(q.y) > 3.6 * l.axis.w) || (kind == 8 && abs(q.y) > 1.7 * l.axis.w)) return 0;
    float n = terrainFbm(w * 4, seed + 21, 4), mask = 0, glow = 0;
    switch (int(l.shape.x)) {
        case 1: mask = (1 - smoothstep(0.55, 1.25, x + 0.2 * n)) * (0.75 + 0.4 * n) ; break;
        case 2: mask = exp(-x * x * 4) * (0.8 + 0.6 * n); break;
        case 3: { float v = abs(q.y / l.axis.w + 0.9 * terrainFbm(w * 5, seed, 4)); mask = (1 - smoothstep(0.7, 1.25, v)) * (1 - smoothstep(0.75, 1.0, abs(q.x))); break; }
        case 5: { float v = q.y / l.axis.w + 0.25 * terrainFbm(w * 14, seed, 3); mask = exp(-v * v * 1.4) * (1 - smoothstep(0.8, 1.0, abs(q.x))); break; }
        case 8: { float v = q.y / l.axis.w + 0.35 * terrainFbm(w * 5, seed, 4); mask = exp(-v * v * 9) * (1 - smoothstep(0.55, 1.0, abs(q.x))); break; }
        case 9: mask = smoothstep(-0.03, 0.02, 1 - x - 0.75 * terrainFbm(w * 3.2, seed, 6) * smoothstep(0.25, 0.7, x)); break;
        case 11: {
            float y = x * (1 + 0.14 * terrainFbm(w * 3, seed, 3)); mask = 1 - smoothstep(0.95, 1.05, y);
            // Lava shows through cracks in the crust and along the shore.
            float2 c = terrainCells(w * 11, seed + 3); glow = l.shape.z * mask * saturate((1 - smoothstep(0.0, 0.10, c.x)) * 0.9 + smoothstep(0.80, 0.96, y) * 0.9 + 0.5 * smoothstep(0.25, 0.6, n)); break; }
        case 12: mask = l.shape.z > 0 ? exp(-pow((x + 0.05 * n - l.shape.z) / 0.13, 2.0)) : exp(-x * x * 3.4) * saturate(0.75 + 1.1 * n); break;
        default: mask = 1 - smoothstep(0.75, 1.05, x + 0.25 * n); break;
    }
    albedo = mix(albedo, l.tint.rgb * (1 + 0.35 * n), saturate(mask * l.tint.w)); return glow;
}

/// One value of a measured map.
static float mapValue(texture2d<uint> map, int2 at, int2 size) {
    if (at.y < 0) { at.y = -1 - at.y; at.x += size.x / 2; } else if (at.y >= size.y) { at.y = 2 * size.y - 1 - at.y; at.x += size.x / 2; }
    at.x = ((at.x % size.x) + size.x) % size.x; return float(map.read(uint2(at)).r) - 32768;
}
/// Cubic B-spline: height and slope for each cell.
static float3 mapSample(texture2d<uint> map, int2 cell, float2 f, int2 size) {
    float2 g = 1 - f, f2 = f * f, f3 = f2 * f; float2 w[4] = { g * g * g / 6, (3 * f3 - 6 * f2 + 4) / 6, (-3 * f3 + 3 * f2 + 3 * f + 1) / 6, f3 / 6 }, d[4] = { -g * g / 2, (3 * f2 - 4 * f) / 2, (-3 * f2 + 2 * f + 1) / 2, f2 / 2 };
    float3 sum = 0;
    for (int j = 0; j < 4; j++) for (int i = 0; i < 4; i++) { float v = mapValue(map, cell + int2(i - 1, j - 1), size); sum += v * float3(w[i].x * w[j].y, d[i].x * w[j].y, w[i].x * d[j].y); }
    return sum;
}

/// Tangent and arc tangent that stay exact for tiny angles, where the built-in ones move in steps.
static float2 fineTan(float2 x) { float2 q = x * x; return select(tan(x), x * (1 + q * (1.0 / 3 + q * (2.0 / 15))), abs(x) < 0.06); }
static float fineAtan(float y, float x) { float r = y / x; return x > 0 && abs(r) < 0.06 ? r * (1 - r * r * (1.0 / 3 - r * r * 0.2)) : atan2(y, x); }

/// Offset of a point of a tile from its centre, in radii. a runs from -1 to 1.
static float3 tileOffset(constant TerrainTile &t, float2 a) {
    float2 c = float2(t.out.w, t.across.w), s = fineTan(a * t.centre.w), rise = (1 + c * c) * s / (1 - c * s); float L0 = t.upward.w;
    float3 p0 = t.out.xyz + t.across.xyz * c.x + t.upward.xyz * c.y, dp = t.across.xyz * rise.x + t.upward.xyz * rise.y;
    float grow = 2 * dot(p0, dp) + dot(dp, dp), L1 = sqrt(L0 * L0 + grow);
    return dp / L1 - p0 * (grow / (L0 * L1 * (L0 + L1)));
}

static float craterBowl(float x) { float b = max(1 - x * x, 0.0), e = x - 1; return (-0.30 * b * (1 - 0.35 * b) + 0.075 * exp(-e * e * 14)) * (1 - smoothstep(1.3, 1.6, x)); }

struct Ground { float height; float sea; float fresh; };    // metres; 1 on a sea; bright ejecta

/// Ground at an offset from the centre of a tile, with detail down to about two texels.
static Ground terrainGround(constant TerrainTile &t, constant Landform *landforms, texture2d<uint> map, float3 offset, float texel) {
    Ground o; o.sea = 0; o.fresh = 0; float h = 0, rugged = 0.5, radius = t.scale.x;
    if (t.more.z > 0.5) {
        float2 lon = t.longitude.xy; float rho0 = t.longitude.z, z0 = t.longitude.w, x = rho0 * lon.x + offset.x, y = rho0 * lon.y + offset.y, rho = sqrt(x * x + y * y);
        float turn = fineAtan(lon.x * offset.y - lon.y * offset.x, lon.x * x + lon.y * y);
        float grow = 2 * rho0 * (lon.x * offset.x + lon.y * offset.y) + dot(offset.xy, offset.xy), change = rho + rho0 > 0 ? grow / (rho + rho0) : 0, z = z0 + offset.z;
        float rise = fineAtan(offset.z * rho0 - z0 * change, rho * rho0 + z * z0);
        float2 at = t.mapPlace.xy + float2(turn * t.mapPlace.z, -rise * t.mapPlace.w), whole = floor(at); float3 m = mapSample(map, t.mapCell.xy + int2(whole), at - whole, t.mapCell.zw);
        h = m.x; float across = max(rho, 0.05); rugged = min(sqrt(m.y * m.y / (across * across) + m.z * m.z) / t.more.y / 28, 1.6);
    }
    float region = 0;
    for (uint k = 0; k < t.counts.x; k++) {
        constant TerrainOctave &w = t.octaves[k]; float fade = 1 - smoothstep(0.25, 0.5, w.place.w * texel); if (fade <= 0) break;
        if (w.more.x == 0 && k > 6) continue;
        float3 p = w.place.xyz + offset * w.place.w, c = floor(p); float n = terrainNoise(w.cell.xyz + int3(c), p - c, uint(w.cell.w));
        if (k == 3) region += n; else if (k == 6) region += 0.6 * n;
        float share = k < 7 ? 1 : t.style.x + (t.style.y - t.style.x) * smoothstep(-0.22, 0.36, region + rugged - 0.5);
        n += (0.42 - 2 * abs(n) - n) * t.style.z; h += n * w.more.x * share * fade;
    }
    for (uint i = 0; i < t.counts.y; i++) {
        constant TerrainOctave &w = t.octaves[26 + i]; float fade = 1 - smoothstep(0.12, 0.45, w.place.w * texel); if (fade <= 0) break;
        float3 p = w.place.xyz + offset * w.place.w, low = floor(p - 0.5); float size = radius / w.place.w, sum = 0;
        for (int k = 0; k < 8; k++) {
            float3 id = low + float3(k & 1, (k >> 1) & 1, k >> 2); int3 whole = w.cell.xyz + int3(id); float3 r = w.more.z > 0.5 ? orbitHash(float3(whole)) : terrainRandom(terrainHash(whole, uint(w.cell.w)));
            if (r.z > w.more.x) continue;
            float s = 0.13 + 0.31 * r.x * r.x, x = length(p - (id + 0.5 + (r - 0.5) * 0.55)) / s; if (x > 1.6) continue;
            float km = s * size; sum += craterBowl(x) * km * 1000 * (0.35 + 0.65 * r.y) * (km < t.more.x ? 1 : pow(t.more.x / km, 0.7));
            if (r.y > 0.86) o.fresh += (1 - smoothstep(0.6, 1.6, x)) * 0.5 * fade;
        }
        h += sum * fade * w.more.y;
    }
    for (uint i = 0; i < t.counts.z; i++) { float4 l = t.landforms[i]; landform(landforms[uint(l.w)], l.xyz + offset, h, o.sea); }
    if (t.more.w > 0.5 && h < t.style.w) { h = t.style.w; o.sea = 1; }
    o.height = h; return o;
}
