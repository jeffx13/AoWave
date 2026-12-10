#version 440

// a leaf of the album turning about the gutter, its free edge lagging behind, with the spread it
// leaves on one side and the one it brings on the other
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D from;
layout(binding = 2) uniform sampler2D to;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 lying as it was, 1 turned over
    float t;
    // 1 the right leaf goes left, -1 the left one right
    float way;
};

vec4 sheet(sampler2D s, vec2 p) { return textureLod(s, vec2(way > 0.0 ? p.x : 1.0 - p.x, p.y), 0.0); }

void main() {
    vec2 p = qt_TexCoord0;
    if (way < 0.0) p.x = 1.0 - p.x;
    float turn = t * 3.14159265, lag = 1.25 * sin(turn);
    float dx = p.x - 0.5, step_ = 0.5 / 48.0;
    float x = 0.0, z = 0.0, best = -1.0, at = 0.0, face = 1.0, tilt = 0.0, reach = 0.0;
    for (int i = 0; i < 48; ++i) {
        float s = (float(i) + 0.5) * step_;
        float a = turn - lag * s;
        float nx = x + cos(a) * step_, nz = z + sin(a) * step_;
        float k = (dx - x) / (nx - x);
        if (k >= 0.0 && k <= 1.0) {
            float h = mix(z, nz, k);
            if (h >= best) {
                best = h;
                at = (float(i) + k) * step_;
                face = cos(a);
                tilt = sin(a);
            }
        }
        x = nx;
        z = nz;
    }
    reach = x;
    vec4 under = dx > 0.0 ? sheet(to, p) : sheet(from, p);
    float gap = dx > 0.0 ? dx - max(reach, 0.0) : min(reach, 0.0) - dx;
    under.rgb *= 1.0 - 0.34 * sin(turn) * exp(-max(gap, 0.0) * 14.0) - 0.16 * sin(turn) * exp(-abs(dx) * 30.0);
    if (best >= 0.0) {
        float y = 0.5 + (p.y - 0.5) / (1.0 + best * 0.22);
        if (y >= 0.0 && y <= 1.0) {
            vec4 leaf = face > 0.0 ? sheet(from, vec2(0.5 + at, y)) : sheet(to, vec2(0.5 - at, y));
            float light = 1.0 - 0.3 * tilt * (face > 0.0 ? 1.0 : 0.55) + 0.1 * tilt * exp(-pow((at - 0.34) * 9.0, 2.0));
            under = vec4(leaf.rgb * light, leaf.a) + under * (1.0 - leaf.a);
        }
    }
    fragColor = under * qt_Opacity;
}
