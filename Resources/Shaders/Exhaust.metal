// Glowing and drifting gas around the ship: the drive's plume, cold gas from the thrusters, ice jets on moons, and the shock and trail of an entry.

struct Plume { float4 origin, axis, color, shape; };    // w: length, radius, brightness; shape: 0 torch, 1 thruster, 2 ice jet, 3 entry trail, 4 shock cone or 5 umbrella of a volcano, seed, air pressure around it from 0 to 1 (cone: its spread along the axis), throttle
struct PlumeOut { float4 position [[position]]; float3 world; uint id [[flat]]; };

vertex PlumeOut plumeVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Plume *plumes [[buffer(1)]]) {
    const uchar corners[36] = { 0,1,2, 2,1,3, 4,6,5, 5,6,7, 0,4,1, 1,4,5, 2,3,6, 6,3,7, 0,2,4, 4,2,6, 1,5,3, 3,5,7 };
    Plume q = plumes[instance]; uint k = corners[id]; float3 a = q.axis.xyz, u = normalize(cross(a, abs(a.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), w = cross(a, u); int kind = int(q.shape.x + 0.5); float wide = q.axis.w * (kind == 0 ? 2.6 : kind == 1 ? 3.4 : kind == 2 ? 1.8 : kind == 3 ? 2.4 : kind == 5 ? 1.6 : min(3.4, 0.96 + q.shape.z));      // the box fits the gas closely, so few pixels are worked out in vain
    PlumeOut o; o.world = q.origin.xyz + a * (k & 1 ? q.origin.w : -q.origin.w * 0.03) + (u * (k & 2 ? 1.0 : -1.0) + w * (k & 4 ? 1.0 : -1.0)) * wide; o.position = frame.viewProjection * float4(o.world, 1); o.id = instance; return o;
}

/// Light of the drive at a point of its plume. Along the axis the gas is squeezed and swells again: at each waist a bright disc stands, and cones of light join them into diamonds.
static float3 torchGas(constant Plume &q, float s, float r, float smear, float swirl) {
    float air = q.shape.z, power = q.shape.w, grow = mix(0.52 + 0.85 * s, 0.50 + 0.34 * s, air), edge = r / grow, fall = pow(1 - s, 1.7);
    // The cells crowd together downstream and stretch with more thrust.
    float cells = mix(9.0, 13.0, air) - 2.5 * power, c = cells * (1 - pow(1 - s, 1.35)) + 0.5, f = abs(fract(c) - 0.5) * 2, near = saturate(1.3 - smear * cells * 2.2), fade = exp(-s * mix(4.6, 3.0, air));
    float width = 0.07 + 0.36 * f, cone = exp(-pow(edge / width, 2.0)), disc = exp(-pow((1 - f) / 0.11, 2.0)) * exp(-pow(edge / 0.40, 2.0)), mean = exp(-pow(edge / 0.27, 2.0)) * 0.42;
    float diamonds = mix(mean, cone * 0.62 + disc * 1.5, near) * fade, core = exp(-edge * edge * 9.0) * exp(-s * 2.4), body = exp(-edge * edge * 2.3), skirt = exp(-pow((edge - 1.0) / 0.34, 2.0)) * exp(-s * 5.0);
    return (float3(0.80, 0.93, 1.0) * (diamonds * 2.3 + core * 0.28) + q.color.rgb * body * 0.34 + float3(0.36, 0.22, 1.0) * skirt * 0.30) * fall * (1 + 0.30 * clamp(swirl, -1.0, 1.0));
}

/// Cold gas: no light of its own. It spreads fast, thins out, and shows only by the sunlight on it.
static float3 coldGas(constant Plume &q, constant Frame &frame, float s, float r, float swirl, float toSun) {
    float grow = 0.10 + 1.9 * s, edge = r / grow, thin = 0.020 / (grow * grow + 0.012), pulse = 0.62 + 0.38 * sin(s * 11.0 - frame.sun.w * 46.0 + q.shape.y);
    float lit = 0.10 + frame.panelsStarboard.w * (0.75 + 1.9 * pow(saturate(toSun), 4.0)); return (q.color.rgb * lit * frame.shipSun.rgb + frame.planetColor.rgb * frame.planetLight.w * 0.5) * exp(-edge * edge * 2.0) * (thin + 0.16 * exp(-s * 2.6) / grow) * pow(1 - s, 1.5) * pulse * (1 + 0.8 * swirl);
}

/// The trail of an entry: air that was torn into ions and glows on while it cools behind the ship.
static float3 trailGas(constant Plume &q, float s, float r, float swirl) {
    float grow = 0.42 + 0.95 * sqrt(s), edge = r / grow, body = exp(-edge * edge * 2.0), core = body * body * body; return (mix(float3(1.5, 1.15, 0.85), q.color.rgb, saturate(s * 5.0)) * core * 0.75 + q.color.rgb * body * 0.38) * exp(-s * 3.4) * (1 - s) * smoothstep(0.0, 0.05, s) * saturate(0.55 + 1.35 * swirl);
}

/// The shock behind a fast ship is a thin cone of squeezed air. A ray meets it at two points at most, and each shines more the flatter it is met.
static float3 shockCone(constant Plume &q, float3 op, float3 dp, float od, float dd, float t0, float t1, float3 a, float pixel, float time, texture3d<float> noiseMap) {
    float R = q.axis.w, L = q.origin.w, k = q.shape.z * R / L, r0 = 0.95 * R; float A = dot(dp, dp) - k * k * dd * dd, B = dot(op, dp) - k * dd * (r0 + k * od), C = dot(op, op) - (r0 + k * od) * (r0 + k * od), disc = B * B - A * C; float3 sum = 0;
    if (disc <= 0 || abs(A) < 1e-7) return sum;
    for (int i = 0; i < 2; i++) {
        float t = (-B + (i ? 1 : -1) * sqrt(disc)) / A, x = od + dd * t, s = x / L; if (t < t0 || t > t1 || s <= 0.0 || s >= 1) continue;
        float3 across = op + dp * t, n = normalize(across - a * (k * length(across))); float slant = min(1 / max(abs(dot(n, dp + dd * a)), 0.22), 4.5), torn = saturate(0.35 + 1.5 * noise(noiseMap, across / R * 1.7 + a * (s * 9.0 - time * 5.0) + q.shape.y, pixel).w);
        sum += q.color.rgb * slant * exp(-s * 2.6) * (1 - s) * (1 - s) * smoothstep(0.02, 0.30, s) * torn * torn;
    }
    return sum * 0.05;
}

/// Gas and ash of a volcano on a moon without air: a column that opens into an umbrella, brightest along the top where the grains turn over.
static float3 umbrella(constant Plume &q, float s, float r, float streaks, float smear) {
    float rho = r / 1.45, top = 1 - rho * rho; if (rho >= 1.05) return 0; float wide = 0.085 + smear, edge = (s - top) / wide, rim = exp(-edge * edge) * (0.45 + 0.55 * (1 - rho)), inside = s < top ? 0.17 * (1 - 0.5 * rho) : 0.0, stem = exp(-pow(r / (0.07 + 0.22 * s), 2.0)) * pow(saturate(1 - s), 0.7) * 0.8;
    return q.color.rgb * (rim * 0.75 * 0.085 / wide + inside + stem) * (0.72 + 0.55 * streaks);
}

/// Integrates a jet along the view ray.
fragment SurfaceOut plumeFragment(PlumeOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Plume *plumes [[buffer(1)]], texture3d<float> noiseMap [[texture(0)]]) {
    constant Plume &q = plumes[in.id]; float L = q.origin.w, R = q.axis.w; int kind = int(q.shape.x + 0.5); float3 a = q.axis.xyz, d = normalize(in.world), o = -q.origin.xyz; float time = frame.sun.w, pixel = length(fwidth(d)) * 0.7 * length(o) / R, wide = kind == 0 ? 2.6 : kind == 3 ? 2.4 : kind == 2 ? 1.8 : kind == 5 ? 1.6 : 3.4;
    float od = dot(o, a), dd = dot(d, a); float3 op = o - od * a, dp = d - dd * a; float A = max(dot(dp, dp), 1e-5), B = dot(op, dp), C = dot(op, op) - pow(R * wide, 2.0), disc = B * B - A * C;
    if (disc < 0) discard_fragment();
    float t0 = (-B - sqrt(disc)) / A, t1 = (-B + sqrt(disc)) / A; float x0 = (-0.03 * L - od) / (abs(dd) < 1e-4 ? 1e-4 : dd), x1 = (L - od) / (abs(dd) < 1e-4 ? 1e-4 : dd); t0 = max(max(t0, min(x0, x1)), 0.0); t1 = min(t1, max(x0, x1));
    if (t1 <= t0 || length(in.world) < (t0 + t1) * 0.5) discard_fragment();
    if (kind == 4) { SurfaceOut cone; cone.color = float4(shockCone(q, op, dp, od, dd, t0, t1, a, pixel, time, noiseMap) * q.color.w, 0); float near = max(-(od * dd - dot(o, d)) / A, 0.0); cone.depth = saturate(frame.forward.w / max(clamp(near, t0, t1) * dot(d, frame.forward.xyz), frame.forward.w)); return cone; }
    // The gas is a cone, so the ray is cut again to the widest part that it can meet.
    float most = saturate(max(od + dd * t0, od + dd * t1) / L), reach = R * (kind == 0 ? 1.9 * (0.52 + 0.85 * most) : kind == 3 ? 1.6 * (0.42 + 0.95 * sqrt(most)) : kind == 2 ? 1.7 * (0.05 + most) : kind == 5 ? 1.55 : 1.8 * (0.10 + 1.9 * most)); disc = B * B - A * (dot(op, op) - reach * reach); if (disc <= 0) discard_fragment(); t0 = max(t0, (-B - sqrt(disc)) / A); t1 = min(t1, (-B + sqrt(disc)) / A); if (t1 <= t0) discard_fragment();        // the far side of the box, so each pixel is worked out once and shines alike from outside and inside
    const int steps = kind == 2 || kind == 5 ? 10 : kind == 3 ? 4 : 14; float dt = (t1 - t0) / steps, jitter = hash12(in.position.xy), smear = max(dt * abs(dd) / L, 0.0); float3 sum = 0; pixel = max(pixel, dt * sqrt(A) / R) * 1.4;
    for (int i = 0; i < steps; i++) {
        float t = t0 + (i + jitter) * dt; float s = (od + dd * t) / L, r = length(op + dp * t) / R; if (s < 0 || s >= 1) continue; float3 across = (op + dp * t) / R;
        // Outside the gas there is nothing to add, so the noise is not read.
        if (r > (kind == 0 ? 1.9 * (0.52 + 0.85 * s) : kind == 3 ? 1.6 * (0.42 + 0.95 * sqrt(s)) : kind == 2 ? 1.7 * (0.05 + s) : kind == 5 ? 1.55 : 1.8 * (0.10 + 1.9 * s))) continue;
        if (kind == 2) {        // Vapour and ice grains that spread out as they climb
            float grow = 0.05 + 1.0 * s, edge = r / grow, n = 1 + 0.8 * noise(noiseMap, across * 1.1 + a * (s * 4.0 - time * 0.05) + q.shape.y, pixel).w;
            sum += q.color.rgb * exp(-edge * edge * 1.9) * pow(saturate(1 - s), 1.6) * smoothstep(-0.01, 0.02, s) * 0.085 / grow * n;
        } else if (kind == 5) { float3 ray = across / max(r, 0.02); sum += umbrella(q, s, r, noise(noiseMap, ray * 2.6 + a * (s * 0.8 - time * 0.03) + q.shape.y, pixel).w, dt * abs(dd) / L * 0.6); }
        else if (kind == 0) sum += torchGas(q, s, r, smear, noise(noiseMap, across * 1.4 + a * (s * 5.0 - time * 6.0) + q.shape.y, pixel).w);
        else if (kind == 1) sum += coldGas(q, frame, s, r, noise(noiseMap, across * 1.5 + a * (s * 6.0 - time * 9.0) + q.shape.y, pixel).w, dot(d, frame.sun.xyz));
        else sum += trailGas(q, s, r, noise(noiseMap, across * 1.4 + a * (s * 18.0 - time * 8.0) + q.shape.y, pixel).w);
    }
    SurfaceOut out; out.color = float4(sum * dt / R * q.color.w * 2, 0); float mid = max(-(od * dd - dot(o, d)) / A, 0.0); out.depth = saturate(frame.forward.w / max(clamp(mid, t0, t1) * dot(d, frame.forward.xyz), frame.forward.w)); return out;
}

// MARK: - Entry glow

struct Plasma { float4 nose, back, color, shape, flow; };     // front of the ship, length; the way the air streams past, radius of the shock; w: strength; hot colour, seed; flow: gap in front of the nose in shock radii, share of ions, Mach number, air density over sea level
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
    float k2 = max(dot(d.yz, d.yz), 1e-6), k1 = dot(p0.yz, d.yz), k0 = dot(p0.yz, p0.yz), b1 = k1 - 0.7 * d.x, c1 = k0 - 1.4 * (p0.x + q.flow.x) - 0.60, q1 = b1 * b1 - k2 * c1, q2 = k1 * k1 - k2 * (k0 - 3.4225); if (q1 <= 0 || q2 <= 0) discard_fragment();
    q1 = sqrt(q1); q2 = sqrt(q2); t0 = max3(t0, (-b1 - q1) / k2, (-k1 - q2) / k2); t1 = min3(t1, (q1 - b1) / k2, (q2 - k1) / k2); if (t1 <= t0) discard_fragment();
    // Far behind the nose only the wake is left, which is much narrower.
    float s0 = p0.x + d.x * t0, s1 = p0.x + d.x * t1; if (min(s0, s1) + q.flow.x > 3.2) { float slim = 2.6 * (0.34 + 0.10 * max(s0, s1)), q3 = k1 * k1 - k2 * (k0 - slim * slim); if (q3 <= 0) discard_fragment(); q3 = sqrt(q3); t0 = max(t0, (-k1 - q3) / k2); t1 = min(t1, (q3 - k1) / k2); if (t1 <= t0) discard_fragment(); }
    const int steps = 4; float dt = (t1 - t0) / steps, jitter = fract(52.9829189 * fract(0.06711056 * floor(in.position.x) + 0.00583715 * floor(in.position.y))), time = frame.sun.w; float3 sum = 0;
    for (int i = 0; i < steps; i++) {
        float3 p = p0 + d * (t0 + (i + jitter) * dt); float s = p.x, r = length(p.yz), x = s + q.flow.x; if (x < 0) continue;
        float shell = 0.80 * sqrt(x) + 0.08 * x, gap = r - shell, open = smoothstep(1.85, 1.25, r); if (gap > 0.45 || (gap < -0.8 && r > 1.6)) continue;
        // Most of the box is too thin to see, so the noise is read only where there is glow.
        float edge = 0.10 + 0.06 * x, core = 0.34 + 0.10 * s; bool behind = s > 0.7 && r < 2.6 * core, shock = gap < 2.6 * edge && (gap > -2.6 * edge || x < 3.2); if (!behind && !shock) continue; float3 light = 0;
        if (shock) {
            // Gas torn into ions shines blue and violet in a thin skin on the outer side of the shock.
            float a = gap / edge, b = (a - 1.1) / 0.75, dim = exp(-x) * smoothstep(0.0, 0.10, x), front = exp(-a * a) * dim * 1.4, skin = exp(-b * b) * dim * q.flow.y * 1.08, sheath = saturate(-gap * 3.0) * exp(-x * 1.5) * 0.12, hot = saturate(front * 0.55 + sheath);
            light = (mix(q.color.rgb, q.shape.rgb, hot) * (front * 0.85 + sheath) + float3(0.42, 0.34, 1.25) * skin * 0.62) * open;
        }
        if (behind) light += q.color.rgb * exp(-pow(r / core, 2.0) - max(s - 1.2, 0.0) * 3.4 / L) * smoothstep(0.7, 2.4, s) * (0.165 + 0.605 * saturate(0.45 + 1.4 * noise(noiseMap, float3(s * 1.1 - time * 12, p.yz * 3.2) + q.shape.w).w));
        sum += light * smoothstep(L, L * 0.6, s);
    }
    SurfaceOut out; out.color = float4(sum * dt * q.color.w * 2, 0); float mid = max(-dot(p0, d), 0.0); out.depth = saturate(frame.forward.w / max(clamp(mid, t0, t1) * R * dot(d_, frame.forward.xyz), frame.forward.w)); return out;
}
