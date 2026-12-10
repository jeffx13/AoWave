#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"
#include "ink.glsl"

// ink alone in c1; turn is 0 a picture's shape, 5 rings on a pond, 6 rain
void main() {
    vec2 u = v, p = u * px;
    vec4 s = vec4(c1, 0.0);
    int kind = int(turn + 0.5);
    if (kind == 0) {
        s.a = outside(u) ? 0.0 : texture(pic, u).a * air.x;
    } else if (kind == 1) {
        // a waterfall, light and ink running down its still streaks as far as jig.x
        u.x += (noise(vec2(p.y / 90.0 - t * 0.9, p.x / 40.0)) - 0.5) * 0.008;
        float runs = noise(vec2(p.x / 3.4, p.y / 150.0 - t * 2.6)) * 0.6 + noise(vec2(p.x / 9.0, p.y / 260.0 - t * 1.7)) * 0.4;
        s.a = texture(pic, u).a * mix(1.0, smoothstep(0.20, 0.68, runs) * 1.2, jig.y)
            * smoothstep(jig.x, jig.x - 170.0, p.y + (noise(vec2(p.x / 14.0, 1.0)) - 0.5) * 70.0) * air.x * glow;
    } else if (kind == 2) {
        // storm clouds that gather from the upper right
        vec2 q = u + (vec2(noise(u * vec2(5.0, 4.0) + t * 0.22), noise(u * vec2(5.0, 4.0) - t * 0.19 + 7.0)) - 0.5) * 0.045;
        float far = length(vec2(1.0 - u.x, u.y * 0.9)) + (noise(p / 90.0) - 0.5) * 0.34 + (noise(p / 28.0) - 0.5) * 0.10;
        s.a = clamp(texture(pic, q).a * step(q.x, 1.0) * step(0.0, q.y) * 1.08, 0.0, 0.94) * smoothstep(0.0, 0.07, glow * 1.75 - 0.25 - far) * air.x;
    } else if (kind == 3) {
        // painted in view, red of pic is when each part comes and glow the time
        vec4 g = texture(pic, u);
        float wet = smoothstep(glow - 0.10, glow - 0.01, g.r);
        s = vec4(mix(c1, c1 * 0.6, wet), clamp(g.a * smoothstep(glow, glow - 0.010, g.r) * (1.0 + 0.3 * wet), 0.0, 1.0) * air.x);
    } else if (kind == 4) {
        // the brush, leaning by jig.x and pressed by jig.y
        float up = 0.9684 - u.y;
        u.x += jig.x * up;
        u.x = 0.0184 + (u.x - 0.0184) * (1.0 - jig.y * smoothstep(0.17, 0.0, up));
        s = texture(pic, u);
        if (u.x < 0.0 || u.x > 1.0) s.a = 0.0;
        s.rgb *= air.y;
    } else if (kind == 5) {
        p -= px * 0.5 + spot;
        float r = length(p * vec2(0.62, 1.0)), f = fract((r + noise(p / 42.0 + t * 0.12) * 16.0) / 17.0 - t * 0.32);
        s.a = smoothstep(0.20, 0.06, abs(f - 0.5)) * smoothstep(0.46, 0.70, noise(p / vec2(58.0, 26.0) + vec2(t * 0.1, 4.0)))
            * smoothstep(84.0, 56.0, r) * smoothstep(10.0, 34.0, r) * 0.55 * glow;
    } else if (kind == 6) {
        p.x += p.y * 0.19;
        float at = floor(p.x / 11.0), h = hash(vec2(at + 400.0, 0.0)), y = fract(p.y / (430.0 + h * 260.0) - t * (1.5 + h * 0.8) + h * 7.0);
        s.a = smoothstep(0.17, 0.0, abs(y - 0.5)) * smoothstep(1.3, 0.2, abs(fract(p.x / 11.0) - 0.5) * 11.0) * step(0.38, hash(vec2(at + 403.0, 3.0)))
            * 0.82 * glow * smoothstep(0.0, 0.3, u.x);
    } else {
        // a carp, solid from c3 to c2, whose eyes follow the pointer
        const vec2 whole = vec2(450.0, 900.0);
        vec2 b = u * whole;
        b.x += (sin(t * 1.5 - b.y * 0.009) * 6.0 + sin(t * 0.8) * 3.0) * smoothstep(470.0, 300.0, b.y);
        b.y += sin(t * 5.2) * 0.13 * (max(0.0, 146.0 - b.x) + max(0.0, b.x - 314.0)) * smoothstep(228.0, 250.0, b.y) * smoothstep(372.0, 350.0, b.y);
        vec4 g = texture(pic, b / whole);
        float L = g.r;
        for (int i = 0; i < 2; i++) {
            vec2 d = b - (i == 0 ? vec2(168.5, 196.0) : vec2(260.0, 197.5));
            float ring = length(d * vec2(1.0, 0.84));
            L = mix(L, 0.66, smoothstep(10.0, 8.0, ring));
            L = mix(L, 0.02, smoothstep(7.6, 6.2, length((d - jam * 4.2) * vec2(1.0, 0.80))));
            L = mix(L, 0.40 + 0.2 * noise(b * 0.3), smoothstep(17.0, 15.0, ring) * lw);
        }
        s = vec4(mix(c3, c2, L), outside(b / whole) ? 0.0 : g.a * glow);
    }
    o = plate(s, v);
}
