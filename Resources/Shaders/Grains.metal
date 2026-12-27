// Free particles that MLX or the Swift solver flies: ring ice, entry sparks, comet dust and the asteroid belt. Follows Rings.metal in one library.

struct Grains {
    float4 axisX, axisY, axisZ;     // directions of the particles' own axes in the world; w of the first: km (or scene units) for each unit of place
    float4 origin;                  // where the particles' origin is, relative to the camera; w: how many there are
    float4 tone;                    // colour; w: strength
    float4 shape;                   // least size in pixels, 1 for places on the orrery's scale, 2 for plumes of a moon and 3 for dust over ground, half width of the box (plumes: radius of the moon, dust: size of a puff in km), share of lumps that exist
};
struct Shard { packed_float3 position, normal; };

/// Size of a ring lump in km, 0 for one that is not there. Small ones are by far the most common.
static float lumpSize(constant IceFrame &f, constant Grains &g, float4 seed, float3 p) {
    if (seed.x > f.radial.w) return 0; float size = f.grid.z * pow(f.grid.w / f.grid.z, pow(seed.y, 4.6)); float edge = g.shape.z; size *= smoothstep(edge, edge * 0.8, max(abs(p.x), abs(p.y)));
    // Lumps give way around the ship and right in front of the lens.
    float room = distance(p, g.tone.xyz) * 0.001 - size * 1.5; return size * smoothstep(0.034, 0.052, room) * smoothstep(0.002, 0.007, length(p) * 0.001 - size * 1.5);
}

struct DrawList { uint vertices; atomic_uint instances; uint first, base; };

/// Sorts the lumps in view into three lists by their size on the screen. Everything else is never drawn.
kernel void grainCull(uint i [[thread_position_in_grid]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]], constant Grains &g [[buffer(2)]], constant float4 *places [[buffer(3)]], constant float4 *seeds [[buffer(4)]],
                      device uint *seen [[buffer(5)]], device DrawList *draws [[buffer(6)]]) {
    float4 p = places[i]; float size = lumpSize(f, g, seeds[i], p.xyz); if (size <= 0) return;
    float3 view = (f.radial.xyz * p.x + f.along.xyz * p.y + f.normal.xyz * p.z) * 0.001; float ahead = dot(view, frame.forward.xyz), wide = size * 1.6; if (ahead < -wide) return;
    if (abs(dot(view, frame.right.xyz)) > ahead * frame.right.w + wide * 1.6 || abs(dot(view, frame.up.xyz)) > ahead * frame.up.w + wide * 1.6) return;
    float pixels = size / max(ahead, 1e-5) / frame.up.w * frame.viewport.y; if (pixels < 0.7) return;
    int list = pixels > 90 ? 0 : pixels > 14 ? 1 : 2; uint n = atomic_fetch_add_explicit(&draws[list].instances, 1, memory_order_relaxed); seen[uint(list) * uint(g.origin.w) + n] = i;
}

vertex IceOut grainIceVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]], constant Shard *mesh [[buffer(2)]], constant Grains &g [[buffer(3)]], constant float4 *places [[buffer(4)]], constant float4 *seeds [[buffer(5)]], constant uint *seen [[buffer(7)]]) {
    uint i = seen[instance]; float4 q = places[i], h = seeds[i]; float size = lumpSize(f, g, h, q.xyz); float3 p = (f.radial.xyz * q.x + f.along.xyz * q.y + f.normal.xyz * q.z) * 0.001, v = float3(mesh[id].position), n = float3(mesh[id].normal);
    // Every lump has its own proportions, from round boulders to long shards.
    float3 axis = normalize(float3(h.z, h.w, fract(h.x * 17.3)) - 0.5 + 1e-3), squash = mix(float3(0.95, 0.85, 0.75), float3(1.45, 0.62, 0.48), step(0.62, h.z) * (0.4 + 0.6 * h.w)); v *= squash; n = normalize(n / squash);
    float a = q.w + h.w * 6.283, c = cos(a), s = sin(a); v = v * c + cross(axis, v) * s + axis * dot(axis, v) * (1 - c); n = n * c + cross(axis, n) * s + axis * dot(axis, n) * (1 - c);
    IceOut o; o.view = p + v * size; o.position = frame.viewProjection * float4(o.view, 1); o.normal = n; o.uv = 0; o.size = size; o.seed = h.w * 71; o.color = float4(f.light.rgb * (0.42 + 0.30 * h.z), iceShade(f, p)); return o;
}
/// Facets of clear and of frosted ice with cracks, lit by the Sun, by the ice around and by Saturn.
fragment float4 grainIceFragment(IceOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    float3 n = normalize(in.normal), m = in.normal * 1.9 + in.seed + in.view / max(in.size, 1e-6) * 0.6; float4 g = noise(noiseMap, m * 1.7), e = noise(noiseMap, m * 6.0); float crack = 1 - smoothstep(0.0, 0.10, abs(g.w)); n = normalize(n - (g.xyz * 0.16 + e.xyz * 0.14));
    float3 color = iceLight(f, in.color.rgb * (0.92 + 0.30 * g.w + 0.16 * e.w - 0.22 * crack), n, in.view, in.color.a), v = -normalize(in.view); float glint = pow(saturate(dot(n, normalize(v + f.sun.xyz))), 180.0) * 1.6 * in.color.a;
    color += glint * float3(1.0, 0.97, 0.92) * saturate(dot(n, f.sun.xyz) * 4) + frame.planetColor.rgb * in.color.rgb * (0.5 + 0.5 * dot(n, frame.planetLight.xyz)) * frame.planetLight.w * 0.6; return float4(color, 1);
}

