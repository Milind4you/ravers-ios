//
//  RaveBunny.metal
//  The Rave bunny (Android core/components/RaveBunny3d.kt, same shader in Metal): a bone white bunny head with
//  red inner ears and a glossy black visor whose lights are its face. The shape is a distance field walked by
//  one ray a pixel; the edge is softened from how closely the ray passed.
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

struct BunnyU {
    float4 rot;    // cos yaw, sin yaw, cos pitch, sin pitch
    float4 body;   // cos roll, sin roll, hop, stretch
    float4 ears;   // left, right, perk, eyes open
    float4 face;   // bars, scan, joy, level
    float4 light;  // glow, echo, echo strength, time
};

constant float3 HEAD = float3(0.0, -0.46, 0.0);
constant float3 SIZE = float3(0.74, 0.64, 0.64);
constant float VISOR = -0.36;

static float3 toObject(float3 v, thread const BunnyU& u) {
    float3 r = float3(v.x, u.rot.z * v.y + u.rot.w * v.z, u.rot.z * v.z - u.rot.w * v.y);
    return float3(u.rot.x * r.x - u.rot.y * r.z, r.y, u.rot.y * r.x + u.rot.x * r.z);
}
static float3 toView(float3 v, thread const BunnyU& u) {
    float3 r = float3(u.rot.x * v.x + u.rot.y * v.z, v.y, u.rot.x * v.z - u.rot.y * v.x);
    return float3(r.x, u.rot.z * r.y - u.rot.w * r.z, u.rot.w * r.y + u.rot.z * r.z);
}
static float egg(float3 p, float3 r) {
    float a = length(p / r);
    return a * (a - 1.0) / max(length(p / (r * r)), 0.001);
}
// x: distance to the bunny. y: how much closer the visor is than the fur. z: inside the red of an ear.
static float3 bunnyMap(float3 p, thread const BunnyU& u) {
    float head = egg(p - HEAD, SIZE);

    float a = p.x < 0.0 ? u.ears.x : u.ears.y;
    float c = cos(a); float s = sin(a);
    float3 q = float3(abs(p.x), p.y, p.z) - float3(0.29, -0.04, -0.04);
    q.xy = float2(c * q.x - s * q.y, s * q.x + c * q.y);
    q.z += 0.10 * q.y * q.y * (1.0 - u.ears.z);
    float len = 0.98 + 0.14 * u.ears.z;
    float h = clamp(q.y, 0.0, len);
    float w = 0.13 + 0.09 * smoothstep(-0.3, 0.7, h / len) - 0.02 * smoothstep(0.5, 1.0, h / len);
    float red = length(float2(q.x, q.y - clamp(q.y, 0.24, len - 0.03))) - w * 0.56;
    red = q.z > 0.0 ? red : 1.0;
    float ear = (length(float3(q.x, q.y - h, q.z * 1.6)) - w) * 0.66;
    ear += 0.035 * smoothstep(0.03, -0.06, red);

    float k = max(0.12 - abs(head - ear), 0.0) / 0.12;
    float fur = min(head, ear) - k * k * 0.03;

    float tall = mix(0.13, 0.215, smoothstep(-0.45, 0.40, p.z));
    float rim = abs(p.y - VISOR) - tall;
    float shell = egg(p - HEAD, SIZE + 0.045);
    float m = max(0.07 - abs(shell - rim), 0.0) / 0.07;
    float visor = max(shell, rim) + m * m * 0.0175;
    return float3(min(fur, visor), fur - visor, red);
}
// A dark club: a soft light above, a thin strip on the left and a red one on the right.
static float3 room(float3 d) {
    float top = smoothstep(0.35, 0.85, d.y);
    float strip = smoothstep(0.90, 0.965, dot(d, float3(-0.7317, 0.3049, 0.6097)));
    float side = smoothstep(0.72, 0.98, dot(d, float3(0.9523, -0.0501, 0.3007)));
    return float3(1.0, 0.95, 0.92) * (0.55 * top + 1.3 * strip) + float3(1.0, 0.10, 0.13) * 1.1 * side;
}
static float boxSd(float2 p, float2 b, float r) {
    float2 d = abs(p) - b + r;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}
static float lit(float d, float px) { return 1.0 - smoothstep(-px, px, d) + 0.30 * exp(-max(d, 0.0) * 16.0); }

// The lights on the visor.
static float screenLights(float2 p, float px, thread const BunnyU& u) {
    float2 e = float2(abs(p.x) - 0.27, p.y);
    float eyes = boxSd(e, float2(0.125, 0.018 + 0.095 * u.ears.w), 0.018 + 0.055 * u.ears.w);
    float2 uu = e + float2(0.0, 0.055);
    float smile = max(abs(length(uu) - 0.115) - 0.034, -uu.y + 0.02);
    float plain = max(1.0 - u.face.x - u.face.y - u.face.z, 0.0);
    float on = plain * lit(eyes, px) + u.face.z * lit(smile, px);
    float id = clamp(floor(p.x / 0.115 + 0.5), -4.0, 4.0);
    float high = 0.012 + 0.115 * u.face.w * abs(sin(u.light.w * 9.0 + id * 1.3));
    on += u.face.x * lit(length(float2(p.x - id * 0.115, p.y - clamp(p.y, -high, high))) - 0.032, px);
    on += u.face.y * lit(boxSd(p - float2(sin(u.light.w * 5.0) * 0.33, 0.0), float2(0.15, 0.055), 0.05), px);
    return on;
}
// The bunny's flat outline, for the light behind it.
static float flat2(float2 p, thread const BunnyU& u) {
    float head = (length((p - HEAD.xy) / SIZE.xy) - 1.0) * 0.64;
    float a = p.x < 0.0 ? u.ears.x : u.ears.y;
    float2 q = float2(abs(p.x) - 0.29, p.y + 0.04);
    float2 dir = float2(sin(a), cos(a)) * (0.98 + 0.14 * u.ears.z);
    float ear = length(q - dir * clamp(dot(q, dir) / dot(dir, dir), 0.0, 1.0)) - 0.21;
    return min(head, ear);
}

