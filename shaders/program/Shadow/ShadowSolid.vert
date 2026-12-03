
#include "/lib/Head/Common.inc"

#ifdef GI_ENABLED
	#include "/program/Shadow/Shadow.vert"
#else
	#include "/lib/Lighting/ShadowDistortion.glsl"

	void main() {
		// Safe backface culling for solid opaque cubes only (1 dot product, no normalize)
		float normalZ = dot(vec3(gl_NormalMatrix[0].z, gl_NormalMatrix[1].z, gl_NormalMatrix[2].z), gl_Normal);
		if (normalZ < -0.05) {
			gl_Position = vec4(-2.0, -2.0, -2.0, 1.0);
			return;
		}

		vec3 viewPos = transMAD(gl_ModelViewMatrix, gl_Vertex.xyz);
		gl_Position = vec4(DistortShadowSpace(projMAD(gl_ProjectionMatrix, viewPos)), 1.0);
	}
#endif
