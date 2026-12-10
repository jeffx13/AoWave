#version 440

// an instant print coming up out of grey-green: darks first, colours last
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float k;
    vec2 crop;
};

float hash(vec2 p) {
    uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 1103515245u);
    return float((q.x ^ q.y) * 1597334673u) / 4294967295.0;
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void main() {
    vec2 uv = (qt_TexCoord0 - 0.5) * crop + 0.5;
    vec3 c = texture(source, uv).rgb;
    float lum = dot(c, vec3(0.299, 0.587, 0.114));
    float patchy = noise(qt_TexCoord0 * vec2(6.0, 4.0)) * 0.6 + noise(qt_TexCoord0 * vec2(17.0, 12.0)) * 0.4;
    float late = patchy * 0.18 + (1.0 - qt_TexCoord0.y) * 0.08;
    float shape = smoothstep(late + 0.04 + lum * 0.3, late + 0.34 + lum * 0.3, k);
    float colour = smoothstep(late + 0.4, late + 0.74, k);
    vec3 veil = vec3(0.50, 0.57, 0.50) + (patchy - 0.5) * 0.05;
    vec3 grey = mix(vec3(0.17, 0.24, 0.21), vec3(0.86, 0.88, 0.80), lum);
    vec3 faded = c * 0.9 + vec3(0.045, 0.05, 0.035);
    vec3 done = mix(faded, c, smoothstep(0.85, 1.0, k));
    vec3 all = mix(mix(veil, grey, shape), done, colour);
    vec2 edge = min(qt_TexCoord0, 1.0 - qt_TexCoord0);
    all *= 1.0 - 0.16 * (1.0 - smoothstep(0.0, 0.11, min(edge.x * 1.4, edge.y)));
    fragColor = vec4(all, 1.0) * qt_Opacity;
}
