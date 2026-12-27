// The flight deck: frames, consoles, live screens and the canopy glass. Follows Stations.metal in one library. Places are in metres around the pilot's eye.

struct Cockpit {
    float4x4 matrix;                // metres around the eye to camera-relative km
    float4x4 shadow;                // metres to shadow clip space
    float4 sun;                     // direction to the Sun in ship axes; w: share of sunlight
    float4 light;                   // colour and strength of the screens' glow on the deck; w: throttle
    float4 screens[9];              // middle, half width to the right and half height upwards of each screen
};
struct CabinOut { float4 position [[position]]; float3 place; float3 normal; float material [[flat]]; float occlusion; float3 shadow; };

vertex CabinOut cabinVertex(uint id [[vertex_id]], constant Frame &frame [[buffer(0)]], constant HullVertex *mesh [[buffer(1)]], constant Cockpit &c [[buffer(2)]]) {
    HullVertex v = mesh[id]; CabinOut o; o.place = v.position; o.normal = v.normal; o.material = v.material; o.occlusion = v.occlusion; o.position = frame.viewProjection * float4((c.matrix * float4(o.place, 1)).xyz, 1);
    float4 s = c.shadow * float4(o.place + o.normal * 0.004, 1); o.shadow = float3(s.xy * float2(0.5, -0.5) + 0.5, s.z); return o;
}
vertex float4 cabinShadowVertex(uint id [[vertex_id]], constant HullVertex *mesh [[buffer(1)]], constant Cockpit &c [[buffer(2)]]) { return c.shadow * float4(float3(mesh[id].position), 1); }

/// Light of the three screens on a point of the deck.
static float3 screenGlow(constant Cockpit &c, float3 p, float3 n) {
    float3 sum = 0; for (int i = 0; i < 3; i++) { float3 to = c.screens[i * 3].xyz - p, face = normalize(cross(c.screens[i * 3 + 1].xyz, c.screens[i * 3 + 2].xyz)); float d2 = dot(to, to) + 0.02; to /= sqrt(d2); sum += c.light.rgb * saturate(dot(n, to) * 0.8 + 0.2) * saturate(dot(face, -to)) / d2; } return sum;
}
fragment float4 cabinFragment(CabinOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Cockpit &c [[buffer(2)]], constant LandShade &ground [[buffer(7)]], texture3d<float> noiseMap [[texture(0)]], depth2d<float> shadowMap [[texture(4)]], depth2d_array<float> landMaps [[texture(7)]]) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float3 n = normalize(in.normal), v = normalize(-in.place), p = in.place; if (dot(n, v) < 0) n = -n; int material = int(in.material + 0.5);
    float grain = noise(noiseMap, p * 210.0).w, wear = fbm(noiseMap, p * 9.0, 3, 0.6).w; float3 albedo = 0.05, f0 = 0.04, glow = 0; float rough = 0.6;
    if (material == 0) { albedo = float3(0.040, 0.043, 0.048) * (1 + 0.35 * grain + 0.4 * wear); rough = 0.62; n = normalize(n + 0.05 * noise(noiseMap, p * 260.0).xyz); }          // moulded console
    else if (material == 1) { albedo = float3(0.058, 0.061, 0.068) * (1 + 0.35 * wear + 0.06 * grain); f0 = 0.09; rough = 0.46 + 0.14 * wear; n = normalize(n + 0.012 * noise(noiseMap, p * 330.0).xyz); }                                                       // coated frame
    else if (material == 2) { albedo = float3(0.30, 0.31, 0.33) * (1 + 0.3 * wear); f0 = 0.45; rough = 0.34; }                                                                       // bare edges and keys
    else if (material == 3) { float pick = hash12(floor(p.xy * 90)); float3 tint = pick < 0.55 ? float3(0.35, 0.75, 1.0) : pick < 0.85 ? float3(1.0, 0.62, 0.22) : float3(0.35, 1.0, 0.5); glow = tint * 0.55; albedo = 0.1; }      // small lamps
    else if (material == 4) { float weave = sin(p.x * 900) * sin(p.y * 900 + p.z * 900); albedo = float3(0.030, 0.031, 0.034) * (1 + 0.25 * weave); rough = 0.85; }                       // dark cloth against glare
    else { albedo = float3(0.62, 0.30, 0.06); rough = 0.5; }                                                                                                                         // marked handles
    float3 L = c.sun.xyz; float lit = saturate(dot(n, L)), shade = 0; if (lit > 0 && c.sun.w > 0) { float texel = 1.0 / float(shadowMap.get_width()); for (int i = 0; i < 9; i++) shade += shadowMap.sample_compare(soft, in.shadow.xy + float2(i % 3 - 1, i / 3 - 1) * texel * 1.3, in.shadow.z - 0.0012); shade /= 9; }
    float3 world = (c.matrix * float4(p, 1)).xyz; if (shade > 0) shade *= landShade(ground, landMaps, world, 0);
    float3 sun = frame.shipSun.rgb * c.sun.w * shade * 0.92, below = float3(dot(frame.planetLight.xyz, normalize(frame.shipMatrix[0].xyz)), dot(frame.planetLight.xyz, normalize(frame.shipMatrix[1].xyz)), dot(frame.planetLight.xyz, normalize(frame.shipMatrix[2].xyz)));
    float3 color = albedo * lit * sun + ggx(n, v, L, rough, 1.0) * f0 * sun;
    color += albedo * frame.planetColor.rgb * (0.5 + 0.5 * dot(n, below)) * frame.planetLight.w * in.occlusion + albedo * frame.shipSky.rgb * (0.6 + 0.4 * n.z) * in.occlusion;
    // The light that lies on the console brightens the parts around it.
    color += albedo * frame.shipSun.rgb * c.sun.w * saturate(L.z * 0.5 + 0.35) * 0.05 * in.occlusion; float3 screens = screenGlow(c, p, n); color += (albedo + f0 * 0.25) * screens; float edge = pow(1 - saturate(dot(n, v)), 4.0); color += f0 * edge * (frame.shipSky.rgb + screens * 0.5);
    // The fire of an entry lights the deck through the canopy, and it flickers.
    if (frame.flow.w > 0) { float t = frame.sun.w, burn = frame.flow.w * (0.82 + 0.12 * sin(t * 23.0) + 0.08 * sin(t * 41.0 + 1.3)); color += (albedo * (0.35 + 0.65 * saturate(n.z * 0.4 + n.x * 0.7)) + f0 * edge * 0.6) * float3(1.35, 0.62, 0.40) * burn * 0.85 * in.occlusion; }
    color += albedo * float3(0.030, 0.034, 0.042) * in.occlusion; return float4(color + glow, 1);
}

