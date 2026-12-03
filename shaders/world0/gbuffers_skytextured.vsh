#version 410 compatibility

uniform vec2 taaOffset;
uniform vec2 renderUVScale;

flat out vec3 tint;
out vec2 texcoord;

#include "/Settings.glsl"

void main() {
	gl_Position = ftransform();

#ifdef TAA_ENABLED
	gl_Position.xy += taaOffset * gl_Position.w;
#endif
	#if RENDER_SCALE < 100
		gl_Position.xy = gl_Position.xy * renderUVScale - (1.0 - renderUVScale) * gl_Position.w;
	#endif

	tint = gl_Color.rgb;
	
	texcoord = mat2(gl_TextureMatrix[0]) * gl_MultiTexCoord0.xy + gl_TextureMatrix[0][3].xy;
}