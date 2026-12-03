
#include "/lib/Head/Common.inc"

#ifdef GI_ENABLED
	#include "/program/Shadow/Shadow.vert"
#else
	out vec2 texcoord;

	#include "/lib/Lighting/ShadowDistortion.glsl"

	void main() {
		texcoord = mat2(gl_TextureMatrix[0]) * gl_MultiTexCoord0.xy + gl_TextureMatrix[0][3].xy;

		vec3 viewPos = transMAD(gl_ModelViewMatrix, gl_Vertex.xyz);
		gl_Position = vec4(DistortShadowSpace(projMAD(gl_ProjectionMatrix, viewPos)), 1.0);
	}
#endif
