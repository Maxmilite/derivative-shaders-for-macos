#version 410 compatibility

#include "/Settings.glsl"

uniform float wetnessCustom;

void main() {
	#ifndef MC_SPECULAR_MAP
		if (wetnessCustom <= 1e-2) {
			gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
			return;
		}
	#endif
	gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
}
