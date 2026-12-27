// Ground close to the camera: tiles of a cube-sphere, made on the GPU and drawn with the ship. Follows Heliora.metal in one library.

struct TileFrame { float4 east, north, up; };       // axes of the stored normals; w: unused
struct TerrainFrame {
    float4x4 viewProjection;        // body axes, relative to the camera
    float4 bodyX, bodyY, bodyZ;     // body axes in the world
    float4 sun;                     // direction in body axes; w: share of sunlight here
    float4 camera;                  // camera in body axes in radii; w: radius in km
    float4 fade;                    // opacity, radians for each pixel, 1 with air, strength of small craters
    float4 sunColor, sky;           // light at the ground; w: strength of the ground texture, exposure of shadow
    float4 rock, dust;              // tint of steep and of flat ground; w: gloss, snow line
    float4x4 shadows[4];            // body axes, relative to the camera, to shadow clip space
    float4x4 shipShadow;
    float4 reach;                   // half width of each shadow map in km
    float4 place;                   // x: 1 when the ship is drawn; w: time
};
struct TileDraw {
    float4 center;                  // relative to the camera in body axes, km; w: slot
    float4 up;                      // direction of the centre; w: slot of the parent, or -1
    float4 morph;                   // distances where the tile starts and ends turning into its parent, then its place in the parent
    float4 detail;                  // metres of the centre, wrapped; w: width of a texel in km
};
struct TileVertex { packed_float3 own, coarse; };
struct TerrainLook { Sphere body; float4 weights; };

constant int meshSide = 33, mapSide = 264, mapBorder = 4, colorSide = 132, colorBorder = 2;

// MARK: - Making tiles

kernel void terrainMesh(uint3 id [[thread_position_in_grid]], constant TerrainTile *tiles [[buffer(0)]], constant Landform *landforms [[buffer(1)]], device TileVertex *out [[buffer(2)]], texture2d<uint> map [[texture(0)]]) {
    constant TerrainTile &t = tiles[id.z]; float2 a = float2(id.xy) / float(meshSide - 1) * 2 - 1; float3 offset = tileOffset(t, a);
    float own = terrainGround(t, landforms, map, offset, t.scale.z).height / 1000, coarse = terrainGround(t, landforms, map, offset, t.scale.w).height / 1000;
    float r = t.scale.x; float3 d = t.centre.xyz; device TileVertex &v = out[t.counts.w * uint(meshSide * meshSide) + id.y * uint(meshSide) + id.x];
    v.own = offset * (r + own) + d * (own - t.scale.y); v.coarse = offset * (r + coarse) + d * (coarse - t.scale.y);
}

kernel void terrainHeights(uint3 id [[thread_position_in_grid]], constant TerrainTile *tiles [[buffer(0)]], constant Landform *landforms [[buffer(1)]], texture2d<uint> map [[texture(0)]], texture2d_array<float, access::write> heights [[texture(1)]]) {
    constant TerrainTile &t = tiles[id.z]; float2 a = (float2(id.xy) - float(mapBorder) - 0.5) / float(mapSide - 2 * mapBorder) * 2 - 1;
    Ground g = terrainGround(t, landforms, map, tileOffset(t, a), t.scale.z); heights.write(float4(g.height - t.scale.y * 1000, g.sea, g.fresh, 0), id.xy, id.z);
}

kernel void terrainNormals(uint3 id [[thread_position_in_grid]], constant TerrainTile *tiles [[buffer(0)]], device TileFrame *frames [[buffer(1)]], texture2d_array<float, access::read> heights [[texture(1)]], texture2d_array<float, access::write> normals [[texture(2)]]) {
    constant TerrainTile &t = tiles[id.z]; float side = float(mapSide - 2 * mapBorder); float2 a = (float2(id.xy) + 0.5 - float(mapBorder)) / side * 2 - 1; float step_ = 2 / side;
    uint2 c = id.xy + 1; float r = t.scale.x * 1000, base = t.scale.y * 1000;
    float l = heights.read(c - uint2(1, 0), id.z).x, e = heights.read(c + uint2(1, 0), id.z).x, s = heights.read(c - uint2(0, 1), id.z).x, n = heights.read(c + uint2(0, 1), id.z).x;
    float3 d = t.centre.xyz, ol = tileOffset(t, a - float2(step_, 0)), oe = tileOffset(t, a + float2(step_, 0)), os = tileOffset(t, a - float2(0, step_)), on = tileOffset(t, a + float2(0, step_));
    // Differences are taken on small numbers, so the finest texels keep a clean slope.
    float3 u = (oe - ol) * (r + base) + oe * e - ol * l + d * (e - l), v = (on - os) * (r + base) + on * n - os * s + d * (n - s);
    float3 normal = normalize(cross(u, v)), east = normalize(t.across.xyz - d * dot(d, t.across.xyz)), north = cross(d, east);
    if (id.x == 0 && id.y == 0) { frames[t.counts.w].east = float4(east, 0); frames[t.counts.w].north = float4(north, 0); frames[t.counts.w].up = float4(d, 0); }
    normals.write(float4(dot(normal, east), dot(normal, north), 0, 0), id.xy, t.counts.w);
}

