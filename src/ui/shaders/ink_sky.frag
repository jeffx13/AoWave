#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// painted skies: rain in brush strokes, snow as bare paper, the dark round a moon
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 px;
    float t;
    // 0 rain, 1 snow, 2 moon, 3 cloud, which at radius 0 lies along top and foot
    float kind;
    float much;
    float wind;
    vec2 moon;
    float radius;
    float night;
    vec4 ink;
    // the share of the height over which it thins away at the foot
    float foot;
};

float cloud(vec2 p) { return noise(p) * 0.5 + noise(p * 2.1 + 7.0) * 0.27 + noise(p * 4.3 + 3.0) * 0.15 + noise(p * 9.1) * 0.08; }

float drops(vec2 p, vec2 cell, float speed, float long_, float seed) {
    p.x -= p.y * wind;
    float col = floor(p.x / cell.x);
    float fall = p.y - t * speed * (0.85 + 0.3 * hash(vec2(col, seed))) + hash(vec2(col, seed + 3.0)) * 900.0;
    float row = floor(fall / cell.y);
    if (hash(vec2(col, row + seed * 11.0)) > much) return 0.0;
    float x = (p.x - col * cell.x) - cell.x * (0.2 + 0.6 * hash(vec2(row, col + seed)));
    float y = fract(fall / cell.y) * cell.y;
    float k = clamp(y / long_, 0.0, 1.0), thick = 0.35 + 1.1 * k * k;
    return step(y, long_) * smoothstep(thick + 0.6, thick - 0.6, abs(x)) * (0.25 + 0.75 * k);
}

float flakes(vec2 p, float cell, float speed, float size, float seed) {
    p.y -= t * speed;
    p.x += sin(t * 0.7 + p.y / 90.0 + seed) * 16.0 + t * wind * 90.0;
    vec2 i = floor(p / cell);
    if (hash(i + seed * 17.0) > much) return 0.0;
    vec2 at = (i + 0.2 + 0.6 * vec2(hash(i + 2.0 + seed), hash(i + 5.0 + seed))) * cell;
    vec2 d = p - at;
    float r = size * (0.55 + 0.45 * hash(i + 9.0)) * (1.0 + 0.3 * noise(d / 2.0 + i * 3.0));
    return smoothstep(r + 1.0, r - 1.4, length(d));
}

// for rain and snow moon.x is the width over which they come in from the left
float thinned() {
    float side = moon.x > 0.0 ? smoothstep(0.0, moon.x, qt_TexCoord0.x * px.x) : 1.0;
    return side * (foot > 0.0 ? smoothstep(1.0, 1.0 - foot, qt_TexCoord0.y) : 1.0);
}

void main() {
    vec2 p = qt_TexCoord0 * px;
    if (kind < 0.5) {
        float d = drops(p, vec2(23.0, 150.0), 760.0, 54.0, 1.0) * 0.75 + drops(p, vec2(37.0, 230.0), 980.0, 92.0, 2.0)
                  + drops(p, vec2(17.0, 110.0), 560.0, 28.0, 3.0) * 0.45;
        float wash = smoothstep(0.62, 0.0, qt_TexCoord0.y + (cloud(p / 230.0 + vec2(t * 0.09, 0.0)) - 0.5) * 0.7) * cloud(p / 110.0 + vec2(t * 0.2, 4.0)) * 0.85;
        float a = clamp(d * 0.72 + wash * (1.0 - night * 0.4), 0.0, 1.0) * ink.a;
        fragColor = vec4(ink.rgb * a, a) * qt_Opacity * thinned();
    } else if (kind < 1.5) {
        float wash = smoothstep(0.95, 0.05, qt_TexCoord0.y + (cloud(p / 260.0 + vec2(t * 0.03, 0.0)) - 0.5) * 0.6) * (0.30 + 0.34 * cloud(p / 90.0));
        float near = flakes(p, 74.0, 46.0, 5.4, 1.0), far = flakes(p, 38.0, 27.0, 2.8, 2.0);
        float flake = max(near, far * 0.85);
        float shade = max(flakes(p - vec2(1.0, 2.2), 74.0, 46.0, 5.4, 1.0), flakes(p - vec2(0.8, 1.4), 38.0, 27.0, 2.8, 2.0) * 0.85);
        float a = wash * ink.a * (1.0 - night * 0.55);
        vec3 c = ink.rgb * a;
        float edge = shade * (1.0 - flake) * 0.30;
        c = c * (1.0 - edge) + ink.rgb * edge;
        a = a * (1.0 - edge) + edge;
        c = c * (1.0 - flake) + vec3(0.98, 0.965, 0.94) * flake;
        a = a * (1.0 - flake) + flake;
        fragColor = vec4(c, a) * qt_Opacity * thinned();
    } else if (kind > 2.5) {
        vec2 q = vec2(p.x - t * 260.0 * wind, p.y) / 190.0;
        vec2 warp = vec2(cloud(q * 0.8 + 3.0), cloud(q * 0.8 + 17.0 + t * 0.12)) - 0.5;
        float n = cloud(q + warp * 2.2);
        vec2 u = qt_TexCoord0;
        float where_ = radius > 0.5 ? smoothstep(1.0, 0.15, length((u - 0.5) * 2.0)) : smoothstep(0.40, 0.02, min(u.y, 1.0 - u.y) + warp.y * 0.22);
        float a = clamp(smoothstep(0.34, 0.72, n) * 1.15 * where_ + smoothstep(0.55, 0.72, cloud(q * 3.1 + warp)) * where_ * 0.25, 0.0, 1.0) * much * ink.a;
        fragColor = vec4(ink.rgb * a, a) * qt_Opacity;
    } else {
        vec2 d = p - moon;
        float r = length(d), ragged = cloud(p / 46.0 + t * 0.03) - 0.5;
        float disc = smoothstep(radius + 1.3 + ragged * 2.4, radius - 1.3 + ragged * 2.4, r);
        vec2 warp = vec2(cloud(p / 150.0 + t * 0.05), cloud(p / 150.0 + 31.0 - t * 0.04)) - 0.5;
        float pooled = cloud((p + warp * 190.0) / 170.0), fine = cloud((p + warp * 90.0) / 42.0);
        float tide = smoothstep(0.045, 0.0, abs(pooled - 0.52)) * 0.05;
        float wisp = smoothstep(0.52, 0.80, cloud(vec2((p.x - t * 34.0) / 230.0, p.y / 40.0) + warp)) * smoothstep(radius * 2.6, radius * 0.4, abs(d.y - radius * 0.35));
        float deep = mix(0.96, 0.34, smoothstep(radius * 1.05, radius * 5.6, r + (pooled - 0.5) * radius * 5.0));
        float a = clamp(deep + (pooled - 0.5) * 0.55 + (fine - 0.5) * 0.20 + tide, 0.0, 0.97) * (1.0 - wisp * 0.5) * (1.0 - disc);
        vec3 c = ink.rgb * a;
        vec3 face = night > 0.5 ? vec3(0.93, 0.91, 0.84) : vec3(0.965, 0.945, 0.895);
        float sea = smoothstep(0.42, 0.72, cloud(d / (radius * 0.48) + 11.0)) * 0.17 + smoothstep(radius * 0.55, radius, r) * 0.08;
        face = mix(face, ink.rgb, clamp(sea + wisp * 0.55 + (noise(p / 2.0) - 0.5) * 0.05, 0.0, 1.0));
        c += face * disc;
        a += disc;
        fragColor = vec4(c, clamp(a, 0.0, 1.0)) * qt_Opacity;
    }
}
