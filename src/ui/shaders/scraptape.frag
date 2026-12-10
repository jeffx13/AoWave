#version 440

// a strip of washi tape: its pattern as long as it is, its ends cut with a zigzag, a thin shadow under
// it
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    float dim;
    // body is the tape's opacity
    float body;
    float bite;
    float teeth;
    // 1 where it hangs upright, cut at its top alone
    float upright;
    float pale;
    vec2 size;
    vec2 from;
    // lap is one repeat of the pattern, along the strip and across
    vec2 lap;
};

float outside(vec2 p) {
    vec2 q = upright > 0.5 ? vec2(p.y, p.x) : p, s = upright > 0.5 ? size.yx : size;
    float zig = abs(fract(q.y / s.y * teeth) - 0.5) * 2.0 * bite;
    float ends = upright > 0.5 ? max(zig - q.x, q.x - s.x) : max(zig - q.x, q.x - s.x + bite - zig);
    return max(ends, max(-q.y, q.y - s.y));
}

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad, dx = dFdx(p), dy = dFdy(p);
    float one = max(fwidth(p.x) + fwidth(p.y), 0.001) * 0.5;
    float cover = clamp(0.5 - outside(p) / one, 0.0, 1.0);
    float under = (1.0 - smoothstep(-1.2, 1.4, outside(p - vec2(0.0, 1.0)))) * 0.26;
    vec2 q = upright > 0.5 ? vec2(p.y, size.x - p.x) : p, w = upright > 0.5 ? vec2(size.y, size.x) : size;
    vec2 gx = upright > 0.5 ? vec2(dx.y, -dx.x) : dx, gy = upright > 0.5 ? vec2(dy.y, -dy.x) : dy;
    vec3 c = textureGrad(source, vec2(fract((q.x + from.x) / lap.x), clamp((q.y + from.y) / lap.y, 0.002, 0.998)), gx / lap, gy / lap).rgb;
    float rim = min(q.y, w.y - q.y);
    c = mix(c, vec3(1.0), pale) * dim * (0.95 + 0.05 * clamp(rim * 0.7, 0.0, 1.0));
    float a = cover * body;
    fragColor = vec4(c * a + vec3(0.09, 0.06, 0.04) * under * (1.0 - a), a + under * (1.0 - a)) * qt_Opacity;
}
