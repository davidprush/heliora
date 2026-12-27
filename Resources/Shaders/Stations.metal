// Stations, probes and the handles of a planned burn.

struct Structure {
    float4x4 matrix;                // metres to camera-relative km
    float4x4 shadow;                // metres to shadow clip space
    float4 sun;                     // direction to the Sun; w: share of sunlight
    float4 planetLight;             // direction to the planet below; w: share of the sky it fills
    float4 planetColor;
    float4 info;                    // angle of the turning ring, seconds, 1 when it casts shadows, brightness of its lamps
};
struct StructureOut { float4 position [[position]]; float3 local; float3 normal; float3 localNormal; float3 world; float3 shadow; float material [[flat]]; float occlusion; };

/// Parts with an occlusion under zero belong to the turning ring.
static float3 turned(float3 p, float occlusion, constant Structure &s) {
    if (occlusion >= 0) return p;
    float c = cos(s.info.x), n = sin(s.info.x);
    return float3(p.x, c * p.y - n * p.z, n * p.y + c * p.z);
}

vertex StructureOut structureVertex(uint id [[vertex_id]], constant Frame &frame [[buffer(0)]], constant HullVertex *mesh [[buffer(1)]], constant Structure &s [[buffer(2)]]) {
    HullVertex v = mesh[id]; StructureOut o; float3 place = turned(float3(v.position), v.occlusion, s), n = turned(float3(v.normal), v.occlusion, s); float4 w = s.matrix * float4(place, 1);
    o.world = w.xyz; o.position = frame.viewProjection * float4(w.xyz, 1); o.local = float3(v.position); o.localNormal = float3(v.normal);
    o.normal = (s.matrix * float4(n, 0)).xyz * 1000; o.material = v.material; o.occlusion = abs(v.occlusion);
    float4 q = s.shadow * float4(place + n * 0.25, 1); o.shadow = float3(q.xy * float2(0.5, -0.5) + 0.5, q.z); return o;
}
vertex float4 structureShadowVertex(uint id [[vertex_id]], constant HullVertex *mesh [[buffer(1)]], constant Structure &s [[buffer(2)]]) { return s.shadow * float4(turned(float3(mesh[id].position), mesh[id].occlusion, s), 1); }

fragment float4 structureFragment(StructureOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Structure &s [[buffer(2)]], texture3d<float> noiseMap [[texture(0)]], depth2d<float> shadowMap [[texture(4)]]) {
    constexpr sampler shadowSampler(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float3 n = normalize(in.normal), ln = normalize(in.localNormal), v = -normalize(in.world), p = in.local; int material = int(in.material + 0.5);
    if (dot(n, v) < 0) { n = -n; ln = -ln; }
    // Round parts are laid out along and around them, flat parts in their own plane.
    float around = atan2(p.z, p.y), reach = length(p.yz); float3 al = abs(ln);
    float2 uv = al.x > 0.8 ? p.yz : (al.z > al.y ? p.xy : p.xz); float aa = max(length(fwidth(uv)), 1e-4);
    float grime = fbm(noiseMap, p * 0.11, 4, 0.6).w;
    float3 albedo = 0.72, glow = 0; float rough = 0.52, f0 = 0.04;
    float2 cell = uv / float2(5.4, 3.4); cell.x += 0.5 * fmod(floor(cell.y), 2.0); float2 id = floor(cell), f = fract(cell); float tone = hash12(id + 3.1);
    float seam = min(min(f.x, 1 - f.x) * 5.4, min(f.y, 1 - f.y) * 3.4), line = smoothstep(0.02 + aa, 0.05 + 2 * aa, seam) , fade = saturate(1.4 - aa * 1.6); line = mix(1.0, line, fade);
    if (material == 0) {
        albedo = mix(float3(0.80, 0.82, 0.84), float3(0.71, 0.735, 0.77), tone * 0.7 * fade + 0.35 * (1 - fade)) * (0.94 + 0.16 * grime) * mix(0.72, 1.0, line); rough = 0.42 + 0.18 * tone; f0 = 0.05;
        if (tone > 0.975 && fade > 0.3) albedo = mix(albedo, float3(0.86, 0.38, 0.12), 0.8 * fade);
    } else if (material == 1) { albedo = float3(0.075, 0.08, 0.09) * (0.8 + 0.6 * tone * fade) * mix(0.6, 1.0, line); rough = 0.58; f0 = 0.05;
    } else if (material == 2) { albedo = float3(0.36, 0.37, 0.39) * (0.85 + 0.3 * grime); rough = 0.34; f0 = 0.5;
    } else if (material == 3) {
        // Solar cells: a dark blue grid with fine silver lines.
        float2 g = fract(uv / 1.6), h = fract(uv / 0.4); float edge = min(min(g.x, 1 - g.x), min(g.y, 1 - g.y)) * 1.6, thin = min(min(h.x, 1 - h.x), min(h.y, 1 - h.y)) * 0.4;
        float wide = 1 - smoothstep(0.03, 0.05 + aa, edge) , small = (1 - smoothstep(0.004, 0.010 + aa, thin)) * saturate(1 - aa * 8);
        albedo = mix(float3(0.032, 0.068, 0.195) * (0.85 + 0.45 * hash12(floor(uv / 1.6))), float3(0.58, 0.62, 0.68), saturate(wide * saturate(1.2 - aa * 2.0) * 0.85 + small * 0.30)); rough = 0.14; f0 = 0.14;
    } else if (material == 4) { float crease = noise(noiseMap, p * 0.7).w + 0.6 * noise(noiseMap, p * 2.3).w; n = normalize(n + 0.18 * (noise(noiseMap, p * 1.1).xyz)); albedo = float3(0.62, 0.40, 0.12) * (0.75 + 0.5 * crease); rough = 0.36; f0 = 0.55;
    } else if (material == 5) {
        // Lamps keep their colour in the occlusion value: red, green, amber or white.
        float k = in.occlusion; float3 c = k < 0.3 ? float3(1.0, 0.07, 0.04) : k < 0.5 ? float3(0.06, 1.0, 0.22) : k < 0.7 ? float3(1.0, 0.52, 0.10) : float3(0.95, 0.97, 1.0);
        float beat = k < 0.7 ? 0.35 + 0.65 * smoothstep(0.55, 0.95, 0.5 + 0.5 * sin(s.info.y * 2.6 + p.x * 0.4 + p.z * 0.1)) : 1.0;
        albedo = 0.25; glow = c * 4.5 * beat * s.info.w;
    } else {
        // Walls with rows of windows.
        float along = al.x > 0.8 ? reach : p.x, turn = al.x > 0.8 ? around * reach : (reach > 0.5 ? around * reach : p.z); float2 w = float2(along / 1.9, turn / 2.4), wi = floor(w), wf = fract(w); float pick = hash12(wi + 7.7), wa = max(length(fwidth(w)), 1e-4);
        float pane = smoothstep(0.0, 0.08 + wa, min(wf.x - 0.24, 0.76 - wf.x)) * smoothstep(0.0, 0.08 + wa, min(wf.y - 0.28, 0.72 - wf.y)); float lit = step(0.24, pick), near = saturate(1.35 - wa * 1.15);
        albedo = mix(float3(0.78, 0.80, 0.83) * (0.92 + 0.16 * grime), float3(0.03), pane * near); rough = mix(0.42, 0.12, pane * near);
        glow = mix(float3(1.0, 0.78, 0.44), float3(0.72, 0.90, 1.0), step(0.78, pick)) * (mix(0.18 * 0.76, pane * lit, near)) * 2.45 * s.info.w;
    }
    float ao = material == 5 ? 1.0 : in.occlusion, shade = 1; float3 sun = s.sun.xyz; float ndl = saturate(dot(n, sun));
    if (s.info.z > 0.5 && ndl > 0) {
        float sum = 0; for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) sum += shadowMap.sample_compare(shadowSampler, in.shadow.xy + float2(i, j) * 1.1 / 2048, in.shadow.z - 0.0012);
        shade = all(in.shadow.xy > 0) && all(in.shadow.xy < 1) ? sum / 9 : 1;
    }
    float3 diffuse = albedo * (1 - f0), color = (diffuse * ndl + ggx(n, v, sun, rough, f0) * 3.4) * float3(1, 0.97, 0.92) * 1.38 * shade * s.sun.w;
    float below = saturate(dot(n, s.planetLight.xyz) * 0.6 + 0.4); color += diffuse * s.planetColor.rgb * s.planetLight.w * below * 0.95 * ao;
    // Docking floodlight fill and crisp Fresnel rim-light so rotating habitat rings and solar arrays pop against deep space.
    float3 fill = normalize(v + frame.up.xyz * 0.75 - frame.right.xyz * 0.45);
    color += (diffuse * (saturate(dot(n, fill)) * 0.72 + 0.28) * 0.16 + ggx(n, v, fill, rough, f0) * 0.14) * ao;
    float rim = pow(1.0 - saturate(dot(n, v)), 2.8);
    color += mix(float3(0.76, 0.88, 1.0), albedo, 0.42) * rim * 0.34 * ao;
    return float4(color + glow, 1);
}

