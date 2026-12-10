#version 440

// a cut-out that lives: a fish swims with its tail, a bird beats its wings
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 qt_TexCoord0;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float beat;
    float reach;
    float bird;
    vec2 body;
    vec2 area;
    vec4 tone;
};

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    vec4 at = qt_Vertex;
    vec2 p = qt_MultiTexCoord0;
    if (bird > 0.5) {
        float far = p.x - body.x, up = sin(beat) + 0.25 * sin(beat * 2.0);
        at.y -= pow(abs(far), 1.35) * up * reach * area.y;
        at.x -= far * (1.0 - cos(up * 0.55)) * 0.7 * area.x;
        at.y += sin(beat) * reach * 0.10 * area.y;
    } else {
        float tail = abs(p.x - body.x);
        at.y += sin(beat - tail * 4.2) * tail * tail * reach * area.y;
        at.x += (cos(beat - tail * 4.2) - 1.0) * tail * tail * reach * 0.10 * area.x * sign(body.x - p.x);
    }
    gl_Position = qt_Matrix * at;
}
