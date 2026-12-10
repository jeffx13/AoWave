#version 440

// a strip of the page's paper, torn along its foot, and the shadow it throws on what goes under it
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float unit;
    float lap;
    vec2 size;
    vec4 shadow;
};

float hash(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    return fract(p * (p + p));
}
float noise(float x) {
    float i = floor(x), f = x - i;
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

float edge(float x) { return 46.5 + 5.0 * noise(x * 0.075) + 2.2 * noise(x * 0.21 + 40.0) + 0.9 * noise(x * 0.8 + 9.0); }

void main() {
    vec2 p = qt_TexCoord0 * size, q = p / unit;
    float e = edge(q.x), one = max(fwidth(q.y), 0.001);
    float cover = clamp(0.5 - (q.y - e) / one, 0.0, 1.0);
    vec3 c = textureGrad(source, fract(p / lap), dFdx(p) / lap, dFdy(p) / lap).rgb;
    c = mix(c, vec3(1.0), 0.35 * clamp((q.y - e + 1.3) / 1.3, 0.0, 1.0) * step(0.4, c.r));
    c *= 1.0 - 0.22 * clamp(1.0 - q.x / 24.0, 0.0, 1.0);
    float fall = 1.0 / (1.0 + exp(clamp((q.y - e - 2.0) * 1.1, -30.0, 30.0)));
    fragColor = mix(shadow * fall, vec4(c, 1.0), cover) * qt_Opacity;
}