struct ScreenGlassOut { float4 position [[position]]; float2 uv; float3 place; uint id [[flat]]; };
vertex ScreenGlassOut deckScreenVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Frame &frame [[buffer(0)]], constant Cockpit &c [[buffer(2)]]) {
    float2 q = float2(id & 1, id >> 1) * 2 - 1; ScreenGlassOut o; o.place = c.screens[instance * 3].xyz + c.screens[instance * 3 + 1].xyz * q.x + c.screens[instance * 3 + 2].xyz * q.y; o.uv = float2(q.x * 0.5 + 0.5, 0.5 - q.y * 0.5); o.id = instance;
    o.position = frame.viewProjection * float4((c.matrix * float4(o.place, 1)).xyz, 1); return o;
}
constexpr sampler panelSampler(filter::linear, mip_filter::linear, max_anisotropy(4), address::clamp_to_edge);
fragment float4 deckScreenFragment(ScreenGlassOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Cockpit &c [[buffer(2)]], texture2d<float> screens [[texture(19)]]) {
    float2 uv = float2((in.uv.x + in.id) / 3, in.uv.y); float3 color = screens.sample(panelSampler, uv, bias(-0.4)).rgb; float2 rim = min(in.uv, 1 - in.uv) * float2(1.33, 1); float edge = smoothstep(0.0, 0.012, min(rim.x, rim.y));
    // The cover glass holds a faint picture of the bright canopy above.
    float3 n = normalize(cross(c.screens[in.id * 3 + 1].xyz, c.screens[in.id * 3 + 2].xyz)), v = normalize(-in.place), r = reflect(-v, n); float f = 0.03 + 0.97 * pow(1 - saturate(dot(n, v)), 5); float glint = pow(saturate(dot(r, c.sun.xyz)), 900.0) * c.sun.w * 3;
    return float4(color * edge * 0.62 + f * (frame.shipSky.rgb * 0.8 + frame.planetColor.rgb * frame.planetLight.w * saturate(r.z) * 0.6) + glint * 0.2 + 0.002, 1);
}

