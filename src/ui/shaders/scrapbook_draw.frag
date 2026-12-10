#version 440

// a drawing as far as the pencil has come: from left to right in a hatching movement, in one ink
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;
    vec4 ink;
};

void main() {
    vec2 p = qt_TexCoord0;
    float when = p.x * 0.86 + (1.0 - p.y) * 0.1 + 0.025 * abs(fract(p.y * 9.0 + p.x * 3.0) - 0.5);
    float there = 1.0 - smoothstep(t - 0.02, t + 0.01, when);
    float a = texture(source, p).a * there * ink.a;
    fragColor = vec4(ink.rgb * a, a) * qt_Opacity;
}
