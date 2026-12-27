// ISV Meridian: brushed titanium plates, charcoal heat tiles, glowing radiators and a glass canopy, lit by the Sun, by the world below and by the ship's own drive.

struct HullVertex { packed_float3 position; float material; packed_float3 normal; float occlusion; };
struct HullOut { float4 position [[position]]; float3 local; float3 normal; float3 localNormal; float3 world; float3 shadow; float material [[flat]]; float occlusion; };

/// Radiator panels slide in to their hinge line when they fold.
static float3 folded(float3 p, float material, constant Frame &frame) {
    if (material < 2.5 || material > 3.5) return p;
    float out = mix(0.07, 1.0, frame.panelsPort.w), side = p.y < 0 ? -1.0 : 1.0, reach = abs(p.y) - 9.55;
    return float3(p.x + (1 - out) * reach * 0.9, side * (9.55 + reach * out), p.z + (1 - out) * reach * 0.20);
}

/// Working share of the radiator panel at a point on the hull.
static float panelHealth(float3 p, constant Frame &frame) {
    int k = clamp(int(floor((-12.45 - p.x - (abs(p.y) - 9.6) * 0.2) / 5.4)), 0, 2);
    return p.y > 0 ? frame.panelsPort[k] : frame.panelsStarboard[k];
}

vertex HullOut hullVertex(uint id [[vertex_id]], constant Frame &frame [[buffer(0)]], constant HullVertex *mesh [[buffer(1)]]) {
    HullVertex v = mesh[id]; HullOut o; float3 place = folded(float3(v.position), v.material, frame); float4 w = frame.shipMatrix * float4(place, 1);
    o.world = w.xyz; o.position = frame.viewProjection * float4(w.xyz, 1); o.local = v.position; o.localNormal = v.normal;
    o.normal = (frame.shipMatrix * float4(v.normal, 0)).xyz / frame.shipState.z; o.material = v.material; o.occlusion = v.occlusion;
    float4 s = frame.shadowMatrix * float4(place + float3(v.normal) * 0.12, 1); o.shadow = float3(s.xy * float2(0.5, -0.5) + 0.5, s.z); return o;
}

vertex float4 hullShadowVertex(uint id [[vertex_id]], constant Frame &frame [[buffer(0)]], constant HullVertex *mesh [[buffer(1)]]) { return frame.shadowMatrix * float4(folded(float3(mesh[id].position), mesh[id].material, frame), 1); }

/// Distance to the nearest edge of an irregular tiling, and the id of its cell.
static float3 shards(float2 p) {
    float2 cell = floor(p), f = fract(p), best = 0, id = 0; float near = 8;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) { float2 g = float2(i, j), o = 0.5 + 0.36 * (hash22(cell + g) * 2 - 1), r = g + o - f; float d = dot(r, r); if (d < near) { near = d; best = r; id = cell + g; } }
    float edge = 8;
    for (int j = -2; j <= 2; j++) for (int i = -2; i <= 2; i++) { float2 g = float2(i, j) + floor(best + f), o = 0.5 + 0.36 * (hash22(cell + g) * 2 - 1), r = g + o - f; if (dot(r - best, r - best) > 1e-4) edge = min(edge, dot(0.5 * (best + r), normalize(r - best))); }
    return float3(edge, id);
}

/// What a point of the hull is made of. The slope is in ship axes and bends the normal.
struct HullLook { float3 albedo, f0, glow, slope, grain; float2 rough; float ao; };

/// Distance to the nearest seam of staggered plates, the way towards it, and the plate's own number.
struct Plate { float seam; float2 towards, id; };
static Plate plateAt(float2 uv, float2 size, float slip) {
    float2 q = uv / size; q.x += 0.5 * fmod(abs(floor(q.y)), 2.0) + slip * hash11(floor(q.y) + 5); Plate p; p.id = floor(q); float2 f = fract(q) - 0.5, gap = (0.5 - abs(f)) * size;
    p.seam = min(gap.x, gap.y); p.towards = gap.x < gap.y ? float2(sign(f.x), 0) : float2(0, sign(f.y)); return p;
}

