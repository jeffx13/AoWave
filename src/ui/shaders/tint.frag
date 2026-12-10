#version 440

// a picture's shape in one colour
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D shape;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ink;
};

void main() {
    fragColor = ink * texture(shape, qt_TexCoord0).a * qt_Opacity;
}
