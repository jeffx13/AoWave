#version 440

// a drawn line as a crayon leaves it: its edges fray and the paper shows through in places
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
};

float hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 off = vec2(noise(p * 0.45), noise(p * 0.45 + 40.0)) - 0.5;
    vec4 line = texture(source, qt_TexCoord0 + off * 2.6 / size);
    fragColor = line * mix(0.5, 1.0, smoothstep(0.15, 0.5, noise(p * 1.15 + 9.0))) * qt_Opacity;
}