/// Light that comes back from the world below, as a mirror of the given roughness sees it: the day side, the dark side and the bright thin line of its air.
static float3 worldMirror(constant Frame &frame, float3 r, float rough) {
    float s = frame.planetAxis.w; if (s <= 0.002) return 0;
    float3 axis = frame.planetAxis.xyz; float far = 1 / s, rim = sqrt(max(1 - s * s, 0.0)), mu = dot(r, axis), soft = 0.004 + 0.75 * rough * rough, inside = smoothstep(rim - soft, rim + soft, mu);
    float3 at = normalize(r * (far * mu - sqrt(max(1 - far * far * (1 - mu * mu), 0.0))) - axis * far); float lit = dot(at, frame.sun.xyz), day = mix(saturate(lit), 0.25 + 0.5 * lit, saturate(rough) * 0.5);
    float line = exp(-pow((mu - rim) / (0.012 + soft), 2.0)) * smoothstep(-0.3, 0.5, lit) * frame.planetAlbedo.w / (1 + 40 * soft);
    return (frame.planetAlbedo.rgb * max(day, 0.0) * inside + mix(frame.planetAlbedo.rgb, float3(0.45, 0.65, 1.0), 0.6) * line) * 1.18;
}

/// Shadows that the ship throws on itself. The edge is sharp next to what casts it and softens with distance, as the Sun's disc makes it.
static float hullShadow(float3 at, depth2d<float> map) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge, compare_func::less_equal); constexpr sampler plain(filter::nearest, address::clamp_to_edge); const float texel = 1.0 / 2048;
    if (any(at.xy < 0) || any(at.xy > 1)) return 1;
    float gap = 0, found = 0; for (int i = 0; i < 4; i++) { float d = map.sample(plain, at.xy + float2(i & 1 ? 2.5 : -2.5, i & 2 ? 2.5 : -2.5) * texel); if (d < at.z - 0.0016) { gap += at.z - d; found += 1; } }
    float wide = found > 0 ? clamp(gap / found * 14, 0.8, 3.2) : 1.0, sum = 0;
    for (int i = 0; i < 9; i++) sum += map.sample_compare(soft, at.xy + float2(i % 3 - 1, i / 3 - 1) * texel * wide, at.z - 0.0016);
    return sum / 9;
}

