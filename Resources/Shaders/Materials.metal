// How materials answer light. Pure functions without any scene state, shared by the ship, the stations and the planets.

/// Cook-Torrance highlight of a smooth or rough dielectric: GGX facets, Smith shadowing and Schlick's Fresnel term.
static float ggx(float3 n, float3 v, float3 l, float rough, float f0) {
    float3 h = normalize(v + l); float a = rough * rough, a2 = a * a, nh = saturate(dot(n, h)), nl = saturate(dot(n, l)), nv = max(dot(n, v), 0.04), dd = nh * nh * (a2 - 1) + 1;
    float k = (rough + 1) * (rough + 1) / 8, G = 1 / ((nl * (1 - k) + k) * (nv * (1 - k) + k)), F = f0 + (1 - f0) * pow(1 - saturate(dot(v, h)), 5); return a2 / (M_PI_F * dd * dd) * G * F * 0.25 * nl;
}

/// The same for metal with a grain. The widths are those of the facets along the grain and across it, so a brushed plate draws its highlight out into a streak.
static float3 brushedHighlight(float3 n, float3 v, float3 l, float3 grain, float2 wide, float3 f0) {
    float3 h = normalize(v + l), side = cross(n, grain); float nl = saturate(dot(n, l)), nv = max(dot(n, v), 0.03);
    float3 q = float3(dot(h, grain) / wide.x, dot(h, side) / wide.y, saturate(dot(n, h))); float d2 = dot(q, q), D = 1 / (M_PI_F * wide.x * wide.y * d2 * d2);
    float seen = nl * length(float3(wide.x * dot(v, grain), wide.y * dot(v, side), nv)), lit = nv * length(float3(wide.x * dot(l, grain), wide.y * dot(l, side), nl));
    return min(D * 0.5 / max(seen + lit, 1e-4), 48.0) * (f0 + (1 - f0) * pow(1 - saturate(dot(v, h)), 5)) * nl;
}

/// Share of its surroundings that a surface mirrors.
static float3 mirrored(float3 f0, float nv, float rough) { return f0 + (max(float3(1 - rough), f0) - f0) * pow(1 - saturate(nv), 5); }

/// Colour of a body that glows by its own heat, from Planck's law at 610, 550 and 465 nm. The strongest channel is 1.
static float3 heatColor(float kelvin) {
    float3 x = 14388 / (float3(0.610, 0.550, 0.465) * max(kelvin, 500.0)), c = float3(11.84, 19.87, 46.0) * exp(x.r - x) / (1 - exp(-x)); return c / max3(c.r, c.g, c.b);
}

/// Air crossed on the way to the Sun, in scale heights, on a round world whose radius is x scale heights. It grows without a jump through the horizon.
static float airMass(float x, float mu) {
    float c = sqrt(M_PI_F * 0.5 * x); if (mu >= 0) return c / ((c - 1) * mu + 1);
    float s = sqrt(max(1 - mu * mu, 1e-6)); return max(2 * sqrt(M_PI_F * 0.5 * x * s) * exp(min(x * (1 - s), 60.0)) - c / ((c - 1) * -mu + 1), c);
}

/// Film response in the ACES working space, AP1. Working there lets very bright colours turn white as they do on film. Matrices from the published primaries of sRGB and AP1.
static float3 filmic(float3 c) {
    const float3x3 into = float3x3(float3(0.6131, 0.0702, 0.0206), float3(0.3395, 0.9164, 0.1096), float3(0.0474, 0.0134, 0.8698)), back = float3x3(float3(1.7051, -0.1303, -0.0240), float3(-0.6218, 1.1408, -0.1290), float3(-0.0833, -0.0105, 1.1530));
    c = max(into * max(c, 0.0), 0.0); c = (c * (2.51 * c + 0.03)) / (c * (2.43 * c + 0.59) + 0.14); return saturate(back * saturate(c));
}