struct SparkOut { float4 position [[position]]; float2 uv; float3 color [[flat]]; };
static SparkOut streak(constant Frame &frame, float3 a, float3 b, float2 c, float least, float3 color) {
    float4 p = frame.viewProjection * float4(a, 1), q = frame.viewProjection * float4(b, 1); SparkOut o; o.uv = c; o.color = color; if (p.w <= frame.forward.w || q.w <= frame.forward.w) { o.position = float4(2, 2, 2, 1); return o; }
    float2 way = (q.xy / q.w - p.xy / p.w) * frame.viewport.xy; float size = length(way); way = size > 0.01 ? way / size : float2(1, 0); float4 e = c.x < 0 ? p : q; e.xy += (float2(-way.y, way.x) * c.y + way * c.x) * least * frame.viewport.zw * e.w; o.position = e; return o;
}
/// Sparks are streaks along their way that cool from white to dull red.
vertex SparkOut sparkVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Grains &g [[buffer(1)]], constant float4 *places [[buffer(2)]], constant float4 *speeds [[buffer(3)]], constant float4 *seeds [[buffer(4)]]) {
    float4 p = places[instance], v = speeds[instance]; SparkOut o; o.position = float4(2, 2, 2, 1); o.uv = 0; o.color = 0; if (p.w >= 1 || p.w <= 0) return o; float2 c = float2(id & 1, id >> 1) * 2 - 1;
    float3 at = g.origin.xyz + (g.axisX.xyz * p.x + g.axisY.xyz * p.y + g.axisZ.xyz * p.z) * g.axisX.w, way = (g.axisX.xyz * v.x + g.axisY.xyz * v.y + g.axisZ.xyz * v.z) * g.axisX.w * 0.012; float cool = 1 - p.w, big = seeds[instance].y;
    // Sparks thin out and spread, so far ones fade instead of turning into confetti.
    float3 color = mix(heatColor(1500 + 1900 * cool * cool), g.tone.rgb, 0.25) * cool * cool * (0.35 + 2.4 * big * big * big) * g.tone.w; return streak(frame, at - way, at, c, g.shape.x * (0.65 + 0.8 * big), color);
}
fragment float4 sparkFragment(SparkOut in [[stage_in]]) { float side = 1 - in.uv.y * in.uv.y, along = saturate(0.55 + 0.45 * in.uv.x); return float4(in.color * side * side * along * along, 0); }

/// Dust of a comet, and rocks of the belt, are points no smaller than a pixel. Their light stays the same however small they get.
vertex SparkOut dustGrainVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Grains &g [[buffer(1)]], constant float4 *places [[buffer(2)]], constant float4 *seeds [[buffer(4)]]) {
    float4 p = places[instance], h = seeds[instance]; SparkOut o; o.position = float4(2, 2, 2, 1); o.uv = 0; o.color = 0; bool belt = g.shape.y == 1, vent = g.shape.y == 2, puff = g.shape.y == 3; if (!belt && (p.w >= 1 || p.w <= 0)) return o; float2 c = float2(id & 1, id >> 1) * 2 - 1;
    float3 q = p.xyz * g.axisX.w; float light = 1; if (belt) { float r = length(p.xyz); q = p.xyz / r * 10 * pow(r, 0.40); light = 0.35 + 0.65 * h.y; } else light = (1 - p.w) * smoothstep(0.0, 0.04, p.w) * (0.35 + 0.65 * h.y);
    if (puff) light = smoothstep(0.0, 0.10, p.w) * pow(1 - p.w, 1.5);
    if (vent) {     // Grains shine by sunlight, so the shadow of the moon dims them. Light from the planet still reaches them there.
        float3 from = g.axisX.xyz * q.x + g.axisY.xyz * q.y + g.axisZ.xyz * q.z; float along = dot(from, frame.sun.xyz); light *= along > 0 ? 1.0 : 0.45 + 0.55 * smoothstep(g.shape.z * 0.88, g.shape.z * 1.16, length(from - along * frame.sun.xyz));
    }
    float4 at = frame.viewProjection * float4(g.origin.xyz + g.axisX.xyz * q.x + g.axisY.xyz * q.y + g.axisZ.xyz * q.z, 1); if (at.w <= frame.forward.w) return o; float size = g.shape.x * (0.75 + 0.9 * h.y * h.y * h.y); 
    // A few of the grains stand for whole puffs of fine dust. They grow as they drift and thin out as they grow.
    if (puff) { bool big = h.w < 0.09 * g.shape.w; float wide = g.shape.z * (big ? 0.5 + 3.2 * sqrt(p.w) : 0.045) / at.w / frame.up.w * frame.viewport.y; if (big) { size = min(max(wide, size), 260.0); light *= 0.055; } else { size = max(size * 0.8, min(wide, 7.0)); light *= 0.55; } }
    at.xy += c * size * frame.viewport.zw * at.w; o.position = at; o.uv = c;
    o.color = g.tone.rgb * mix(float3(1.0, 0.86, 0.70), float3(0.80, 0.90, 1.0), h.x) * light * g.tone.w; return o;
}
fragment float4 dustGrainFragment(SparkOut in [[stage_in]]) { float r = dot(in.uv, in.uv); if (r > 1) discard_fragment(); return float4(in.color * (1 - r) * (1 - r), 0); }