/// Shadow maps of the ground, for the ship: from places relative to the camera to each map.
struct LandShade { float4x4 maps[4]; float4 reach; };
static float landShade(constant LandShade &f, depth2d_array<float> maps, float3 world, float3 n) {
    if (f.reach.x <= 0) return 1;
    constexpr sampler soft(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    for (int k = 0; k < 4; k++) {
        float texel = f.reach[k] * 2 / float(maps.get_width()); float4 p = f.maps[k] * float4(world + n * texel * 1.6, 1); if (max(abs(p.x), abs(p.y)) > 0.96 || p.z > 0.999) continue;
        float2 uv = p.xy * float2(0.5, -0.5) + 0.5; float sum = 0, wide = 1.4 / float(maps.get_width()); for (int i = 0; i < 4; i++) sum += maps.sample_compare(soft, uv + float2(i & 1 ? wide : -wide, i & 2 ? wide : -wide), k, p.z - 0.0002); return sum / 4;
    }
    return 1;
}

/// White armour: painted plates, and among them bare ones of brushed titanium. The upper deck carries the canopy.
static HullLook armourLook(float3 p, float3 ln, float2 uv, float3 U, float3 V, float3 view, float aa, texture3d<float> noiseMap) {
    HullLook o; Plate q = plateAt(uv, float2(3.4, 1.7), 0.23); float seam = q.seam; if (hash12(q.id + 2.5) > 0.55) { float x = uv.x / 3.4 + 0.5 * fmod(abs(floor(uv.y / 1.7)), 2.0) + 0.23 * hash11(floor(uv.y / 1.7) + 5), d = (fract(x) - 0.35) * 3.4; if (abs(d) < seam) { seam = abs(d); q.towards = float2(-sign(d), 0); } }
    float near = saturate(1.2 - aa * 4), tone = hash12(q.id + 11), line = (1 - smoothstep(0.018, 0.018 + max(aa * 1.3, 0.02), seam)) * near, bevel = (1 - smoothstep(0.02, 0.10 + aa, seam)) * near;
    float grime = fbm(noiseMap, p * 0.32, 5, 0.6).w, scratch = fbm(noiseMap, p * float3(0.35, 2.6, 2.6), 4, 0.6).w; bool bare = hash11(q.id.y * 1.7 + 31) > 0.70 || hash12(q.id + 31) > 0.93;
    // The grain runs along the ship, and on some plates across it.
    o.grain = hash12(q.id + 17) > 0.78 ? V : U; float3 across = cross(ln, o.grain); float3 fine = float3(dot(p, o.grain) * 0.45, dot(p, across) * 7.0, tone * 7.3);
    float brush = noise(noiseMap, fine, aa * 7).w + 0.6 * noise(noiseMap, fine * float3(1.7, 3.1, 1), aa * 22).w, metal = bare ? 0.60 : 0.10;
    float3 paint = mix(float3(0.76, 0.775, 0.78), float3(0.92, 0.925, 0.92), tone), titanium = mix(float3(0.62, 0.595, 0.565), float3(0.70, 0.685, 0.665), tone);
    float worn = 1 - 0.16 * saturate(grime * 2.4) - 0.13 * saturate(scratch * 1.8), soot = smoothstep(-12.0, -31.0, p.x) * (0.30 + 0.9 * saturate(scratch + 0.35)); worn *= (1 - 0.62 * line) * (1 - 0.38 * soot);
    o.albedo = paint * (1 - metal) * worn; o.f0 = mix(float3(0.05), titanium * (1 + 0.14 * brush), metal) * mix(1.0, worn, 0.7); o.rough = (bare ? float2(0.30, 0.56) : float2(0.42, 0.54)) + 0.10 * tone + 0.12 * soot; o.glow = 0; o.ao = 1 - 0.45 * line;
    o.slope = (U * q.towards.x + V * q.towards.y) * bevel * 0.42 + across * brush * (bare ? 0.055 : 0.018) + noise(noiseMap, p * 1.3).xyz * 0.014;
    // Fasteners along the seams.
    if (aa < 0.03) { float along = q.towards.x != 0 ? uv.y : uv.x; float2 r = float2(seam - 0.13, (fract(along / 0.42) - 0.5) * 0.42); float d = length(r), head = (1 - smoothstep(0.024, 0.030 + aa, d)) * (1 - smoothstep(0.012, 0.030, aa)); o.albedo *= 1 - 0.45 * head; o.f0 *= 1 - 0.35 * head; }
    // Canopy: irregular dark panes held in the white armour of the upper deck.
    float zone = length(float2(p.x + 4.5, p.y) / float2(13.0, 6.6)); if (ln.z > 0.35 && zone < 1.0) {
        float3 cell = shards(float2(p.x * 0.30 + p.y * 0.05, p.y * 0.36) + 7.3); if (hash12(cell.yz + 4.0) > 0.20 + 0.42 * smoothstep(0.55, 1.0, zone)) {
            float gap = cell.x * 2.4, glass = smoothstep(0.24, 0.24 + max(aa * 1.5, 0.03), gap), frameLine = smoothstep(0.16, 0.20, gap) * (1 - glass);
            // A dim deck lies some way under the glass, so its lamps shift against the frames as the view moves.
            float3 in_ = p - view / max(abs(dot(view, ln)), 0.25) * 1.5; float2 room = float2(in_.x / 1.9, in_.y / 1.5), f = abs(fract(room) - 0.5); float wide = aa * 0.8, lamp = smoothstep(0.09 + wide, 0.03, f.y) * smoothstep(0.42 + wide, 0.34, f.x) * step(0.55, hash12(floor(room) + 3.0)), desk = smoothstep(0.30, 0.44, f.x) * 0.10;
            o.albedo = mix(o.albedo * (1 - 0.55 * frameLine), float3(0.004, 0.005, 0.007), glass); o.f0 = mix(o.f0, float3(0.055), glass); o.rough = mix(o.rough, float2(0.06), glass); o.slope *= 1 - glass; o.ao *= 1 - 0.35 * frameLine;
            o.glow += (mix(float3(1.0, 0.72, 0.42), float3(0.45, 0.72, 1.0), hash12(floor(room) + 8.0)) * lamp * 0.34 + float3(0.05, 0.09, 0.14) * desk) * glass * (0.55 + 0.45 * step(0.5, hash12(cell.yz + 9.0)));
        }
    }
    if (abs(abs(p.y) - 3.05) < 0.09 && p.x > 9 && p.x < 22 && ln.z > 0.5) { o.albedo = float3(0.10, 0.11, 0.12); o.f0 = 0.04; }
    return o;
}

/// Charcoal: woven carbon on the nose, the spars and the fins, and rows of ceramic heat tiles over the belly and the flanks.
static HullLook charcoalLook(float3 p, float3 ln, float2 uv, float3 U, float3 V, float aa, texture3d<float> noiseMap) {
    HullLook o; float grime = fbm(noiseMap, p * 0.32, 4, 0.6).w, scratch = fbm(noiseMap, p * float3(0.35, 2.6, 2.6), 3, 0.6).w; o.glow = 0; o.grain = U; bool tiled = ln.z < 0.55 && p.x < 23.5 && p.z < 2.4 && abs(p.y) < 13;
    if (tiled) {
        Plate q = plateAt(uv, float2(1.10, 0.74), 0.0); float near = saturate(1.35 - aa * 3.2), tone = hash12(q.id + 11), old = hash12(q.id + 23), line = (1 - smoothstep(0.014, 0.014 + max(aa * 1.2, 0.012), q.seam)) * near, bevel = (1 - smoothstep(0.012, 0.060 + aa, q.seam)) * near;
        float4 pores = noise(noiseMap, p * 5.0, aa * 5);
        // Every tile was fired and set a little differently, and a few have been replaced lately.
        o.albedo = float3(0.050, 0.052, 0.057) * mix(1.0, 0.62 + 0.76 * tone, near) * (1 + 0.45 * grime + 0.18 * pores.w); if (old > 0.95) o.albedo = mix(o.albedo, float3(0.105, 0.104, 0.102), near); o.albedo += float3(0.052, 0.049, 0.045) * saturate(scratch * 1.5 - 0.1); o.albedo *= 1 - 0.78 * line;
        o.f0 = 0.035; o.rough = 0.80 + 0.14 * (tone - 0.5); o.ao = 1 - 0.6 * line; o.slope = (U * q.towards.x + V * q.towards.y) * bevel * 0.50 + (U * (tone - 0.5) + V * (old - 0.5)) * 0.045 * near + pores.xyz * 0.030;
    } else {
        Plate q = plateAt(uv, float2(3.4, 1.7), 0.23); float near = saturate(1.2 - aa * 4), tone = hash12(q.id + 11), line = (1 - smoothstep(0.018, 0.018 + max(aa * 1.3, 0.02), q.seam)) * near, weave = sin(uv.x * 26) * sin(uv.y * 26) * saturate(1 - aa * 14);
        o.albedo = float3(0.052, 0.055, 0.060) * (1 + 0.35 * tone + 0.55 * grime + 0.10 * weave) * (1 - 0.7 * line) + 0.05 * saturate(scratch * 1.5 - 0.1); o.f0 = 0.045; o.rough = float2(0.50, 0.62); o.ao = 1 - 0.4 * line;
        o.slope = (U * q.towards.x + V * q.towards.y) * line * 0.25 + (U * cos(uv.x * 26) * sin(uv.y * 26) + V * sin(uv.x * 26) * cos(uv.y * 26)) * 0.05 * saturate(1 - aa * 14) + noise(noiseMap, p * 1.3).xyz * 0.018;
    }
    if (p.x > 21.5 && ln.x > 0.15) { float2 port = float2((abs(p.y) - 3.0) / 1.05, p.z + 0.02); port.x -= clamp(round(port.x), -1.0, 1.0); float d = length(port * float2(1.05, 1.0)); o.albedo *= 1 - 0.92 * (1 - smoothstep(0.26, 0.30, d)); o.albedo += 0.10 * smoothstep(0.05, 0.0, abs(d - 0.34)); }
    return o;
}

fragment float4 hullFragment(HullOut in [[stage_in]], constant Frame &frame [[buffer(0)]], texture3d<float> noiseMap [[texture(0)]], constant LandShade &ground [[buffer(7)]], depth2d<float> shadowMap [[texture(4)]], depth2d_array<float> landMaps [[texture(7)]]) {
    float3 n = normalize(in.normal), ln = normalize(in.localNormal), v = -normalize(in.world), p = in.local; int material = int(in.material + 0.5);
    if (dot(n, v) < 0) { n = -n; ln = -ln; }
    float3x3 axes = float3x3(frame.shipMatrix[0].xyz, frame.shipMatrix[1].xyz, frame.shipMatrix[2].xyz) * (1 / frame.shipState.z); float3 al = abs(ln), viewIn = v * axes;
    // The plates are laid out on the plane that the surface faces most.
    bool top = al.z > 0.55, flank = al.y > al.x; float2 uv = top ? p.xy : flank ? p.xz : p.yz; float aa = max(length(fwidth(uv)), 1e-4);
    float3 a0 = top || flank ? float3(1, 0, 0) : float3(0, 1, 0), a1 = top ? float3(0, 1, 0) : float3(0, 0, 1), U = normalize(a0 - ln * dot(a0, ln)), V = normalize(a1 - ln * dot(a1, ln) - U * dot(a1, U));
    HullLook o; o.glow = 0; o.slope = 0; o.grain = U; o.ao = 1;
    if (material == 0) o = armourLook(p, ln, uv, U, V, viewIn, aa, noiseMap);
    else if (material == 1) o = charcoalLook(p, ln, uv, U, V, aa, noiseMap);
    else if (material == 2) {           // Nozzle metal, turned on a lathe and blued by heat
        float heat = smoothstep(-28.0, -36.0, p.x), scratch = fbm(noiseMap, p * float3(2.6, 0.5, 0.5), 3, 0.6).w, ribs = 0.5 + 0.5 * sin(p.x * 7.0), tint = noise(noiseMap, p * 0.35).w;
        o.albedo = 0.02; o.f0 = mix(float3(0.50, 0.49, 0.48), mix(float3(0.62, 0.42, 0.24), float3(0.22, 0.28, 0.58), saturate(0.55 + tint)), heat) * (1 + 0.25 * scratch) * (0.62 + 0.38 * ribs); o.rough = float2(0.46, 0.24); o.grain = normalize(cross(ln, float3(1, 0, 0)) + 1e-4); o.slope = float3(1, 0, 0) * (cos(p.x * 7.0) * 0.10 + scratch * 0.03);
        o.glow = float3(0.25, 0.55, 1.4) * frame.shipState.x * heat * 0.35;
    } else if (material == 3) {         // Radiators glow by the heat they carry, a little more where the Sun warms them too
        float fin = smoothstep(0.35, 0.5, abs(fract(p.x * 1.6) - 0.5)), health = panelHealth(p, frame), pipe = 1 - smoothstep(0.02, 0.05 + aa, abs(fract(p.y * 0.55) - 0.5) / 0.55), cover = noise(noiseMap, p * 0.5).w;
        float root = 1.22 - 0.62 * saturate((abs(p.y) - 8.5) / 6.0), load = root * saturate(frame.shipState.y * smoothstep(0.0, 0.9, health) * (0.86 + 0.30 * cover)) * (1.05 - 0.55 * fin) * (1 + 0.25 * pipe) + 0.002 * frame.panelsStarboard.w, kelvin = 1900 * sqrt(sqrt(load));
        o.albedo = float3(0.062, 0.058, 0.058) * (1 - 0.5 * fin) * mix(0.25 + 0.5 * cover, 1.0, health); o.f0 = 0.07; o.rough = float2(0.42, 0.58); o.slope = U * (fract(p.x * 1.6) - 0.5) * 0.22; o.ao = 1 - 0.3 * fin;
        o.glow = heatColor(kelvin) * pow(load, 1.15) * 3.4;
    } else if (material == 4) { o.glow = mix(float3(0.10, 0.22, 0.50), float3(3.2, 5.6, 9.5), frame.shipState.x); o.albedo = 0.02; o.f0 = 0.04; o.rough = 0.8; }
    else if (material == 5) { o.glow = float3(1.0, 2.3, 4.6) * 0.8; o.albedo = 0.1; o.f0 = 0.04; o.rough = 0.4; }
    else {                              // Machined trim
        Plate q = plateAt(uv, float2(3.4, 1.7), 0.23); float line = (1 - smoothstep(0.018, 0.018 + max(aa * 1.3, 0.02), q.seam)) * saturate(1.2 - aa * 4), scratch = fbm(noiseMap, p * float3(0.35, 2.6, 2.6), 3, 0.6).w;
        o.albedo = float3(0.16, 0.17, 0.185) * (1 + 0.2 * scratch) * (1 - 0.5 * line); o.f0 = float3(0.40, 0.41, 0.43) * (1 - 0.4 * line); o.rough = float2(0.26, 0.44); o.slope = cross(ln, U) * scratch * 0.04;
    }
    float3 face = n; n = normalize(n + axes * (o.slope - dot(o.slope, ln) * ln)); if (dot(n, v) < 0.02) n = normalize(n + v * (0.02 - dot(n, v)));
    float3 grain = normalize(axes * o.grain - n * dot(axes * o.grain, n)), dx = dfdx(n), dy = dfdy(n);
    // Detail that is finer than a pixel widens the highlight instead of making it flicker.
    float blur = min((dot(dx, dx) + dot(dy, dy)) * 0.35, 0.18); float2 wide = sqrt(saturate(o.rough * o.rough * o.rough * o.rough + blur)); wide = max(wide, 0.004); float rough = (o.rough.x + o.rough.y) * 0.5, ao = in.occlusion * o.ao, nv = saturate(dot(n, v));

    float3 sun = frame.sun.xyz, light = frame.shipSun.rgb * 1.18 * frame.panelsStarboard.w; float shade = dot(face, sun) > -0.05 ? hullShadow(in.shadow, shadowMap) * landShade(ground, landMaps, in.world, face) : 0;
    float3 color = (o.albedo * saturate(dot(n, sun)) + brushedHighlight(n, v, sun, grain, wide, o.f0) * M_PI_F) * light * shade;
    // The sky around the ship inside an atmosphere.
    float3 below = frame.planetLight.xyz; color += (o.albedo + o.f0 * 0.6) * frame.shipSky.rgb * (0.62 + 0.38 * dot(n, -below)) * ao;
    // The world below: a broad light on what faces it, and its picture in what shines.
    float share = frame.planetLight.w, facing = dot(n, below), bounce = mix(saturate(facing), 0.5 + 0.5 * facing, sqrt(share)) * share; color += o.albedo * frame.planetColor.rgb * bounce * ao;
    // A plate with a grain smears its picture, so the mirror direction leans over the grain.
    float3 lean = normalize(mix(n, normalize(cross(cross(grain, v), grain) + 1e-5), 0.35 * saturate(abs(o.rough.y - o.rough.x) * 3))), r = reflect(-v, lean), shine = mirrored(o.f0, nv, rough);
    color += shine * (worldMirror(frame, r, rough) * (1 - 0.35 * rough) + float3(0.012, 0.018, 0.030) + frame.shipSky.rgb * 0.5) * ao;
    // A faint light from the viewer's side, so the hull never falls to pure black.
    float3 fill = normalize(v + frame.up.xyz * 0.9 - frame.right.xyz * 0.5); // Rough metal sends part of the light on from facet to facet, and that part leaves it in all directions.
    color += o.f0 * o.f0 * rough * 0.55 * (saturate(dot(n, sun)) * light * shade + frame.planetColor.rgb * bounce * ao);
    color += (o.albedo * saturate(dot(n, fill) * 0.7 + 0.3) * 0.060 + brushedHighlight(n, v, fill, grain, max(wide, 0.12), o.f0) * 0.10) * float3(0.70, 0.80, 1.0) * ao;
    // Light of the ship's own drive on everything that faces aft.
    float aft = saturate(dot(n, -axes[0])); color += (o.albedo + o.f0 * 0.4) * float3(0.35, 0.65, 1.3) * aft * frame.shipState.x * smoothstep(-20.0, -34.0, p.x);
    float3 glow = o.glow; if (frame.flow.w > 0) { // The stern lies in the shelter of the hull.
        float push = saturate(dot(n, frame.flow.xyz) * 1.10 + 0.02) * smoothstep(-31.0, -24.0, p.x), hot = frame.flow.w * push * (0.35 + 0.65 * push) * (0.88 + 0.35 * noise(noiseMap, p * 0.45).w) * (0.72 + 0.28 * smoothstep(8.0, 27.0, p.x)); glow += heatColor(900 + 1250 * sqrt(saturate(hot))) * pow(max(hot, 0.0), 1.7) * 1.7; }
    return float4(color * mix(0.72, 1.0, ao) + glow, 1);
}