kernel void terrainColors(uint3 id [[thread_position_in_grid]], constant TerrainTile *tiles [[buffer(0)]], constant Landform *landforms [[buffer(1)]], constant TerrainLook &look [[buffer(2)]],
                          texture2d_array<float, access::read> heights [[texture(1)]], texture2d_array<float, access::write> colors [[texture(3)]],
                          texture3d<float> noiseMap [[texture(4)]], texture2d<float> earthDay [[texture(5)]], texture2d<float> marsRelief [[texture(9)]], texture2d<float> moonRelief [[texture(10)]]) {
    constant TerrainTile &t = tiles[id.z]; float side = float(colorSide - 2 * colorBorder); float2 a = (float2(id.xy) + 0.5 - float(colorBorder)) / side * 2 - 1;
    float3 offset = tileOffset(t, a), n = normalize(t.centre.xyz + offset); constant Sphere &s = look.body; int kind = int(s.axisY.w + 0.5); float texel = 2 * t.centre.w / side;
    uint2 at = min(id.xy * 2 + 1, uint2(265)); float4 ground = heights.read(at, id.z); float metres = ground.x + t.scale.y * 1000, sea = ground.y, glow = 0;
    float3 albedo;
    if (kind == 1) {
        float2 uv = float2(atan2(n.y, n.x) / (2 * M_PI_F) + 0.5, acos(clamp(n.z, -1.0, 1.0)) / M_PI_F); float3 day = earthDay.sample(mapSampler, uv, level(max(0.0, log2(texel * 8192 / 6.28)))).rgb;
        albedo = pow(day, float3(0.92)) * float3(1.08, 1.03, 0.92); float bright = dot(albedo, float3(0.33)), snow = smoothstep(0.45, 0.8, min(day.r, day.b)); albedo = mix(albedo, float3(0.86, 0.91, 0.96), snow * 0.7);
        // The map shows open water a little inland of the coast, so dark blue ground takes the colour of soil.
        if (sea < 0.5) albedo = mix(albedo, float3(0.105, 0.115, 0.060), smoothstep(0.0, 0.02, albedo.b - albedo.r) * smoothstep(0.12, 0.05, bright));
        float cold = smoothstep(4300, 5400, metres + 2600 * smoothstep(0.35, 0.95, abs(n.z)) * smoothstep(0.35, 0.95, abs(n.z)) + 900 * terrainFbm(n * 900, 3, 3)); albedo = mix(albedo, float3(0.88, 0.91, 0.95), cold);
    } else {
        Surface f;
        if (kind == 2) f = rocky(s, n, noiseMap, texel, s.axisX.w);
        else if (kind == 3) f = marsSurface(s, n, noiseMap, texel, marsRelief);
        else if (kind == 11) f = moonSurface(s, n, noiseMap, texel, moonRelief);
        else if (kind >= 7 && kind <= 9) f = icySurface(s, n, noiseMap, texel, kind);
        else if (kind == 10) f = ioSurface(s, n, noiseMap);
        else if (kind == 12) f = plutoSurface(s, n, noiseMap, texel);
        else if (kind == 14) f = iapetusSurface(s, n, noiseMap, texel);
        else { f.albedo = mix(s.colorB.rgb, s.colorA.rgb, saturate(0.5 + 1.2 * terrainFbm(n * 40, 5, 5))) * 0.62; f.glow = 0; }
        albedo = f.albedo; glow = saturate(f.glow.r * 0.5);
    }
    for (uint i = 0; i < t.counts.z; i++) { float4 l = t.landforms[i]; glow = max(glow, landformTint(landforms[uint(l.w)], l.xyz + offset, albedo)); }
    albedo = mix(albedo, albedo * 1.25 + 0.05, saturate(ground.z) * 0.6 * (1 - sea));
    colors.write(float4(sqrt(saturate(albedo)), sea > 0.5 ? 1.0 : 0.5 - 0.5 * saturate(glow)), id.xy, t.counts.w);
}

