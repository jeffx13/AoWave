#version 440

// the painting laid on a sheet bent in depth, head nearest and far coils behind
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 at;
// form is how near a point stands and how the light takes it
layout(location = 1) out vec2 form;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // anchor and place are the head, in the picture and on the screen
    vec2 anchor;
    vec2 place;
    float span;
    float aspect;
    float t;
    float yaw;
    float pitch;
    float rise;
    float reveal;
    float night;
    vec4 mist;
};

float lump(vec2 p, vec2 c, float r) {
    vec2 d = (p - c) * vec2(aspect, 1.0) / r;
    return exp(-dot(d, d));
}

float depth(vec2 p) {
    return 1.0 * lump(p, vec2(0.333, 0.27), 0.12) + 0.35 * lump(p, vec2(0.333, 0.33), 0.06)
         + 0.6 * lump(p, vec2(0.54, 0.64), 0.15) + 0.75 * lump(p, vec2(0.39, 0.61), 0.08)
         + 0.55 * lump(p, vec2(0.57, 0.36), 0.08) + 0.4 * lump(p, vec2(0.09, 0.19), 0.09)
         - 0.7 * lump(p, vec2(0.66, 0.18), 0.17) - 0.55 * lump(p, vec2(0.42, 0.05), 0.14)
         - 0.5 * lump(p, vec2(0.76, 0.80), 0.13);
}

void main() {
    vec2 p = qt_MultiTexCoord0;
    float z = depth(p);
    vec2 slope = vec2(depth(p + vec2(0.02, 0.0)) - depth(p - vec2(0.02, 0.0)), depth(p + vec2(0.0, 0.02)) - depth(p - vec2(0.0, 0.02)));
    vec2 q = (p - anchor) * vec2(aspect, 1.0);
    float loose = 1.0 - lump(p, anchor, 0.16);
    q += vec2(sin(p.y * 9.0 - t * 3.2), 0.7 * sin(p.x * 8.0 - t * 2.7)) * 0.014 * loose;
    // whiskers trail and swing, more toward their ends
    float out_ = smoothstep(0.07, 0.25, abs(p.x - anchor.x)) * (1.0 - smoothstep(0.5, 0.56, p.x));
    float row = (p.y - 0.305) / 0.035;
    q.y += sin(abs(p.x - anchor.x) * 24.0 - t * 7.0) * 0.035 * out_ * exp(-row * row);
    float near = z * rise;
    float x = q.x * cos(yaw) + near * sin(yaw), back = near * cos(yaw) - q.x * sin(yaw);
    float y = q.y * cos(pitch) - back * sin(pitch);
    back = back * cos(pitch) + q.y * sin(pitch);
    float grow = 2.2 / (2.2 - clamp(back, -1.4, 1.4));
    at = p;
    form = vec2(z, clamp(0.5 + dot(slope, vec2(0.9, 1.2)), 0.0, 1.0));
    gl_Position = qt_Matrix * vec4(place + vec2(x, y) * grow * span, 0.0, 1.0);
}
