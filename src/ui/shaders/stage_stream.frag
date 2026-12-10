#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

void main() { o = plate(stream(v), v); }