// MARK: - Drawing tiles

struct TerrainOut { float4 position [[position]]; float3 view; float3 local; float2 uv; float morph; uint id [[flat]]; };

/// Mesh vertices come first, then a skirt that hangs from the edge and hides hairline gaps between levels.
static float3 terrainVertexPlace(uint id, constant TileDraw &t, constant TileVertex *mesh, thread float2 &uv, thread float &morph) {
    int side = meshSide, i, j; float drop = 0;
    if (id < uint(side * side)) { i = int(id) % side; j = int(id) / side; } else { int k = int(id) - side * side, edge = k / side, a = k % side; drop = 1; i = edge == 0 ? a : edge == 1 ? side - 1 : edge == 2 ? side - 1 - a : 0; j = edge == 0 ? 0 : edge == 1 ? a : edge == 2 ? side - 1 : side - 1 - a; }
    constant TileVertex *v = mesh + uint(t.center.w) * uint(side * side); float3 own = v[j * side + i].own, coarse;
    int oi = i & 1, oj = j & 1;
    if (oi + oj == 0) coarse = v[j * side + i].coarse; else coarse = (float3(v[(j + oj) * side + i - oi].coarse) + float3(v[(j - oj) * side + i + oi].coarse)) * 0.5;
    morph = t.up.w < 0 ? 0 : smoothstep(t.morph.x, t.morph.y, length(t.center.xyz + own)); uv = float2(i, j) / float(side - 1);
    return mix(own, coarse, morph) - t.up.xyz * drop * t.detail.w * 6;
}

vertex TerrainOut terrainVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant TerrainFrame &f [[buffer(1)]], constant TileDraw *tiles [[buffer(2)]], constant TileVertex *mesh [[buffer(3)]]) {
    TerrainOut o; o.local = terrainVertexPlace(id, tiles[instance], mesh, o.uv, o.morph); o.view = tiles[instance].center.xyz + o.local; o.position = f.viewProjection * float4(o.view, 1); o.id = instance; return o;
}
struct TerrainShadowOut { float4 position [[position]]; uint layer [[render_target_array_index]]; };
vertex TerrainShadowOut terrainShadowVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant TerrainFrame &f [[buffer(1)]], constant TileDraw *tiles [[buffer(2)]], constant TileVertex *mesh [[buffer(3)]], constant uint &layer [[buffer(4)]]) {
    float2 uv; float morph; float3 p = tiles[instance].center.xyz + terrainVertexPlace(id, tiles[instance], mesh, uv, morph);
    TerrainShadowOut o; o.position = f.shadows[layer] * float4(p, 1); o.position.z = max(o.position.z, 0.0); o.layer = layer; return o;
}

constexpr sampler shadeSampler(filter::linear, address::clamp_to_edge, compare_func::less_equal);

