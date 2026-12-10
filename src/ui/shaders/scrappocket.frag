#version 440

// brown paper with a dip in the middle of its upper edge, and the shadows it throws
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    float dip;
    vec2 size;
    vec2 lap;
    vec4 red;
    vec4 green;
    vec4 blue;
    vec4 nearby;
    vec4 distant;
};

float edge(float x) {
    float u = x / size.x;
    return dip * clamp(min((u - 0.34) / 0.06, (0.66 - u) / 0.06), 0.0, 1.0);
}
float outside(vec2 p) { return max(max(-p.x, p.x - size.x), max(edge(p.x) - p.y, p.y - size.y)); }

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad;
    float o = outside(p), one = max(fwidth(p.x) + fwidth(p.y), 0.001) * 0.5, cover = clamp(0.5 - o / one, 0.0, 1.0);
    vec4 c = vec4(textureGrad(source, fract(p / lap), dFdx(p) / lap, dFdy(p) / lap).rgb, 1.0);
    vec3 toned = clamp(vec3(dot(red, c), dot(green, c), dot(blue, c)), 0.0, 1.0);
    toned += 0.19 * clamp(1.0 - (p.y - edge(p.x)) / 6.0, 0.0, 1.0) * (1.0 - toned);
    vec4 under = nearby * (1.0 - smoothstep(-1.0, 2.0, outside(p - vec2(0.0, 1.0))));
    under += distant * (1.0 - smoothstep(-5.0, 7.0, outside(p - vec2(0.0, 4.0)))) * (1.0 - under.a);
    fragColor = mix(under, vec4(toned, 1.0), cover) * qt_Opacity;
}
