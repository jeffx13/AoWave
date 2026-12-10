#version 440

// going back, the still is the page that the leaf comes down on
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D old;
layout(binding = 2) uniform sampler2D paper;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float back;
    float unit;
    vec2 size;
    // fold is its direction in xy and its distance along that in z
    vec3 fold;
};

float outside(vec2 p) { vec2 q = max(-p, p - size); return max(q.x, q.y); }
float span(float a, float b, float x) { return clamp((x - a) / (b - a), 0.0, 1.0); }

void main() {
    vec2 p = qt_TexCoord0 * size, n = fold.xy;
    // d is how far p lies past the fold, q the point of the sheet bent over onto p
    float d = dot(p, n) - fold.z, u = unit;
    vec2 q = p - 2.0 * d * n;
    float kept = clamp(0.5 - d, 0.0, 1.0);
    vec4 still = vec4(texture(old, qt_TexCoord0).rgb, 1.0);

    float x = d / u, dark = mix(mix(0.69, 0.31, span(0.0, 44.0, x)), 0.0, span(44.0, 150.0, x));
    vec4 cast_ = vec4(vec3(0.102, 0.063, 0.031) * dark, dark);
    vec4 below = back > 0.5 ? cast_ + still * (1.0 - cast_.a) : cast_;
    vec4 c = mix(below, back > 0.5 ? vec4(0.0) : still, kept);

    vec2 o = p - vec2(-5.0, 7.0) * u;
    float od = dot(o, n) - fold.z;
    float soft = 1.0 - smoothstep(-14.0 * u, 16.0 * u, max(outside(o - 2.0 * od * n), od));
    vec4 fall = vec4(vec3(0.102, 0.063, 0.031), 1.0) * 0.55 * soft * kept;
    c = fall + c * (1.0 - fall.a);

    float sheet = clamp(0.5 - outside(q), 0.0, 1.0) * kept;
    vec2 lap = vec2(720.0 * u);
    vec3 b = mix(textureGrad(paper, fract(q / lap), dFdx(q) / lap, dFdy(q) / lap).rgb, vec3(0.914, 0.871, 0.784), 0.4);
    if (back < 0.5) b = mix(b, texture(old, clamp(q / size, 0.0, 1.0)).rgb, 0.12);
    float y = -d / u;
    vec4 brown = vec4(0.227, 0.141, 0.047, 1.0), white = vec4(1.0);
    vec4 s = mix(brown * 0.6, brown * 0.25, span(0.0, 9.0, y));
    s = mix(s, white * 0.53, span(9.0, 30.0, y));
    s = mix(s, white * 0.2, span(30.0, 58.0, y));
    s = mix(s, brown * 0.18, span(58.0, 120.0, y));
    s = mix(s, brown * 0.07, span(120.0, 230.0, y));
    s = mix(s, vec4(0.0), span(230.0, 420.0, y));
    b = s.rgb + b * (1.0 - s.a);
    fragColor = mix(c, vec4(b, 1.0), sheet) * qt_Opacity;
}
