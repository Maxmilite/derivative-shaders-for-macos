
layout(location = 0) out vec4 sceneOut;

/* DRAWBUFFERS:4 */

flat in vec4 tint;

#include "/lib/Head/Common.inc"

void main() {
	if (tint.a < 0.004) { discard; return; }
	sceneOut = vec4(SRGBtoLinear(tint.rgb), tint.a);
}
