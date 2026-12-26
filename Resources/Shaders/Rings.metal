// Rings from far away and close up, Jupiter's dust rings, and the glow of air around a ship on entry. Follows Atmosphere.metal in one library.

static float ringLobe(float g, float c) { return (1 - g * g) / pow(1 + g * g - 2 * g * c, 1.5); }
/// Two lobes: ice grains throw light forwards, and big lumps send it back towards the Sun.
static float ringPhase(float c, float dusty) { return mix(0.22, 0.42, dusty) * min(ringLobe(0.60, c), 5.0) * 0.8 + mix(0.70, 0.38, dusty) * ringLobe(-0.34, c); }

/// Sunlight that the flattened planet lets past to a point in its ring plane.
static float pastPlanet(constant Sphere &s, float3 p, float3 sun) {
    float3 stretch = float3(1, 1, 1 / (1 - s.ground.w)), q = p * stretch, L = normalize(sun * stretch); float along = -dot(q, L); if (along <= 0) return 1;
    float gap = length(q + L * along) - 1, soft = max(along * s.disc.x, 1e-4); return smoothstep(-soft, soft, gap);
}

struct RingOut { float4 position [[position]]; float3 local; float3 world; uint id [[flat]]; };

vertex RingOut ringVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    constant Sphere &s = spheres[instance]; float2 c = (float2(id & 1, id >> 1) * 2 - 1) * s.ring.y; RingOut o; o.id = instance; o.local = float3(c, 0);
    o.world = s.center.xyz + (s.axisX.xyz * c.x + s.axisY.xyz * c.y) * s.center.w; o.position = frame.viewProjection * float4(o.world, 1); return o;
}

fragment float4 ringFragment(RingOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]], texture2d<float> bands [[texture(11)]]) {
    constant Sphere &s = spheres[in.id]; float r = length(in.local.xy), pixel = fwidth(r); bool dense = s.ring.w < 0.5; float3 sun = float3(dot(s.sun.xyz, s.axisX.xyz), dot(s.sun.xyz, s.axisY.xyz), dot(s.sun.xyz, s.axisZ.xyz)), view = -normalize(in.world); float up = dot(view, s.axisZ.xyz);
    float4 ring = dense ? saturnRing(bands, noiseMap, s, r, pixel) : ringProfile(s, r, pixel); if (ring.a <= 1e-5) discard_fragment();
    // The planet hides the Sun from part of the rings, and moons drop small shadows on them.
    float3 place = s.axisX.xyz * in.local.x + s.axisY.xyz * in.local.y; float shadow = pastPlanet(s, in.local, sun) * sunlightAt(s, place).r;
    if (!dense) {
        bool lit = sun.z * up > 0; float forward = pow(saturate(dot(-view, s.sun.xyz)), 5), light = lit ? 0.35 + 0.75 * pow(abs(sun.z), 0.35) : 0.30 * (1 - 0.75 * ring.a) + 0.08; light += forward * (1 - ring.a * 0.9) * (lit ? 0.9 : 1.9);
        return float4(ring.rgb * light * 0.72 * mix(0.035, 1.0, shadow) * ring.a, ring.a);
    }
    float mu = max(abs(up), 0.012), mu0 = max(abs(sun.z), 0.012), depth = ring.a, seen = exp(-min(depth / mu, 40.0)), cosine = dot(-view, s.sun.xyz), thin = exp(-depth * 1.2), phase = ringPhase(cosine, thin); float once, many;
    if (sun.z * up > 0) { once = mu0 / (mu0 + mu) * (1 - exp(-min(depth * (1 / mu + 1 / mu0), 40.0))); many = 0.42 * mu0 * (1 - exp(-depth * 1.6)) * (1 - seen); }
    else { float a = depth / mu, b = depth / mu0; once = abs(mu - mu0) < 0.003 ? a * exp(-min(a, 40.0)) : mu0 / (mu - mu0) * (exp(-min(a, 40.0)) - exp(-min(b, 40.0))); many = 0.34 * mu0 * exp(-depth * 0.9) * (1 - seen); }
    float3 ice = ring.rgb, color = ice * (once * phase * 0.92 + many * 1.6 * mix(1.0, ice.g, 0.5));
    // Light from the planet's day side keeps the shaded part from going black.
    color = color * shadow * 0.98 + ice * (1 - seen) * 0.006 * frame.options.z;
    float cover = 1 - seen;
    // Next to the camera the sheet gives way to single lumps of ice.
    float far = length(in.world); if (frame.flow.w < 0) { float show = mix(0.22, 1.0, smoothstep(0.25, 2.0, far)); color *= show; cover *= show; }
    return float4(color, cover);
}

