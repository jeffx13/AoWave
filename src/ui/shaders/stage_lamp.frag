#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// q 0 is the round red lantern on a string, 1 the square one that floats
void main() {
    vec2 p = (v - 0.5) * 2.0;
    float fl = 0.88 + 0.12 * sin(t * 3.1 + turn * 9.0) * sin(t * 1.7 + turn * 5.0);
    vec4 c = vec4(0.0);
    vec3 ink_ = vec3(0.078, 0.137, 0.231);
    if (q < 0.5) {
        float y = (p.y + 0.12) / 0.60, w = 0.74 * sqrt(max(0.0, 1.0 - y * y * 0.94)), x = abs(p.x);
        float body = step(abs(y), 1.0) * smoothstep(w + 0.02, w - 0.02, x);
        float rib = smoothstep(0.80, 1.0, abs(sin(y * 14.0 + 0.8 * p.x * p.x)));
        vec3 red = mix(vec3(0.98, 0.52, 0.26), vec3(0.74, 0.13, 0.08), smoothstep(0.05, 0.95, length(vec2(p.x / 0.74, y)))) * (0.9 + 0.25 * fl);
        c = vec4(mix(red, vec3(0.45, 0.07, 0.05), rib * 0.65), body);
        c = mix(c, vec4(ink_, 1.0), smoothstep(0.045, 0.015, abs(x - w)) * step(abs(y), 1.0) * 0.85);
        float cap = step(abs(abs(y) - 1.0), 0.09) * step(x, 0.30);
        c = mix(c, vec4(0.83, 0.64, 0.24, 1.0), cap);
        float string = step(x, 0.022) * step(p.y, -0.74), tassel = step(x, 0.10) * step(0.54, p.y) * step(0.35, abs(sin(p.x * 60.0)) + 0.3 * step(p.y, 0.62));
        c = mix(c, vec4(ink_, 1.0), string);
        c = mix(c, vec4(0.72, 0.12, 0.08, 1.0), tassel);
        c = mix(vec4(1.0, 0.55, 0.22, 0.34 * glow * fl * smoothstep(1.0, 0.45, length(p + vec2(0.0, 0.12)))), c, c.a);
    } else {
        float x = abs(p.x), box = step(x, 0.34) * step(-0.42, p.y) * step(p.y, 0.34), wood = step(x, 0.46) * step(0.34, p.y) * step(p.y, 0.48);
        float hot = exp(-dot(p - vec2(0.0, 0.10), p - vec2(0.0, 0.10)) * 5.0);
        c = vec4(mix(vec3(0.95, 0.66, 0.30), vec3(1.0, 0.95, 0.74), hot) * (0.86 + 0.2 * fl), box);
        c = mix(c, vec4(ink_, 1.0), box * max(step(0.30, x), max(step(p.y, -0.37), step(x, 0.018))));
        c = mix(c, vec4(0.27, 0.17, 0.12, 1.0), wood);
        float w = smoothstep(0.30, 0.0, abs(p.x + 0.05 * sin(p.y * 30.0 + t * 3.0))) * smoothstep(0.48, 0.52, p.y) * smoothstep(1.0, 0.5, p.y);
        c = mix(vec4(1.0, 0.72, 0.36, max(w * 0.55, 0.30 * glow * fl * smoothstep(0.95, 0.2, length(p + vec2(0.0, 0.05))))), c, c.a);
    }
    o = out_(c);
}