/// Share of sunlight that gets past hills, rocks and the ship.
static float terrainShadow(constant TerrainFrame &f, float3 view, float3 n, depth2d_array<float> maps, depth2d<float> ship, float2 pixel) {
    float light = 1, turn = hash12(pixel) * 6.283; float2x2 spin = float2x2(cos(turn), sin(turn), -sin(turn), cos(turn));
    float2 taps[5] = { float2(0, 0), float2(0.9, 0.3), float2(-0.4, 0.85), float2(-0.85, -0.45), float2(0.45, -0.9) };
    // The finest map that holds the point counts. Near its edge the next one takes over bit by bit, so no line runs over the ground.
    float left = 1, sum_ = 0; for (int k = 0; k < 4 && f.reach.x > 0 && left > 0; k++) {
        float texel = f.reach[k] * 2 / float(maps.get_width()); float4 p = f.shadows[k] * float4(view + n * texel * 1.6, 1); float edge = max(abs(p.x), abs(p.y)); if (edge > 0.96 || p.z > 0.999) continue;
        float2 uv = p.xy * float2(0.5, -0.5) + 0.5; float sum = 0; for (int i = 1; i < 5; i++) sum += maps.sample_compare(shadeSampler, uv + spin * taps[i] * 1.5 / float(maps.get_width()), k, p.z - 0.0002);
        float share = k < 3 ? left * (1 - smoothstep(0.86, 0.95, edge)) : left; sum_ += sum / 4 * share; left -= share; if (left < 0.01) left = 0;
    }
    light = sum_ + left;
    if (f.place.x > 0.5) {
        float4 p = f.shipShadow * float4(view, 1);
        if (max(abs(p.x), abs(p.y)) < 0.99) { float2 uv = p.xy * float2(0.5, -0.5) + 0.5; float sum = 0; for (int i = 0; i < 5; i++) sum += ship.sample_compare(shadeSampler, uv + spin * taps[i] * 2.2 / 2048, min(p.z, 0.999) - 0.002); light = min(light, sum / 5); }
    }
    return light;
}

/// Fine grain that is anchored to the ground: slope and tone, faded where it is smaller than a pixel.
static float4 terrainGrain(texture3d<float> t, float3 metres, float width) {
    float4 sum = 0; float sizes[5] = { 16, 4, 1.1, 0.33, 0.1 }, slopes[5] = { 0.10, 0.13, 0.17, 0.20, 0.20 };
    for (int i = 0; i < 5; i++) { float fade = 1 - smoothstep(0.10, 0.5, width / sizes[i]); if (fade <= 0) break; float4 n = t.sample(wrapSampler, metres / sizes[i] / 8, level(0)); sum += float4(n.xyz * slopes[i], n.w * 0.34) * fade; }
    return sum;
}

/// Craters too small for the tiles. Every cell of ground may hold one, and the same cell always holds the same one.
static float4 smallCraters(float3 p, float around, float density) {
    float3 base = floor(p - 0.5); float4 sum = 0;
    for (int k = 0; k < 8; k++) {
        float3 c = base + float3(k & 1, (k >> 1) & 1, k >> 2); float3 w = c - floor(c / around) * around; uint h = uint(w.x) * 73856093u ^ uint(w.y) * 19349663u ^ uint(w.z) * 83492791u ^ uint(around) * 2654435761u; h ^= h >> 15; h *= 2246822519u; h ^= h >> 13; h *= 3266489917u; h ^= h >> 16;
        if (float(h & 1023) > density * 1024) continue;
        float3 at = c + 0.5 + (float3(float((h >> 10) & 127), float((h >> 17) & 127), float((h >> 24) & 127)) / 127 - 0.5) * 0.5, e = p - at; float r = 0.16 + 0.26 * fract(float(h & 4095) * 0.6180339), x = length(e) / r; if (x > 1.9) continue;
        // A bowl, a raised rim and a skirt of thrown-out stones.
        float slope = x < 1 ? x * 1.05 * smoothstep(1.0, 0.80, x) : 0, skirt = -0.42 * smoothstep(0.88, 1.08, x) * smoothstep(1.9, 1.1, x); sum.xyz += e / max(length(e), 1e-4) * (slope + skirt); sum.w += (x < 0.8 ? -0.35 * (1 - x) : 0.25 * smoothstep(1.7, 1.05, x) * smoothstep(0.8, 1.0, x));
    }
    return sum;
}
/// Draws eight cells of them each way into a volume once. The ground then reads it at two sizes, so craters cost next to nothing.
kernel void craterMake(uint3 id [[thread_position_in_grid]], texture3d<float, access::write> out [[texture(0)]]) { out.write(clamp(smallCraters((float3(id) + 0.5) * 8 / float(out.get_width()), 8, 0.46) * 0.6, -1.0, 1.0), id); }

