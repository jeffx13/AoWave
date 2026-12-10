#version 440

// a wide picture in the shape of one stroke that comes in from the left, bare at one spot
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D picture;
layout(binding = 2) uniform sampler2D mask;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float run;
    vec2 crop;
    vec2 from;
    vec4 spot;
};

void main() {
    vec2 q = qt_TexCoord0;
    float bare = clamp((length((q - spot.xy) / spot.zw) - 0.62) / 0.22, 0.0, 1.0);
    float come = clamp((run * 1.06 - q.x) * 40.0, 0.0, 1.0);
    fragColor = texture(picture, from + q * crop) * texture(mask, q).a * bare * come * qt_Opacity;
}
