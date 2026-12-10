#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// q is how hard, spot.x the slant, spot.y the cloud's depth, c1 the lines, c2 the cloud
float sheet(vec2 p, float wide, float fast, float slant, float seed) {
    float x = (p.x + p.y * slant) / wide, i = floor(x), h = hash(vec2(i, seed));
    float y = fract(p.y / (170.0 + 190.0 * hash(vec2(i, seed + 3.0))) - t * fast * (0.8 + 0.5 * h) + h * 7.0);
    float thin = 0.55 + 0.6 * hash(vec2(i, seed + 5.0));
    return step(1.0 - q * 0.85, hash(vec2(i, seed + 9.0))) * smoothstep(thin, 0.0, abs(fract(x) - 0.5) * wide) * smoothstep(0.0, 0.12, y) * smoothstep(0.72, 0.42, y);
}

void main() {
    vec2 p = v * px;
    float a = sheet(p, 9.0, 2.6, spot.x, 1.0) * 0.75 + sheet(p, 14.0, 2.1, spot.x * 1.5 + 0.06, 21.0) * 0.55;
    float torn = noise(vec2(p.x / 46.0 + t * 0.05, 2.0)) * 0.55 + noise(vec2(p.x / 17.0 - t * 0.03, 7.0)) * 0.25 + noise(vec2(p.x / 160.0, 1.0)) * 0.5;
    float cloud = smoothstep(0.0, -0.45, v.y - spot.y * torn) * step(0.001, spot.y);
    float c = clamp(cloud * 1.4, 0.0, 1.0);
    o = out_(mix(vec4(c1, a), vec4(c2, 1.0), c * 0.9));
}
