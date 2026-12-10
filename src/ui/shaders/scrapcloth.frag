#version 440

// the album's spine in book cloth: its weave as wide as the bar is, rounded by light and shade and
// sewn along its edge
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dim;
    // how long one stitch and its gap are
    float stitch;
    vec2 size;
    vec2 lap;
};

void main() {
    vec2 p = qt_TexCoord0 * size, q = p / lap;
    float u = qt_TexCoord0.x * 2.0 - 1.0, x = abs(mod(q.x, 2.0) - 1.0);
    vec3 c = textureGrad(source, vec2(1.0 - x, fract(q.y)), dFdx(p) / lap, dFdy(p) / lap).rgb;
    float glow = (u + 0.25) / 0.28;
    float light = 1.55 - 0.5 * u * u + 0.30 * exp(-glow * glow) - 0.75 * clamp(u - 0.7, 0.0, 1.0);
    c = min(c * light / 1.4, 1.0) * (p.x > size.x - 1.0 ? 0.67 : 1.0);
    float k = stitch / 18.0, one = max(fwidth(p.x), 0.001);
    vec2 s = vec2(p.x - (size.x - 6.0 * k), mod(p.y, stitch)) / k;
    float run = length(vec2(s.x, s.y - clamp(s.y, 2.8, 14.0))) * k;
    float holes = min(length(s - vec2(0.0, 2.5)), length(s - vec2(0.0, 15.0))) * k;
    c = mix(c, vec3(0.04, 0.06, 0.03), clamp(0.5 - (holes - 1.6 * k) / one, 0.0, 1.0));
    c *= 1.0 - 0.5 * clamp(0.5 - (run - 1.7 * k) / one, 0.0, 1.0);
    c = mix(c, vec3(0.886, 0.816, 0.651) * (0.86 + 0.14 * cos(s.x)), clamp(0.5 - (run - 0.95 * k) / one, 0.0, 1.0));
    fragColor = vec4(c * dim, 1.0) * qt_Opacity;
}
