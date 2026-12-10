#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// painted ink: thin where the brush ran dry, black where it rested
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D wet;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 px;
    // melt 0 is whole, 1 all run off into what it becomes, at heart
    float melt;
    vec2 heart;
    vec4 ink;
};

void main() {
    vec2 p = qt_TexCoord0 * px, uv = qt_TexCoord0, one = 1.0 / px;
    if (melt > 0.0) {
        vec2 swirl = vec2(noise(p / 34.0 + melt * 3.0), noise(p / 34.0 + 19.0 - melt * 3.0)) - 0.5;
        uv += ((uv - heart) * melt * melt * 0.9 + swirl * melt * 90.0 * one);
    }
    float d = texture(wet, uv).r;
    float low = min(min(texture(wet, uv + vec2(2.5, 0.0) * one).r, texture(wet, uv - vec2(2.5, 0.0) * one).r),
                    min(texture(wet, uv + vec2(0.0, 2.5) * one).r, texture(wet, uv - vec2(0.0, 2.5) * one).r));
    float rim = smoothstep(0.5, 0.0, low) * smoothstep(0.35, 0.8, d);
    float grain = noise(p / 2.3) * 0.5 + noise(p / 9.0) * 0.5;
    float tone = 0.74 + 0.20 * noise(p / 31.0) + 0.10 * noise(p / 8.0);
    float a = smoothstep(0.02, 0.95, d) * min(1.0, tone + 0.16 * rim + 0.30 * smoothstep(0.95, 1.45, d));
    a *= mix(0.80 + 0.40 * grain, 1.0, smoothstep(0.4, 1.0, d));
    a = clamp(a, 0.0, 1.0);
    if (melt > 0.0) a *= smoothstep(melt * 1.2 - 0.2, melt * 1.2 + 0.05, noise(p / 17.0) * 0.6 + noise(p / 5.0) * 0.4);
    fragColor = vec4(ink.rgb, 1.0) * a * ink.a * qt_Opacity;
}
