#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"
#include "ink.glsl"

// turn picks what moves, 0 nothing, 5 water that runs, 7 hills in mist
void main() {
    vec2 u = v, q = (v - box.xy) / box.zw;
    int kind = int(turn + 0.5);
    float up = 1.0 - u.y;
    if (kind == 1) {
        // it breathes
        u.y += sin(t * 1.7) * 0.007 * smoothstep(0.1, 0.7, u.y);
    } else if (kind == 2) {
        // bamboo hanging in the rain
        u += (vec2(noise(u * vec2(9.0, 5.0) + t * 0.35), noise(u * vec2(9.0, 5.0) - t * 0.3 + 5.0)) - 0.5) * vec2(0.0060, 0.0085)
             * smoothstep(0.0, 0.5, u.y);
    } else if (kind == 3) {
        // a tail
        u.x += sin(t * 1.9 + u.y * 2.6) * 0.026 * smoothstep(0.0, 1.0, u.y);
    } else if (kind == 4) {
        // pines in mist
        u.x += sin(t * 0.6 + u.x * 14.0) * 0.0012 * up;
    } else if (kind == 6) {
        // clouds
        u += (vec2(noise(u * vec2(5.0, 2.0) + t * 0.10), noise(u * vec2(5.0, 2.0) - t * 0.08 + 7.0)) - 0.5) * vec2(0.010, 0.030);
    } else if (kind == 8) {
        // a fish; jig is its heading, how small, how hard its tail beats and its own beat
        vec2 d = (q - 0.5) * vec2(1.0, px.y / px.x);
        float c = cos(jig.x), s = sin(jig.x);
        d = vec2(c * d.x + s * d.y, c * d.y - s * d.x);
        d.x += sin(t * 6.5 + d.y * 8.0 + jig.w) * 0.022 * jig.z * smoothstep(-0.1, 0.4, d.y);
        u = vec2(d.x, d.y / ratio) * jig.y + 0.5;
    } else if (kind == 9) {
        // a branch
        up = clamp(up, 0.0, 1.0);
        float sway = sin(t * 0.9) * 0.5 + sin(t * 0.53 + 1.0) * 0.5 + noise(vec2(t * 0.35, 2.0)) * 1.3 - 0.65;
        u.x -= sway * 0.026 * up * up;
        u += (vec2(noise(u * 15.0 + t * 0.8), noise(u * 15.0 - t * 0.7 + 9.0)) - 0.5) * 0.010 * up;
    } else if (kind == 10) {
        // two puppies asleep
        for (int i = 0; i < 2; i++) {
            vec3 c = i == 0 ? vec3(0.80, 0.86, 0.16) : vec3(0.76, 0.60, 0.13);
            vec2 d = u - c.xy;
            u = c.xy + d * (1.0 - (0.026 + 0.018 * float(i)) * sin(t * 1.5 + float(i) * 1.7) * exp(-dot(d, d) / (c.z * c.z)));
        }
    }

    vec4 g = kind == 5 ? stream(u) : texture(pic, u);
    float L = g.r, M = g.a;
    // the rain's bamboo is ink alone, without its paper
    if (kind == 2) { L = 1.0 - g.a; M = 1.0; }
    if (outside(u)) { L = 1.0; M = 0.0; }
    if (kind == 4) {
        float mist = noise(vec2(u.x * 5.2 - t * 0.045, u.y * 2.6)) * 0.58 + noise(vec2(u.x * 13.0 - t * 0.09, u.y * 6.0 + 3.0)) * 0.42;
        L = mix(pow(L, 2.1), 1.0, smoothstep(0.52, 0.86, mist) * 0.72);
    } else if (kind == 5) {
        L = pow(L, 1.25);
    } else if (kind == 6) {
        L = pow(L, 1.45);
    } else if (kind == 7) {
        float mist = noise(vec2(u.x * 6.0 - t * 0.05, u.y * 3.4)) * 0.6 + noise(vec2(u.x * 15.0 - t * 0.10, u.y * 7.0 + 5.0)) * 0.4;
        L = mix(pow(L, 1.4), 1.0, smoothstep(0.48, 0.80, mist) * 0.75);
    } else if (kind == 10) {
        L = pow(L, 1.3);
    }
    o = plate(inked(q, L, M), v);
}
