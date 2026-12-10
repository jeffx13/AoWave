#version 440

// one picture turning into another; what both have alike stays as it is
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D before;
layout(binding = 2) uniform sampler2D after;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float share;
};

void main() {
    fragColor = mix(texture(before, qt_TexCoord0), texture(after, qt_TexCoord0), share) * qt_Opacity;
}
