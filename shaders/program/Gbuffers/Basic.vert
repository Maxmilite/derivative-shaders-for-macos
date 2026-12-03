
uniform vec2 taaOffset;
uniform vec2 renderUVScale;

flat out vec4 tint;
out vec2 lightmap;

#include "/Settings.glsl"

void main() {
	gl_Position = ftransform();

	#ifdef TAA_ENABLED
		gl_Position.xy += taaOffset * gl_Position.w;
	#endif
	#if RENDER_SCALE < 100
		gl_Position.xy = gl_Position.xy * renderUVScale - (1.0 - renderUVScale) * gl_Position.w;
	#endif

	tint = gl_Color;

	lightmap = clamp(gl_MultiTexCoord1.xy * (1.0 / 240.0), 0.0, 1.0);
}