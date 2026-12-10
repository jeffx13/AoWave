#version 440

// a short ribbon with a notch in its foot, its folds in light and shade
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 ink;
};

float outside(vec2 p, vec2 s) {
    float notch = s.y - (s.x * 0.5 - abs(p.x - s.x * 0.5)) * 0.95;
    return max(max(-p.x, p.x - s.x), max(-p.y, p.y - notch));
}

void main() {
    vec2 s = size - 6.0, p = qt_TexCoord0 * size - 3.0;
    float one = max(fwidth(p.x), 0.001), u = p.x / s.x;
    float cover = clamp(0.5 - outside(p, s) / one, 0.0, 1.0);
    float under = 0.3 * (1.0 - smoothstep(-1.4, 1.6, outside(p - vec2(0.0, 1.4), s)));
    float dim = 0.2 * clamp(1.0 - u / 0.3, 0.0, 1.0) + 0.13 * clamp((u - 0.7) / 0.3, 0.0, 1.0);
    fragColor = vec4(ink.rgb * (1.0 - dim) * cover, cover + under * (1.0 - cover)) * qt_Opacity;
}
