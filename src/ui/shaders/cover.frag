#version 440

// a picture cropped to its frame, with round corners
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    vec2 frame;
    vec2 crop;
};

void main() {
    vec2 corner = (abs(qt_TexCoord0 - 0.5) - 0.5) * frame + radius;
    float outside = length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - radius;
    float cover = clamp(0.5 - outside / max(fwidth(outside), 0.0001), 0.0, 1.0);
    fragColor = texture(source, (qt_TexCoord0 - 0.5) * crop + 0.5) * cover * qt_Opacity;
}