// MARK: - Burn handles

struct Handle { float4 at, along, color; };     // camera-relative origin and arrow length; direction and thickness; colour and highlight
struct HandleOut { float4 position [[position]]; float3 normal; float3 world; float4 color [[flat]]; };

/// An arrow made from its vertex numbers: a shaft of 12 sides, then the head and its base.
vertex HandleOut handleVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Handle *handles [[buffer(1)]]) {
    constant Handle &h = handles[instance]; float3 axis = h.along.xyz, side = normalize(cross(axis, abs(axis.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0))), up = cross(axis, side);
    float size = h.at.w, thick = h.along.w; float3 p, n; uint k; bool head = id >= 72;
    if (!head) {
        k = id / 6; uint c = id % 6; bool far = c == 2 || c == 4 || c == 5, next = c == 1 || c == 2 || c == 4; float a = (k + (next ? 1 : 0)) * M_PI_F / 6;
        n = side * cos(a) + up * sin(a); p = n * thick * 0.34 + axis * (far ? 0.72 : 0.20) * size;
    } else if (id < 108) {
        k = (id - 72) / 3; uint c = (id - 72) % 3; float a = (k + (c == 1 ? 1.0 : c == 2 ? 0.5 : 0.0)) * M_PI_F / 6; float3 r = side * cos(a) + up * sin(a);
        p = c == 2 ? axis * size : r * thick + axis * 0.70 * size; n = normalize(r * 0.94 + axis * 0.34);
    } else {
        k = (id - 108) / 3; uint c = (id - 108) % 3; float a = (k + (c == 1 ? 1.0 : 0.0)) * M_PI_F / 6; p = axis * 0.70 * size + (c == 2 ? float3(0) : (side * cos(a) + up * sin(a)) * thick); n = -axis;
    }
    HandleOut o; o.world = h.at.xyz + p; o.position = frame.viewProjection * float4(o.world, 1); o.normal = n; o.color = h.color; return o;
}
fragment float4 handleFragment(HandleOut in [[stage_in]]) {
    float3 n = normalize(in.normal), v = -normalize(in.world); float face = abs(dot(n, v)), rim = pow(1 - face, 3.0);
    return float4(in.color.rgb * (0.28 + 0.72 * face + rim * 0.35) * (in.color.w > 0.5 ? 1.9 : 1.05), 1);
}
