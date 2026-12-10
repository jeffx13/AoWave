#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"
#include "ink.glsl"

// its edges come apart like wet ink
void main() {
    vec2 u = v, q = (v - box.xy) / box.zw;
    vec2 b = u * vec2(3400.0, 525.0);
    float scales = smoothstep(1290.0, 1560.0, b.x) * smoothstep(1960.0, 1730.0, b.x) * smoothstep(214.0, 262.0, b.y);
    u.y += scales * (sin(t * 1.25 + b.x * 0.011) * 6.0 + sin(t * 0.7 + b.x * 0.023) * 3.0) / 525.0;
    b = u * vec2(3400.0, 525.0);
    vec4 g = texture(pic, u);
    float L = g.r, M = g.a;
    if (outside(u)) { L = 1.0; M = 0.0; }

    // the outline (jig.w) has nothing to darken there
    float hollow = (1.0 - jig.w) * smoothstep(1370.0, 1420.0, b.x) * smoothstep(1760.0, 1700.0, b.x) * smoothstep(300.0, 240.0, b.y);
    L *= 1.0 - hollow * 0.82;
    for (int i = 0; i < 2; i++) {
        vec3 e = i == 0 ? vec3(1111.0, 265.0, 30.0) : vec3(1214.0, 243.0, 31.0);
        vec2 d = b - e.xy, c = d - jam * e.z * 0.46;
        float r = length(c) + (noise(c * 0.42 + float(i) * 7.0) - 0.5) * 6.0;
        L = mix(L, 0.03, smoothstep(12.5, 10.0, r) * smoothstep(e.z - 1.0, e.z - 5.0, length(d)));
    }

    float x = q.x * px.x, wave = noise(vec2(x / 90.0, 2.0)) * 0.6 + noise(vec2(x / 23.0, 5.0)) * 0.28 + noise(vec2(x / 5.0, 8.0)) * 0.12;
    float cut = smoothstep(0.0, 0.13, (q.y - (0.52 + jig.y + 0.50 * wave)) * 1.1) * (0.55 + 0.45 * noise(vec2(x / 2.3, q.y * 14.0)));
    cut = smoothstep(0.12, 0.62, cut + smoothstep(0.93 - jig.y * 0.2, 1.0, q.y)) * step(jig.x, 0.5);
    // in picture pixels, so it fades as far from the left side in every window
    vec2 s = vec2(x / 958.0, q.y);
    float left = jig.x > 0.5 ? 1.0 : smoothstep(0.02 + jig.z, 0.24 + jig.z * 1.5, s.x + (noise(s * vec2(6.0, 2.4) + vec2(t * 0.05, 0.0)) - 0.5) * 0.22
                                                                                 + (noise(s * vec2(21.0, 8.0)) - 0.5) * 0.06);
    L = mix(1.0, L, left * (1.0 - cut));
    M *= left * (1.0 - cut);
    o = plate(inked(q, L, M), v);
}
