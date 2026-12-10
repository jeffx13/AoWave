#version 440

// a piece of the painted town, and by night the moon on it and its own lamps
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D art;
// in lamps, red is what they light, green each lamp's own beat, blue what shines
layout(binding = 2) uniform sampler2D lamps;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float night;
    float t;
};

void main() {
    vec3 c = texture(art, qt_TexCoord0).rgb;
    if (night > 0.5) {
        float grey = dot(c, vec3(0.3, 0.59, 0.11));
        vec3 moon = vec3(grey * 0.19 + c.r * 0.10, grey * 0.27 + c.g * 0.12, grey * 0.44 + c.b * 0.20) * (0.62 + 0.78 * grey);
        vec3 l = texture(lamps, qt_TexCoord0).rgb;
        float flicker = 1.0 + 0.07 * sin(t * 5.1 + l.g * 40.0) + 0.05 * sin(t * 11.3 + l.g * 97.0);
        vec3 lit = moon + c * vec3(1.04, 0.62, 0.26) * l.r * flicker * 1.05 + vec3(0.07, 0.035, 0.0) * l.r;
        vec3 shining = vec3(1.0, 0.72, 0.34) * (0.55 + 0.6 * grey) * flicker;
        c = mix(lit, shining, clamp(l.b * 1.1, 0.0, 1.0));
    }
    fragColor = vec4(min(c, vec3(1.0)), 1.0) * qt_Opacity;
}