/// Light on bare ground. Airless dust sends light back towards the Sun, so it looks flatter than matt paint.
static float3 terrainLight(constant TerrainFrame &f, float3 albedo, float3 n, float3 up, float3 toEye, float shadow, float hollow) {
    float lit = saturate(dot(n, f.sun.xyz)), see = saturate(dot(n, toEye)) + 1e-3, dusty = lit / (lit + see) * 1.5; float diffuse = mix(lit, min(dusty, lit * 1.6), f.fade.z > 0.5 ? 0.15 : 0.45);
    float3 sun = f.sunColor.rgb * diffuse * shadow, sky = f.sky.rgb * (0.55 + 0.45 * dot(n, up)) * hollow;
    // Sunlit ground lights the shaded slopes around it.
    float3 bounce = f.sunColor.rgb * albedo * saturate(dot(up, f.sun.xyz)) * (0.10 + 0.10 * saturate(1 - dot(n, up)));
    return albedo * (sun + sky + bounce);
}

/// Haze between the camera and the ground.
static float3 throughAir(constant TerrainFrame &f, constant AirFrame &air, texture3d<float> haze, float3 color, float3 view) {
    float4 c = f.viewProjection * float4(view, 1); float4 h = hazeAt(air, haze, c.xy / max(c.w, 1e-6) * float2(0.5, -0.5) + 0.5, length(view)); return color * h.a + h.rgb;
}

