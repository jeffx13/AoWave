#version 440

// the slots of a punch card, those of what is done punched out
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float step_;
    float done;
    // busy is the one slot that runs along while there is nothing to count, -1 for none
    float busy;
    vec2 size;
    vec4 line;
    vec4 hole;
    vec4 shade;
    vec4 shine;
};

float box(vec2 p, vec2 half_) { vec2 q = abs(p) - half_; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0); }

void main() {
    vec2 p = qt_TexCoord0 * size;
    float n = floor(size.x / step_), i = floor(p.x / step_), k = step_ / 10.0;
    if (i >= n) { fragColor = vec4(0.0); return; }
    vec2 q = vec2(p.x - (i + 0.5) * step_, p.y - size.y * 0.5) / k;
    float high = size.y / k * 0.5, one = max(fwidth(p.x), 0.001) / k;
    bool out_ = busy >= 0.0 ? i == floor(busy * n) : i < done;
    vec4 c;
    if (out_) {
        float v = clamp((q.y + high - 1.9) / (2.0 * high - 3.8), 0.0, 1.0);
        c = mix(hole, vec4(shade.rgb, 1.0), shade.a * clamp(1.0 - v / 0.38, 0.0, 1.0));
        c = mix(c, vec4(shine.rgb, 1.0), shine.a * clamp((v - 0.92) / 0.08, 0.0, 1.0));
        c *= clamp(0.5 - box(q, vec2(3.1, high - 1.9)) / one, 0.0, 1.0);
    } else {
        c = line * clamp(0.5 - (abs(box(q, vec2(2.5, high - 2.5))) - 0.6) / one, 0.0, 1.0);
    }
    fragColor = c * qt_Opacity;
}
