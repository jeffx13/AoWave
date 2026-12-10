#version 440

// x is in page units from the book's left
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D front;
layout(binding = 2) uniform sampler2D back;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 lies on the right, 1 on the left
    float t;
    // area is the item, which reaches over and under the book, page the size of one page
    vec2 area;
    vec2 page;
};

const int N = 40;
const float PI = 3.14159265;
const float EYE = 2400.0;

float angle(float s) {
    float lift = sin(PI * t);
    return clamp(PI * t + lift * (1.15 * s * s - 0.42), 0.0, PI);
}

void main() {
    float over = (area.y - page.y) * 0.5;
    vec2 p = qt_TexCoord0 * area - vec2(0.0, over);
    float spine = page.x, mid = page.y * 0.5, step_ = page.x / float(N);
    float x = 0.0, z = 0.0, top = -1.0, shade = 1.0, reach = 0.0, height_ = 0.0;
    vec4 seen = vec4(0.0);
    float x0 = spine;
    for (int i = 0; i < N; ++i) {
        float a = angle((float(i) + 0.5) / float(N));
        float nx = x + cos(a) * step_, nz = z + sin(a) * step_;
        float k0 = EYE / (EYE - z), k1 = EYE / (EYE - nz);
        float s0 = spine + x * k0, s1 = spine + nx * k1;
        float lo = min(s0, s1), hi = max(s0, s1);
        if (p.x >= lo - 0.5 && p.x <= hi + 0.5) {
            float f = hi - lo < 0.001 ? 0.0 : clamp((p.x - s0) / (s1 - s0), 0.0, 1.0);
            float depth = mix(z, nz, f), k = EYE / (EYE - depth);
            float v = ((p.y - mid) / k + mid) / page.y;
            if (v >= 0.0 && v <= 1.0 && depth > top) {
                top = depth;
                float u = (float(i) + f) / float(N);
                bool faces = cos(a) >= 0.0;
                seen = faces ? texture(front, vec2(u, v)) : texture(back, vec2(1.0 - u, v));
                shade = 0.62 + 0.38 * abs(cos(a)) + 0.14 * pow(max(0.0, 1.0 - abs(a - (faces ? 1.05 : 2.1)) * 2.2), 2.0);
            }
        }
        x = nx;
        z = nz;
        if (nz > height_) height_ = nz;
        reach = x;
    }
    if (top >= 0.0) {
        fragColor = vec4(seen.rgb * min(shade, 1.08), 1.0) * qt_Opacity;
        return;
    }
    float shadow = 0.0;
    if (p.y >= 0.0 && p.y <= page.y) {
        float edge = spine + reach;
        float cast_ = edge + sign(reach + 0.001) * height_ * 0.22;
        float inside = smoothstep(cast_ + 26.0, cast_ - 26.0, p.x) * step(spine, p.x);
        if (reach < 0.0) inside = smoothstep(cast_ - 26.0, cast_ + 26.0, p.x) * step(p.x, spine);
        shadow = 0.34 * sin(PI * t) * inside;
    }
    fragColor = vec4(0.0, 0.0, 0.0, shadow) * qt_Opacity;
}
