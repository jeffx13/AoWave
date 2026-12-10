#version 440

// a leaf torn out of a notebook: its holes torn through at the left, ruled at the writing's pitch
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    // first is the top ruled line, pitch the step to the next
    float first;
    float pitch;
    float margin;
    float dark;
    vec2 size;
};

float hash(float n) {
    uint q = uint(int(n + 4096.0)) * 1597334673u;
    q = (q ^ (q >> 15)) * 1103515245u;
    return float(q >> 8) / 16777215.0;
}
float wave(float x) { float i = floor(x), f = fract(x); return mix(hash(i), hash(i + 1.0), f); }

float outside(vec2 p) {
    float cell = mod(p.y - 4.0, 15.0) - 7.5;
    float hole = 3.4 - length(vec2(p.x - 7.0, cell));
    float slit = min(7.0 - p.x, 1.6 - abs(cell + (p.x - 7.0) * (hash(floor((p.y - 4.0) / 15.0)) - 0.5) * 0.7));
    float left = 1.2 + wave(p.y / 3.0) * 2.6 - p.x;
    float right = p.x - (size.x - wave(p.y / 23.0 + 40.0) * 1.2);
    float top = wave(p.x / 31.0 + 9.0) * 1.6 - p.y;
    float bottom = p.y - (size.y - wave(p.x / 17.0 + 70.0) * 2.0);
    return max(max(max(left, right), max(top, bottom)), max(hole, slit));
}

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad;
    float one = max(fwidth(p.x), 0.001);
    float cover = clamp(0.5 - outside(p) / one, 0.0, 1.0);
    float shade = 0.22 * clamp(0.5 - outside(p - vec2(1.0, 2.0)) / 2.0, 0.0, 1.0) + 0.14 * clamp(0.5 - outside(p - vec2(3.0, 6.0)) / 9.0, 0.0, 1.0);
    vec3 card = mix(texture(source, fract(p / 480.0)).rgb, vec3(0.988, 0.975, 0.935), 0.45);
    card *= 1.0 + 0.035 * (smoothstep(-30.0, 0.0, p.x - size.x * 0.62) - smoothstep(0.0, 2.0, p.x - size.x * 0.62) - 0.5);
    float rule = abs(mod(p.y - first + pitch * 0.5, pitch) - pitch * 0.5);
    card = mix(card, vec3(0.42, 0.62, 0.80), 0.55 * clamp((1.0 - rule) / one + 0.3, 0.0, 1.0) * step(first - 1.0, p.y));
    card = mix(card, vec3(0.82, 0.36, 0.34), 0.6 * clamp((0.8 - abs(p.x - margin)) / one + 0.3, 0.0, 1.0));
    if (dark > 0.5) card *= vec3(0.86, 0.82, 0.75);
    fragColor = (vec4(0.16, 0.10, 0.05, 1.0) * shade * (1.0 - cover) + vec4(card, 1.0) * cover) * qt_Opacity;
}
