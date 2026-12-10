#version 440

// water that runs out to nothing on its left, and on its right too where it has a tail
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float to;
    float tail;
};

void main() {
    float right = tail > 0.0 ? smoothstep(0.0, tail, 1.0 - qt_TexCoord0.x) : 1.0;
    fragColor = texture(source, qt_TexCoord0) * smoothstep(0.0, to, qt_TexCoord0.x) * right * qt_Opacity;
}