fragment float4 terrainFragment(TerrainOut in [[stage_in]], constant TerrainFrame &f [[buffer(1)]], constant TileDraw *tiles [[buffer(2)]], constant TileFrame *frames [[buffer(3)]], constant Sphere &body [[buffer(4)]],
                                texture3d<float> noiseMap [[texture(0)]], texture2d<float> earthLights [[texture(3)]], depth2d<float> shipShadow [[texture(4)]], texture2d_array<float> normals [[texture(5)]], texture2d_array<float> colors [[texture(6)]], depth2d_array<float> shadows [[texture(7)]], texture3d<float> pits [[texture(8)]], constant AirFrame &air [[buffer(6)]], texture2d<float> weather [[texture(17)]], texture3d<float> haze [[texture(14)]]) {
    constant TileDraw &t = tiles[in.id]; uint slot = uint(t.center.w); float2 uv = (in.uv * float(mapSide - 2 * mapBorder) + mapBorder) / float(mapSide), cv = (in.uv * float(colorSide - 2 * colorBorder) + colorBorder) / float(colorSide);
    float2 packed = normals.sample(clampSampler, uv, slot).xy; float4 color = colors.sample(clampSampler, cv, slot); constant TileFrame &a = frames[slot];
    float3 n = a.east.xyz * packed.x + a.north.xyz * packed.y + a.up.xyz * sqrt(max(1 - dot(packed, packed), 0.0));
    if (in.morph > 0.001 && t.up.w >= 0) {
        uint parent = uint(t.up.w); constant TileFrame &b = frames[parent]; float2 at = t.morph.zw + in.uv * 0.5, pu = (at * float(mapSide - 2 * mapBorder) + mapBorder) / float(mapSide), pc = (at * float(colorSide - 2 * colorBorder) + colorBorder) / float(colorSide);
        float2 q = normals.sample(clampSampler, pu, parent).xy; n = normalize(mix(n, b.east.xyz * q.x + b.north.xyz * q.y + b.up.xyz * sqrt(max(1 - dot(q, q), 0.0)), in.morph)); color = mix(color, colors.sample(clampSampler, pc, parent), in.morph);
    }
    float distance_ = length(in.view); float3 toEye = -in.view / distance_, up = normalize(f.camera.xyz + in.view / f.camera.w), albedo = color.rgb * color.rgb;
    float sea = saturate(color.a * 2 - 1), glow = saturate(1 - color.a * 2), width = distance_ * 1000 * f.fade.y / sqrt(max(saturate(dot(up, toEye)), 0.03));
    float steep = 1 - saturate(dot(n, up)); float4 grain = terrainGrain(noiseMap, t.detail.xyz + in.local * 1000, width) * (1 - sea);
    if (f.fade.w > 0 && sea < 0.5) for (int k = 0; k < 2; k++) { float size = k == 0 ? 64 : 16, show = (1 - smoothstep(0.05, 0.16, width / size)) * f.fade.w * (1 - smoothstep(0.12, 0.35, steep)); if (show > 0.01) { float4 c = pits.sample(wrapSampler, (t.detail.xyz + in.local * 1000) / (size * 8) + float(k) * 0.31, level(max(log2(width / size * 16), 0.0))) * show / 0.6; n = normalize(n - (c.xyz - dot(c.xyz, n) * n) * 0.55); albedo *= 1 + 0.45 * c.w; } }
    float rocky_ = smoothstep(0.10, 0.34, steep + grain.w * 0.10); n = normalize(n - (grain.xyz - dot(grain.xyz, n) * n) * f.sunColor.w * mix(0.8, 1.5, rocky_));
    albedo *= mix(f.dust.rgb, f.rock.rgb, rocky_) * (1 + grain.w * mix(0.9, 1.5, rocky_));
    float shadow = terrainShadow(f, in.view, n, shadows, shipShadow, in.position.xy) * f.sun.w; float3 lit, world = f.bodyX.xyz * in.view.x + f.bodyY.xyz * in.view.y + f.bodyZ.xyz * in.view.z; if (f.fade.z > 0.5) shadow *= underClouds(air, weather, world);
    if (sea > 0.5) {
        // Waves: two drifting layers of slopes. The sheen comes from the sky and the glitter from the Sun.
        float3 m = t.detail.xyz + in.local * 1000; float time = f.place.w, calm = f.dust.w; float4 w1 = noiseMap.sample(wrapSampler, (m / 21 + time * 0.05) / 8, level(log2(max(width / 21 * 8, 1.0)))), w2 = noiseMap.sample(wrapSampler, (m / 5.3 - time * 0.12) / 8, level(log2(max(width / 5.3 * 8, 1.0))));
        float3 slope = (w1.xyz * 0.055 + w2.xyz * 0.05) * calm; n = normalize(up - (slope - dot(slope, up) * up)); float fresnel = 0.02 + 0.98 * pow(1 - saturate(dot(n, toEye)), 5), rough = 0.09 + 0.10 * smoothstep(0.0, 60.0, width) * calm;
        float3 deep = albedo * (f.sunColor.rgb * saturate(dot(up, f.sun.xyz)) * shadow * 0.9 + f.sky.rgb), h = normalize(toEye + f.sun.xyz); float nh = saturate(dot(n, h)), a2 = rough * rough * rough * rough, dn = nh * nh * (a2 - 1) + 1;
        lit = deep + f.sky.rgb * fresnel * 1.6 + f.sunColor.rgb * shadow * min(a2 / (M_PI_F * dn * dn), 60.0) * 0.25 * (fresnel + 0.02) * saturate(dot(up, f.sun.xyz) * 8);
    } else {
        lit = terrainLight(f, albedo, n, up, toEye, shadow, saturate(0.75 + grain.w));
        float3 h = normalize(toEye + f.sun.xyz); lit += f.sunColor.rgb * shadow * f.rock.w * pow(saturate(dot(n, h)), 34) * saturate(dot(n, f.sun.xyz)) * 0.35;
    }
    lit += float3(4.2, 0.95, 0.12) * glow * glow * (0.7 + 0.8 * grain.w + 0.5);
    if (int(body.axisY.w + 0.5) == 1) {
        // City lights, seen from the air at night.
        float2 map = float2(atan2(up.y, up.x) / (2 * M_PI_F) + 0.5, acos(clamp(up.z, -1.0, 1.0)) / M_PI_F); float city = earthLights.sample(wrapSampler, map, level(0)).r, night = 1 - smoothstep(-0.14, 0.04, dot(up, f.sun.xyz));
        if (city * night > 0.01) {
            // Streets with lamps, gathered into districts. From farther up they melt into a soft glow.
            float3 m = t.detail.xyz + in.local * 1000; float2 b = float2(dot(m, a.east.xyz), dot(m, a.north.xyz)); float2 small = abs(fract(b / 64) - 0.5), wide = abs(fract(b / 512) - 0.5); float street = max(smoothstep(0.44, 0.49, max(small.x, small.y)) * 0.55, smoothstep(0.480, 0.494, max(wide.x, wide.y)) * 1.6);
            float lamps = street * step(0.45, hash12(floor(fract(b / 512) * 64))) * 2.2 + 0.05, near = 1 - smoothstep(5.0, 24.0, width); float2 parts = float2(noise(noiseMap, up * 1700.0).w, noise(noiseMap, up * 5200.0).w); float crowd = smoothstep(-0.25, 0.55, parts.x * 0.7 + parts.y * 0.7) * 1.2 + 0.10;
            float sparkle = 0.35 + 1.5 * pow(saturate(0.5 + noise(noiseMap, up * 26000.0, width / 1000 * 4).w), 3.0); lit += mix(float3(1.0, 0.55, 0.22), float3(1.0, 0.80, 0.55), smoothstep(0.4, 1.0, city)) * city * (0.25 + city) * night * crowd * mix(0.42 * sparkle, lamps * 1.4, near) * 0.34 * (1 - sea);
        }
    }
    if (f.fade.z > 0.5) lit = throughAir(f, air, haze, lit, in.view);
    return float4(lit * f.fade.x, f.fade.x);
}