[[ stitchable ]] half4 raveBunny(float2 frag, half4 color, float2 res, float4 rot, float4 body, float4 ears, float4 face, float4 light) {
    BunnyU u = { rot, body, ears, face, light };
    float view = 2.5 * 1.5;
    float2 uv = (frag - 0.5 * res) / res.y * view;
    uv.y = -uv.y;
    float px = view / res.y;
    float edge = length(uv) / (0.5 * view);

    // Move the page instead of the bunny: hop, stretch from the chin, tilt from the neck.
    float2 at = uv - float2(0.0, body.z - 0.05);
    float tallness = 1.0 + body.w;
    at = float2(at.x * tallness, (at.y + 1.1) / tallness - 1.1);
    at.y += 0.9;
    at = float2(body.x * at.x - body.y * at.y, body.y * at.x + body.x * at.y);
    at.y -= 0.9;

    float4 back = float4(0.0);
    float fade = 1.0 - smoothstep(0.62, 1.0, edge);
    if (light.x + light.z > 0.001 && fade > 0.0) {
        float d = flat2(at, u);
        float halo = light.x * 0.42 * exp(-max(d, 0.0) * 3.2) * fade;
        float rings = 0.0;
        if (light.z > 0.001) {
            for (int i = 0; i < 3; i++) {
                float ph = fract(light.y + float(i) / 3.0);
                rings += (1.0 - smoothstep(0.0, 0.010 + px, abs(d - 0.06 - ph * 0.72))) * (1.0 - ph) * (1.0 - ph);
            }
            rings *= 0.85 * light.z * fade;
        }
        float grain = halo > 0.004 ? fract(sin(dot(frag, float2(12.9898, 78.233))) * 43758.5) / 255.0 : 0.0;
        float a = clamp(halo + rings + grain, 0.0, 1.0);
        back = float4(min(float3(0.92, 0.05, 0.11) * halo + float3(1.0, 0.22, 0.27) * rings, float3(a)), a);
    }
    if (dot(at, at) > 2.4) { return half4(back); }

    float3 vd = normalize(float3(at * 0.2, -1.0));
    float3 ro = toObject(float3(0.0, 0.0, 5.0), u);
    float3 rd = toObject(vd, u);
    float t = 3.4;
    float nearest = 100.0; float best = t;
    for (int i = 0; i < 44; i++) {
        float d = bunnyMap(ro + rd * t, u).x;
        if (d < nearest) { nearest = d; best = t; }
        if (d < 0.002 || t > 6.6) { break; }
        t += d * 0.9;
    }
    float alpha = nearest < 0.0025 ? 1.0 : clamp(1.25 - nearest / px, 0.0, 1.0);
    if (alpha <= 0.0) { return half4(back); }

    float3 p = ro + rd * best;
    float3 no = float3(0.0);
    for (int i = 0; i < 4; i++) {
        float3 e = i == 0 ? float3(1.0, -1.0, -1.0) : (i == 1 ? float3(-1.0, -1.0, 1.0) : (i == 2 ? float3(-1.0, 1.0, -1.0) : float3(1.0)));
        no += e * bunnyMap(p + e * 0.006, u).x;
    }
    no = normalize(no);
    float3 what = bunnyMap(p, u);
    float3 n = toView(no, u);

    float key = max(0.25 + 0.75 * dot(n, float3(-0.4385, 0.6821, 0.5847)), 0.0);
    float side = max(dot(n, float3(0.9350, 0.0500, 0.3512)), 0.0);
    float f = 1.0 - max(dot(n, -vd), 0.0);

    // Fur, the red inside the ears, the nose and the mouth.
    float3 skin = mix(float3(0.95, 0.91, 0.84), float3(0.95, 0.0, 0.01), 1.0 - smoothstep(-px, px, what.z));
    if (no.z > 0.0) {
        float nose = length((p.xy - float2(0.0, -0.69)) * float2(1.0, 1.35)) - 0.068;
        float2 m = float2(abs(p.x) - 0.062, p.y + 0.775);
        float mouth = max(abs(length(m) - 0.062) - 0.013, m.y);
        skin = mix(skin, float3(0.30, 0.12, 0.11), 1.0 - smoothstep(-px, px, mouth));
        skin = mix(skin, float3(0.95, 0.0, 0.01), 1.0 - smoothstep(-px, px, nose));
    }
    // Darker under the visor and where the ears grow out of the head.
    float shade = 1.0 - 0.55 * (1.0 - smoothstep(0.0, 0.11, abs(p.y - VISOR) - 0.21));
    shade *= 1.0 - 0.28 * (1.0 - smoothstep(0.0, 0.30, abs(p.y - 0.10)));
    float3 col = skin * (0.40 + 0.70 * key) * shade + float3(1.0, 0.06, 0.09) * (0.50 * side * side + 0.35 * light.x * f * f * f);

    // The visor: black glass with the lights behind it.
    float glass = smoothstep(-px, px, what.y);
    float3 dark = float3(0.012) + room(reflect(vd, n)) * (0.10 + 0.75 * f * f * f);
    if (no.z > 0.0) { dark += float3(1.0, 0.02, 0.04) * screenLights(float2(p.x, p.y - VISOR), px, u); }
    col = mix(col, dark, glass);

    float4 c = float4(clamp(col, 0.0, 1.0) * alpha, alpha);
    return half4(c + back * (1.0 - alpha));
}
