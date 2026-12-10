#version 440

// a soap bubble cut in wood: an ink line, a film of thin colours, two lights
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;
    float wobble;
    float burst;
    float seed;
    float size;
    float tint;
    float night;
    vec4 depth;
};

float hash(float n) { return fract(sin(n * 127.1 + 311.7) * 43758.5453); }

void main() {
    // the bubble takes up three fifths of the item, the rest is room for its drops
    vec2 p = (qt_TexCoord0 * 2.0 - 1.0) * 1.6667;
    float a = atan(p.y, p.x), d = length(p), px = 2.0 * 1.6667 / max(size, 1.0);
    float r = 0.94 + wobble * (0.055 * sin(2.0 * a + t * 7.0 + seed) + 0.030 * sin(3.0 * a - t * 5.3 + seed * 2.0));
    float in_ = 1.0 - smoothstep(r - px, r + px, d), q = d / r;

    vec4 o = vec4(0.0);
    if (burst < 1.0) {
        vec2 from = vec2(cos(seed * 3.0), sin(seed * 3.0)) * r;
        float hole = burst > 0.0 ? smoothstep(burst * 7.0 - 0.10, burst * 7.0, distance(p, from)) : 1.0;

        vec3 film = 0.5 + 0.5 * cos(6.2832 * (vec3(0.02, 0.36, 0.68) + q * 1.25 + 0.14 * sin(a * 2.0 + t * 0.9 + seed) + t * 0.05));
        film = mix(film, vec3(0.86, 0.93, 0.95), 0.42);
        float rim = pow(clamp(q, 0.0, 1.0), 5.0);
        vec4 body = vec4(film, 1.0) * (0.10 + 0.50 * rim);
        body = mix(body, vec4(depth.rgb, 1.0), tint * (0.80 - 0.25 * (p.y * 0.5 + 0.5)));
        float l1 = 1.0 - smoothstep(0.055, 0.085, abs(q - 0.74)), arc = 1.0 - smoothstep(0.34, 0.50, abs(a + 2.25));
        float l2 = 1.0 - smoothstep(0.03, 0.055, abs(q - 0.80)), arc2 = 1.0 - smoothstep(0.16, 0.28, abs(a - 0.80));
        float dot_ = 1.0 - smoothstep(0.045, 0.07, distance(p / r, vec2(-0.21, -0.70)));
        body = mix(body, vec4(1.0, 0.995, 0.96, 1.0), 0.92 * max(max(l1 * arc, dot_), 0.75 * l2 * arc2));
        float thick = (0.030 + 0.018 * sin(a * 1.0 + 0.9 + seed)) + px * 0.6;
        float ink = smoothstep(r - thick - px, r - thick + px, d);
        vec3 line = mix(vec3(0.10, 0.23, 0.40), vec3(0.80, 0.87, 0.90), night);
        body = mix(body, vec4(line, 1.0), ink * 0.88);
        o = body * in_ * hole;
    }
    if (burst > 0.0) {
        for (int i = 0; i < 14; i++) {
            float n = float(i) + seed * 17.0, w = 6.2832 * (float(i) + hash(n) * 0.8) / 14.0, out_ = 1.0 - pow(1.0 - burst, 2.6);
            vec2 c = vec2(cos(w), sin(w)) * (0.90 + out_ * (0.22 + 0.44 * hash(n + 3.0))) + vec2(0.0, burst * burst * 0.34);
            float s = (0.030 + 0.050 * hash(n + 7.0)) * (1.0 - burst * burst), e = distance(p, c);
            vec4 drop = mix(vec4(0.10, 0.23, 0.40, 1.0), vec4(0.92, 0.97, 0.97, 1.0), 1.0 - smoothstep(s * 0.55 - px, s * 0.55 + px, e));
            float in2 = 1.0 - smoothstep(s - px, s + px, e);
            o = mix(o, drop, in2 * step(0.004, s));
        }
    }
    fragColor = o * qt_Opacity;
}