// MARK: - Jupiter's dust rings

vertex SphereOut dustRingVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]]) {
    return sphereQuad(id, instance, frame, spheres[instance].center.xyz, spheres[instance].center.w * spheres[instance].ring.y);
}
/// A halo that swells inwards, a thin main ring and two faint sheets that reach out to Amalthea and Thebe. Distances are in planet radii.
fragment SurfaceOut dustRingFragment(SphereOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Sphere *spheres [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant Sphere &s = spheres[in.id]; float3 w = normalize(in.ray), c = s.center.xyz / s.center.w, o = -float3(dot(c, s.axisX.xyz), dot(c, s.axisY.xyz), dot(c, s.axisZ.xyz)), d = float3(dot(w, s.axisX.xyz), dot(w, s.axisY.xyz), dot(w, s.axisZ.xyz)), sun = float3(dot(s.sun.xyz, s.axisX.xyz), dot(s.sun.xyz, s.axisY.xyz), dot(s.sun.xyz, s.axisZ.xyz));
    float R = 71492, tall = 6250 / R, outer = s.ring.y, A = dot(d.xy, d.xy), B = dot(o.xy, d.xy), C = dot(o.xy, o.xy) - outer * outer, disc = B * B - A * C; if (disc < 0 || A < 1e-8) discard_fragment();
    float q = sqrt(disc), t0 = max((-B - q) / A, 0.0), t1 = (-B + q) / A, dz = abs(d.z) < 1e-5 ? 1e-5 : d.z, z0 = (-tall - o.z) / dz, z1 = (tall - o.z) / dz; t0 = max(t0, min(z0, z1)); t1 = min(t1, max(z0, z1));
    float3 stretch = float3(1, 1, 1 / (1 - s.ground.w)), oq = o * stretch, dq = d * stretch; float qa = dot(dq, dq), qb = dot(oq, dq), qc = dot(oq, oq) - 1, hit = qb * qb - qa * qc; if (hit > 0) { float t = (-qb - sqrt(hit)) / qa; if (t > 0) t1 = min(t1, t); } if (t1 <= t0) discard_fragment();
    // The dust only shows when the Sun is behind it, so fewer steps do from elsewhere.
    const int steps = int(mix(14.0, 40.0, smoothstep(0.0, 0.6, dot(w, s.sun.xyz)))); float dt = (t1 - t0) / steps, jitter = hash12(in.position.xy), dusk = 0; float3 sum = 0;
    for (int i = 0; i < steps; i++) {
        float3 p = o + d * (t0 + (i + jitter) * dt); float r = length(p.xy), z = abs(p.z), dense = 0;
        float x = saturate((r - 92000 / R) / ((122500.0 - 92000) / R)), thick = mix(tall * 0.42, 0.0045, sqrt(x)); if (r > 92000 / R && r < 123500 / R) dense += 0.46 * (0.12 + 0.88 * x * x) * exp(-z / thick) * smoothstep(0.0, 0.18, x) * mix(0.30, 1.0, x);
        float h1 = 0.0155, h2 = 0.058; if (r > 1.70 && r < 182000 / R) dense += 0.075 * (1 - smoothstep(h1 * 0.85, h1 * 1.1, z)) * (0.8 + 0.6 * smoothstep(h1 * 0.4, h1 * 0.9, z)) * smoothstep(182000 / R, 176000 / R, r) * 1.71 / r;
        if (r > 1.70) dense += 0.026 * (1 - smoothstep(h2 * 0.85, h2 * 1.1, z)) * (0.8 + 0.7 * smoothstep(h2 * 0.4, h2 * 0.9, z)) * smoothstep(outer, 222000 / R, r) * 1.71 / r;
        if (dense <= 0) continue; sum += mix(float3(1.0, 0.66, 0.42), float3(0.86, 0.70, 0.62), saturate(r - 1.8)) * dense * dt * pastPlanet(s, p, sun);
    }
    // The main ring is only some tens of km thick, so it is worked out as a sheet.
    float cross_ = -o.z / dz, side = length(o.xy + d.xy * cross_), pixel = fwidth(side); if (cross_ > 0 && cross_ < t1 + tall / abs(dz)) {
        float soft = clamp(pixel, 0.0015, 0.05), main = smoothstep(122500 / R - soft, 122500 / R + soft * 2, side) * (1 - smoothstep(129000 / R - soft, 129000 / R + soft, side)); main *= 1 - 0.55 * exp(-pow((side - 128000 / R) / max(0.0035, pixel), 2.0)); main *= 0.85 + 0.35 * noise(noiseMap, float3(side * 160, 4.1, 0.7), pixel * 160).w;
        dusk = main * min(1 / max(abs(d.z), 0.02), 24.0) * 0.0185 * pastPlanet(s, o + d * cross_, sun); sum += float3(1.0, 0.70, 0.46) * dusk;
    }
    float cosine = dot(w, s.sun.xyz), phase = 0.055 * ringLobe(-0.2, cosine) + 0.42 * min(ringLobe(0.80, cosine), 40.0); SurfaceOut out; out.color = float4(sum * phase * s.ring.z * 1.9, 0);
    out.depth = saturate(frame.forward.w / max((t0 + t1) * 0.5 * s.center.w * dot(w, frame.forward.xyz), frame.forward.w)); return out;
}

// MARK: - Ice in the rings

struct IceFrame { float4 radial, along, normal; float4 offset; int4 cell; float4 grid; float4 sun; float4 light; float4 back; };   // axes; w of the axes: how dense, height of the camera over the plane, thickness; place in the cell; grid: cell size, cells on a side, smallest and largest size
struct IceOut { float4 position [[position]]; float3 view; float3 normal; float2 uv; float4 color; float size [[flat]]; float seed [[flat]]; };

static float4 iceSeed(int2 c, uint k) { uint h = uint(c.x) * 73856093u ^ uint(c.y) * 19349663u ^ k * 83492791u; uint4 v = uint4(h, h * 1664525u + 1013904223u, h * 22695477u + 1u, h * 1103515245u + 12345u); v ^= v >> 15; v *= 2246822519u; v ^= v >> 13; v *= 3266489917u; v ^= v >> 16; return float4(v) / 4294967295.0; }

static bool icePlace(constant IceFrame &f, uint instance, uint layers, thread float3 &p, thread float &size, thread float4 &h) {
    int side = int(f.grid.y); int2 g = int2(int(instance / layers) % side, int(instance / layers) / side) - side / 2; h = iceSeed(f.cell.xy + g, instance % layers); float4 k = iceSeed(f.cell.xy + g, instance % layers + 7u); if (k.x > f.radial.w) return false;
    size = f.grid.z * pow(f.grid.w / f.grid.z, pow(k.y, 3.4)); float2 q = (float2(g) + h.xy - f.offset.xy) * f.grid.x; float z = (h.z - 0.5) * f.normal.w * (1.25 - 0.5 * k.y) - f.along.w; p = f.radial.xyz * q.x + f.along.xyz * q.y + f.normal.xyz * z;
    float edge = side * 0.5 * f.grid.x; size *= smoothstep(edge, edge * 0.8, length(q)); h.w = k.z; return size > 0;
}
/// Lumps on the sunlit face are bright. Those deeper in stand in each other's shade.
static float iceShade(constant IceFrame &f, float3 p) { float z = dot(p, f.normal.xyz) + f.along.w, down = saturate(0.5 - z / f.normal.w * sign(f.sun.w)); return exp(-down * f.light.w); }

vertex IceOut iceVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]], constant packed_float3 *mesh [[buffer(2)]]) {
    IceOut o; float3 p; float size; float4 h; if (!icePlace(f, instance, 4, p, size, h)) { o = {}; o.position = float4(0, 0, -1, 1); return o; }
    float3 axis = normalize(h.xyz - 0.5 + 1e-3), v = float3(mesh[id * 2]), n = float3(mesh[id * 2 + 1]), squash = 0.62 + 0.38 * abs(axis.yzx); float a = h.w * 6.283 + frame.sun.w * (h.x - 0.5) * 0.12, c = cos(a), s = sin(a); v *= squash; n = normalize(n / squash); v = v * c + cross(axis, v) * s + axis * dot(axis, v) * (1 - c); n = n * c + cross(axis, n) * s + axis * dot(axis, n) * (1 - c);
    o.view = p + v * size; o.position = frame.viewProjection * float4(o.view, 1); o.normal = n; o.uv = 0; o.size = size; o.seed = h.w * 71; o.color = float4(f.light.rgb * (0.80 + 0.35 * h.x), iceShade(f, p)); return o;
}
static float3 iceLight(constant IceFrame &f, float3 albedo, float3 n, float3 view, float shade) {
    // Ice on all sides throws light around, so no lump is ever dark.
    float3 v = -normalize(view), L = f.sun.xyz; float lit = saturate(dot(n, L)), edge = pow(1 - saturate(dot(n, v)), 3.0), through = pow(saturate(dot(-v, L)), 6.0) * edge * 1.6, shine = pow(saturate(dot(n, normalize(v + L))), 40.0) * 0.5; return albedo * (lit * 1.25 + through + 0.02) * shade + albedo * (0.30 + 0.10 * dot(n, f.normal.xyz * sign(f.sun.w))) + shine * lit * shade + f.back.rgb * albedo * (0.5 + 0.5 * dot(n, f.normal.xyz * sign(f.sun.w)));
}
fragment float4 iceFragment(IceOut in [[stage_in]], constant IceFrame &f [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    float3 n = normalize(in.normal), q = in.normal * 2.1 + in.seed; float4 g = noise(noiseMap, q * 2.0), e = noise(noiseMap, q * 7.0); n = normalize(n - (g.xyz * 0.22 + e.xyz * 0.16)); return float4(iceLight(f, in.color.rgb * (1 + 0.25 * g.w + 0.18 * e.w), n, in.view, in.color.a), 1);
}
/// Farther lumps are cards that are shaded as rough balls.
vertex IceOut iceCardVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]]) {
    IceOut o; float3 p; float size; float4 h; if (!icePlace(f, instance, 1, p, size, h) || length(p) < f.offset.z) { o = {}; o.position = float4(0, 0, -1, 1); return o; }
    float2 c = float2(id & 1, id >> 1) * 2 - 1; float far = length(p), least = far * frame.up.w * 2 * frame.viewport.w * 0.75, grown = max(size, least); o.view = p + (frame.right.xyz * c.x + frame.up.xyz * c.y) * grown * 1.15; o.position = frame.viewProjection * float4(o.view, 1);
    o.normal = 0; o.uv = c * 1.15; o.size = size; o.seed = h.w * 71; o.color = float4(f.light.rgb * (0.80 + 0.35 * h.x) * min(1.0, size * size / (grown * grown) + 0.15), iceShade(f, p)); return o;
}
fragment float4 iceCardFragment(IceOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant IceFrame &f [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    float2 q = in.uv; float wave = noise(noiseMap, float3(q * 0.9, 0) + in.seed).w, r2 = dot(q, q) * (1 + 0.55 * wave); if (r2 > 1) discard_fragment();
    float3 n = normalize(frame.right.xyz * q.x + frame.up.xyz * q.y - frame.forward.xyz * sqrt(1 - r2)); float4 g = noise(noiseMap, float3(q * 2.4, 1.7) + in.seed); n = normalize(n - (frame.right.xyz * g.x + frame.up.xyz * g.y) * 0.30); return float4(iceLight(f, in.color.rgb * (1 + 0.3 * g.w), n, in.view, in.color.a), 1);
}

// MARK: - Entry glow

struct Plasma { float4 nose, back, color, shape; };     // front of the ship, length; the way the air streams past, radius of the shock; w: strength; hot colour, seed
struct PlasmaOut { float4 position [[position]]; float3 world; };
vertex PlasmaOut plasmaVertex(uint id [[vertex_id]], constant Frame &frame [[buffer(0)]], constant Plasma &q [[buffer(1)]]) {
    const uchar corners[36] = { 0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7 };
    uint k = corners[id]; float3 a = q.back.xyz, u = normalize(cross(a, abs(a.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), w = cross(a, u); float wide = q.back.w * 1.85;
    PlasmaOut o; o.world = q.nose.xyz + a * (k & 1 ? q.nose.w : -q.back.w * 0.9) + (u * (k & 2 ? 1.0 : -1.0) + w * (k & 4 ? 1.0 : -1.0)) * wide; o.position = frame.viewProjection * float4(o.world, 1); return o;
}
/// A bow shock that wraps the ship, and a torn wake of glowing air behind it.
fragment SurfaceOut plasmaFragment(PlasmaOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Plasma &q [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    float R = q.back.w, L = q.nose.w / R; float3 a = q.back.xyz, u = normalize(cross(a, abs(a.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), w = cross(a, u), d_ = normalize(in.world), o = -q.nose.xyz / R, p0 = float3(dot(o, a), dot(o, u), dot(o, w)), d = float3(dot(d_, a), dot(d_, u), dot(d_, w));
    float3 lo = float3(-0.9, -1.85, -1.85), hi = float3(L, 1.85, 1.85), inv = 1 / select(d, float3(1e-5), abs(d) < 1e-5), ta = (lo - p0) * inv, tb = (hi - p0) * inv, tn = min(ta, tb), tf = max(ta, tb); float t0 = max(max3(tn.x, tn.y, tn.z), 0.0), t1 = min3(tf.x, tf.y, tf.z); if (t1 <= t0 || length(in.world) / R < (t0 + t1) * 0.5) discard_fragment();        // the far side of the box, so each pixel is worked out once
    // The glow fills a blunt cone, so the ray is cut to that: r*r <= 1.4 x + 0.45, and never wider than the box.
    float k2 = max(dot(d.yz, d.yz), 1e-6), k1 = dot(p0.yz, d.yz), k0 = dot(p0.yz, p0.yz), b1 = k1 - 0.7 * d.x, c1 = k0 - 1.4 * (p0.x + 0.55) - 0.45, q1 = b1 * b1 - k2 * c1, q2 = k1 * k1 - k2 * (k0 - 3.4225); if (q1 <= 0 || q2 <= 0) discard_fragment();
    q1 = sqrt(q1); q2 = sqrt(q2); t0 = max3(t0, (-b1 - q1) / k2, (-k1 - q2) / k2); t1 = min3(t1, (q1 - b1) / k2, (q2 - k1) / k2); if (t1 <= t0) discard_fragment();
    const int steps = 7; float dt = (t1 - t0) / steps, jitter = hash12(in.position.xy), time = frame.sun.w; float3 sum = 0;
    for (int i = 0; i < steps; i++) {
        float3 p = p0 + d * (t0 + (i + jitter) * dt); float s = p.x, r = length(p.yz), x = s + 0.55; if (x < 0) continue;
        float shell = 0.80 * sqrt(x) + 0.08 * x, gap = r - shell; if (gap > 0.45 || (gap < -0.8 && r > 1.6)) continue;
        // Most of the box is too thin to see, so the noise is read only where there is glow.
        float edge = 0.10 + 0.06 * x, core = 0.34 + 0.10 * s; if (abs(gap) > 2.6 * edge && (s < 0.7 || r > 2.6 * core) && (gap > 0 || x > 3.2)) continue; float wild = noise(noiseMap, float3(s * 0.8 - time * 9, p.yz * 2.1) + q.shape.w).w, fine = r < 1.3 && s > 0.6 ? noise(noiseMap, float3(s * 1.7 - time * 17, p.yz * 6.0) + q.shape.w).w : 0.0;
        float front = exp(-pow(gap / edge, 2.0)) * exp(-x * 1.05) * 1.5 * smoothstep(0.0, 0.10, x), sheath = saturate(-gap * 3.0) * exp(-x * 1.5) * 0.12;
        float wake = exp(-pow(r / core, 2.0)) * smoothstep(0.7, 2.4, s) * exp(-max(s - 1.2, 0.0) * 3.4 / L) * (0.30 + 1.1 * saturate(0.45 + 1.1 * wild + 0.7 * fine)) * 0.55;
        float hot = saturate(front * 0.55 + sheath); sum += (mix(q.color.rgb, q.shape.rgb, hot) * (front * (0.8 + 0.5 * wild) + sheath) + q.color.rgb * wake) * smoothstep(L, L * 0.6, s);
    }
    SurfaceOut out; out.color = float4(sum * dt * q.color.w * 2, 0); float mid = max(-dot(p0, d), 0.0); out.depth = saturate(frame.forward.w / max(clamp(mid, t0, t1) * R * dot(d_, frame.forward.xyz), frame.forward.w)); return out;
}