/// Canopy panes. They let light through and mirror a little of the world, the screens and the Sun, most of all at a flat angle.
fragment float4 canopyFragment(CabinOut in [[stage_in]], constant Frame &frame [[buffer(0)]], constant Cockpit &c [[buffer(2)]], texture3d<float> noiseMap [[texture(0)]], texture2d<float> screens [[texture(19)]]) {
    float3 n = normalize(in.normal), d = normalize(in.place), p = in.place; if (dot(n, d) > 0) n = -n; float nv = saturate(-dot(n, d)), f = 0.035 + 0.965 * pow(1 - nv, 5); float3 r = reflect(d, n), color = 0;
    for (int i = 0; i < 3; i++) {
        float3 m = c.screens[i * 3].xyz, a = c.screens[i * 3 + 1].xyz, b = c.screens[i * 3 + 2].xyz, k = normalize(cross(a, b)); float down = dot(r, k); if (down > -0.02) continue; float t = dot(m - p, k) / down; if (t <= 0) continue;
        float3 q = p + r * t - m; float2 s = float2(dot(q, a) / dot(a, a), dot(q, b) / dot(b, b)); if (max(abs(s.x), abs(s.y)) < 1) color += screens.sample(panelSampler, float2((s.x * 0.5 + 0.5 + i) / 3, 0.5 - s.y * 0.5), level(1.5)).rgb * 0.9;
    }
    float3x3 axes = float3x3(frame.shipMatrix[0].xyz, frame.shipMatrix[1].xyz, frame.shipMatrix[2].xyz) * (1 / frame.shipState.z); float3 out = axes * r; color += worldMirror(frame, out, 0.08) * 0.7 + frame.shipSky.rgb * 0.45; color *= f * 0.42;
    // Fine scratches and dust light up around the Sun and in the light of a bright world.
    float toSun = saturate(dot(d, c.sun.xyz)), scratch = pow(saturate(noise(noiseMap, p * float3(18, 55, 21)).w * 1.6 + 0.1), 3.0) + 0.6 * pow(saturate(noise(noiseMap, p * float3(70, 24, 40) + 3).w * 1.7), 4.0); float seen = saturate(c.sun.x * 2 + 0.4);
    color += frame.shipSun.rgb * c.sun.w * seen * (pow(toSun, 24.0) * (0.010 + 0.16 * scratch) + pow(toSun, 3.0) * 0.006 * scratch); color += frame.planetColor.rgb * frame.planetLight.w * scratch * 0.0012;
    // Shocked gas streams over the panes from below the nose, with hot threads in it. The glass itself warms at its lower edge.
    if (frame.flow.w > 0) {
        float3 flow = float3(dot(axes[0], frame.flow.xyz), dot(axes[1], frame.flow.xyz), dot(axes[2], frame.flow.xyz)) / max(length(frame.flow.xyz), 1e-4); float t = frame.sun.w, face = saturate(dot(d, flow)), low = saturate(0.55 - d.z * 1.1);
        float3 stream = d * 3.0 + flow * (t * 3.4); float torn = noise(noiseMap, stream * float3(0.8, 2.2, 1.5)).w, strand = pow(saturate(noise(noiseMap, d * float3(3, 13, 4) + flow * (t * 7.0)).w * 1.5 + 0.12), 3.0);
        float veil = frame.flow.w * frame.flow.w * (0.20 + 0.80 * pow(face, 1.6)) * (0.35 + 0.65 * low) * saturate(0.32 + 1.5 * torn); color += float3(1.25, 0.46, 0.30) * veil * 0.24 + float3(1.3, 0.95, 0.85) * strand * veil * 0.42 + float3(1.2, 0.30, 0.08) * frame.flow.w * f * 0.30;
    }
    return float4(color, saturate(0.02 + f * 0.25));
}

// MARK: - Screens

struct Stroke { float4 box; float4 color; float4 style; };       // two points in screen points; w of the colour: strength; kind (0 line, 1 box, 2 ring, 3 letter, 4 ball), width or radius, then letter cell or angles
struct Ball { float4 up, north, east; float4 marks[4]; };       // directions in ship axes; w of a mark: 1 when it is shown
struct StrokeOut { float4 position [[position]]; float2 at; uint id [[flat]]; };

