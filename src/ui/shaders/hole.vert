#version 440
layout(location = 0) in vec4 position;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

void main() { gl_Position = qt_Matrix * position; }