// MARK: - Rocks on the ground

struct GroundRock { float4 position; float4 spin; float4 color; };       // body axes relative to the camera in km, w: size; rotation; colour, w: seed
struct GroundRockOut { float4 position [[position]]; float3 view; float3 normal; float3 color; float3 metres; float low; };

vertex GroundRockOut groundRockVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant TerrainFrame &f [[buffer(1)]], constant GroundRock *rocks [[buffer(2)]], constant packed_float3 *mesh [[buffer(3)]]) {
    constant GroundRock &r = rocks[instance]; float3 axis = normalize(r.spin.xyz), v = mesh[id * 2], n = mesh[id * 2 + 1], squash = 0.60 + 0.40 * abs(axis.yzx); float c = cos(r.spin.w), s = sin(r.spin.w); v *= squash; n = normalize(n / squash);
    v = v * c + cross(axis, v) * s + axis * dot(axis, v) * (1 - c); n = n * c + cross(axis, n) * s + axis * dot(axis, n) * (1 - c);
    GroundRockOut o; o.view = r.position.xyz + v * r.position.w; o.normal = n; o.color = r.color.rgb; o.metres = v * r.position.w * 1000 + r.color.w * 37; o.low = dot(v, normalize(f.camera.xyz)); o.position = f.viewProjection * float4(o.view, 1); return o;
}
fragment float4 groundRockFragment(GroundRockOut in [[stage_in]], constant TerrainFrame &f [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]], depth2d<float> shipShadow [[texture(4)]], depth2d_array<float> shadows [[texture(7)]], constant AirFrame &air [[buffer(6)]], texture2d<float> weather [[texture(17)]], texture3d<float> haze [[texture(14)]]) {
    float distance_ = length(in.view); float3 toEye = -in.view / distance_, up = normalize(f.camera.xyz + in.view / f.camera.w), n = normalize(in.normal); float4 g = terrainGrain(noiseMap, in.metres * 2, distance_ * 1000 * f.fade.y * 2);
    n = normalize(n - (g.xyz - dot(g.xyz, n) * n) * 1.1); float shadow = terrainShadow(f, in.view, n, shadows, shipShadow, in.position.xy) * f.sun.w;
    float3 lit; if (f.fade.z > 0.5) shadow *= underClouds(air, weather, f.bodyX.xyz * in.view.x + f.bodyY.xyz * in.view.y + f.bodyZ.xyz * in.view.z);
    lit = terrainLight(f, in.color * (1 + g.w * 1.2), n, up, toEye, shadow, 0.5 + 0.5 * saturate(in.low + 0.7)); if (f.fade.z > 0.5) lit = throughAir(f, air, haze, lit, in.view); return float4(lit * f.fade.x, f.fade.x);
}
vertex TerrainShadowOut groundRockShadowVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant TerrainFrame &f [[buffer(1)]], constant GroundRock *rocks [[buffer(2)]], constant packed_float3 *mesh [[buffer(3)]], constant uint &layer [[buffer(4)]]) {
    constant GroundRock &r = rocks[instance]; float3 axis = normalize(r.spin.xyz), v = mesh[id * 2]; v *= 0.60 + 0.40 * abs(axis.yzx); float c = cos(r.spin.w), s = sin(r.spin.w); v = v * c + cross(axis, v) * s + axis * dot(axis, v) * (1 - c);
    TerrainShadowOut o; o.position = f.shadows[layer] * float4(r.position.xyz + v * r.position.w, 1); o.position.z = max(o.position.z, 0.0); o.layer = layer; return o;
}