vertex StrokeOut strokeVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Stroke *list [[buffer(0)]], constant float4 &size [[buffer(1)]]) {
    Stroke s = list[instance]; float2 lo = min(s.box.xy, s.box.zw), hi = max(s.box.xy, s.box.zw); int kind = int(s.style.x); float pad = kind == 0 ? s.style.y + 1.5 : kind == 2 || kind == 4 ? 0 : 0.5; if (kind == 2 || kind == 4) { lo = s.box.xy - s.style.y - 3; hi = s.box.xy + s.style.y + 3; }
    float2 c = float2(id & 1, id >> 1), p = mix(lo - pad, hi + pad, c); StrokeOut o; o.at = p; o.id = instance; o.position = float4(p.x / size.x * 2 - 1, 1 - p.y / size.y * 2, 0, 1); return o;
}
fragment float4 strokeFragment(StrokeOut in [[stage_in]], constant Stroke *list [[buffer(0)]], constant Ball &ball [[buffer(2)]], texture2d<float> letters [[texture(0)]]) {
    constant Stroke &s = list[in.id]; int kind = int(s.style.x); float2 p = in.at; float cover = 0;
    if (kind == 0) { float2 a = s.box.xy, b = s.box.zw - a, q = p - a; float t = saturate(dot(q, b) / max(dot(b, b), 1e-6)); cover = saturate(s.style.y * 0.5 + 0.5 - length(q - b * t)); }
    else if (kind == 1) { float2 m = (s.box.xy + s.box.zw) * 0.5, h = abs(s.box.zw - s.box.xy) * 0.5, q = h - abs(p - m); cover = saturate(min(q.x, q.y) + 0.5); }
    else if (kind == 2) { float2 q = p - s.box.xy; float r = length(q), wide = s.box.z; cover = saturate(wide * 0.5 + 0.5 - abs(r - s.style.y)); if (s.style.w > s.style.z) { float a = atan2(-q.y, q.x); a += a < s.style.z ? 6.2831853 : 0; cover *= step(a, s.style.w); } if (s.box.w > 0.5) cover = saturate(s.style.y - r + 0.5); }
    else if (kind == 3) { constexpr sampler t(filter::linear, address::clamp_to_edge); float2 q = (p - s.box.xy) / (s.box.zw - s.box.xy); if (any(q < 0) || any(q > 1)) return 0; cover = letters.sample(t, float2(s.style.y + q.x * s.style.z, s.style.w + q.y * 0.125)).r; }
    else {
        float2 q = (p - s.box.xy) / s.style.y * float2(1, -1); float r2 = dot(q, q); if (r2 > 1) return 0; float z = sqrt(1 - r2); float3 d = float3(z, -q.x, q.y);      // ship axes: ahead, port, up
        float high = asin(clamp(dot(d, ball.up.xyz), -1.0, 1.0)) * 57.29578, round = atan2(dot(d, ball.east.xyz), dot(d, ball.north.xyz)) * 57.29578, wide = 57.3 / s.style.y / max(z, 0.2);
        float3 color = high > 0 ? mix(float3(0.10, 0.34, 0.66), float3(0.03, 0.12, 0.34), saturate(high / 80)) : mix(float3(0.42, 0.22, 0.09), float3(0.16, 0.08, 0.04), saturate(-high / 80));
        float cosine = max(cos(high / 57.29578), 0.05), ten = abs(high / 10 - rint(high / 10)) * 10, major = abs(high / 30 - rint(high / 30)) * 30, side = abs(round / 30 - rint(round / 30)) * 30 * cosine, step_ = abs(round / 10 - rint(round / 10)) * 10 * cosine;
        float line = saturate(1.1 - ten / wide) * step(step_, 2.2) * 0.45 + saturate(1.2 - major / wide) * 0.5 + saturate(1.0 - side / wide) * 0.35 * step(abs(high), 80.0); color += line * float3(0.7, 0.85, 1.0); color = mix(color, float3(1.0, 0.95, 0.8), saturate(1.8 - abs(high) / wide)); color *= 0.45 + 0.55 * z;
        for (int i = 0; i < 4; i++) if (ball.marks[i].w > 0.5) {
            float3 m = ball.marks[i].xyz; bool behind = m.x < 0; if (behind) continue; float2 e = float2(-m.y, m.z); float g = length(q - e) * s.style.y; float3 tint = i == 0 ? float3(0.45, 1.0, 0.40) : i == 1 ? float3(1.0, 0.35, 0.30) : i == 2 ? float3(1.0, 0.45, 1.0) : float3(1.0, 0.85, 0.35);
            float2 b = abs(q - e) * s.style.y; float mark = saturate(1.8 - abs(g - 11)) + (i == 0 || i == 2 ? saturate(2.6 - g) : 0) + (i != 3 ? saturate(1.5 - min(b.x, b.y)) * step(11.0, g) * step(g, 20.0) : 0); color = mix(color, tint, saturate(mark));
        }
        return float4(color * saturate((1 - sqrt(r2)) * s.style.y), 1) * s.color.w;
    }
    cover *= s.color.w; return float4(s.color.rgb * cover, cover);
}
