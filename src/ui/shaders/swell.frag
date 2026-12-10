#version 440

// painted waves side by side, with the water under them
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D swells;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float kind;
    float period;
    float phase;
    float crest;
    float fill;
    vec2 area;
    vec4 water;
    vec4 foam;
};

void main() {
    vec2 at = qt_TexCoord0 * area;
    // a row of the picture is 256 wide and 96 high
    float y = (at.y - crest) / (period * 0.375);
    vec2 ink = vec2(step(1.0, y), 0.0);
    if (y > 0.0 && y < 1.0)
        ink = texture(swells, vec2(fract(at.x / period - phase), (kind + clamp(y, 0.01, 0.99)) / 8.0)).rg;
    vec4 painted = water * ink.x * fill;
    fragColor = mix(painted, foam, ink.y * foam.a) * qt_Opacity;
}
