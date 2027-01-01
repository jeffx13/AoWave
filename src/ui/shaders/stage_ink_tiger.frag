#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"
#include "ink.glsl"

vec2 spun(vec2 p, vec2 at, float a) {
    vec2 d = p - at;
    return at + vec2(cos(a) * d.x - sin(a) * d.y, sin(a) * d.x + cos(a) * d.y);
}

// jam turns the eyes, air.z shuts them, lw twitches whiskers, jig moves tail, shoulders, paw
void main() {
    const vec2 whole = vec2(1378.0, 711.0);
    vec2 u = v, q = (v - box.xy) / box.zw, b = u * whole;
    for (int i = 0; i < 2; i++) {
        vec2 d = b - (i == 0 ? vec2(146.7, 429.6) : vec2(247.7, 418.4));
        b -= jam * vec2(8.0, 5.0) * exp(-dot(d, d) / 288.0);
    }
    float tail = smoothstep(740.0, 1260.0, b.x) * smoothstep(360.0, 240.0, b.y);
    b.y += tail * (sin(t * 1.35) * 20.0 + sin(t * 0.7) * 9.0);
    b.x += tail * cos(t * 1.1) * 8.0;
    float whiskers = (smoothstep(130.0, 70.0, b.x) + smoothstep(285.0, 330.0, b.x) * smoothstep(470.0, 390.0, b.x))
                   * smoothstep(370.0, 430.0, b.y) * smoothstep(560.0, 500.0, b.y);
    b.y += sin(t * 31.0) * 3.6 * lw * whiskers;
    b.y -= sin(t * 1.7) * 5.0 * smoothstep(420.0, 640.0, b.x) * smoothstep(980.0, 780.0, b.x) * smoothstep(430.0, 90.0, b.y);
    b = spun(b, vec2(1200.0, 205.0), jig.x * smoothstep(360.0, 150.0, length(b - vec2(1285.0, 120.0))));
    vec2 back = (b - vec2(340.0, 250.0)) / vec2(250.0, 190.0);
    b.y -= jig.y * 30.0 * exp(-dot(back, back));
    b = spun(b, vec2(345.0, 455.0), jig.z * smoothstep(185.0, 70.0, length((b - vec2(205.0, 668.0)) * vec2(1.0, 1.2))));
    u = b / whole;

    vec4 g = texture(pic, u);
    float L = g.r, M = g.a, shut = texture(flow, u).r;
    if (outside(u)) { L = 1.0; M = 0.0; }
    // the tail's arc grazes the picture's upper edge
    M *= smoothstep(0.0, 9.0, b.y);
    if (air.z > 0.5 && (length((b - vec2(151.0, 429.0)) / vec2(30.0, 31.0)) < 1.0 || length((b - vec2(252.0, 419.0)) / vec2(34.0, 36.0)) < 1.0)) L = shut;
    o = plate(inked(q, pow(L, 1.15), M), v);
}
