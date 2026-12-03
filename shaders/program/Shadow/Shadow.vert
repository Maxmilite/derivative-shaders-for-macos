
#include "/lib/Head/Common.inc"

uniform vec3 cameraPosition;
uniform mat4 shadowModelViewInverse;

uniform int blockEntityId;

#ifndef MC_GL_VENDOR_INTEL
	#define attribute in
#endif

attribute vec4 mc_Entity;
attribute vec4 at_tangent;

out vec2 texcoord;
out vec3 tint;
#ifdef GI_ENABLED
	out vec2 lightmap;
#endif
out vec3 viewPos;
out vec3 minecraftPos;

flat out mat3 tbnMatrix;

flat out float isWater;

uniform mat4 shadowProjection;

#include "/lib/Lighting/ShadowDistortion.glsl"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	mat3 tbn = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0));
	if (blockEntityId == 10030) {
		gl_Position = vec4(-1.0);
		tbnMatrix = tbn;
		return;
	}

	tbn[2] = normalize(gl_NormalMatrix * gl_Normal);
	#ifdef SHADOW_BACKFACE_CULLING
		if (tbn[2].z < 0.0) {
			gl_Position = vec4(-1.0);
			tbnMatrix = tbn;
			return;
		}
	#endif

	tint = gl_Color.rgb;
	viewPos = transMAD(gl_ModelViewMatrix, gl_Vertex.xyz);

	isWater = 0.0;
	if (int(mc_Entity.x) == 10017) {
		tbn[0] = normalize(gl_NormalMatrix * at_tangent.xyz);
		tbn[1] = cross(tbn[0], tbn[2]) * sign(at_tangent.w);
		minecraftPos = transMAD(shadowModelViewInverse, viewPos) + cameraPosition;
		isWater = 1.0;
	} else {
		minecraftPos = vec3(0.0);
	}

	#ifdef GI_ENABLED
		lightmap = gl_MultiTexCoord1.xy * rcp(240.0);
	#endif
	texcoord = mat2(gl_TextureMatrix[0]) * gl_MultiTexCoord0.xy + gl_TextureMatrix[0][3].xy;

	gl_Position.xyz = DistortShadowSpace(projMAD(gl_ProjectionMatrix, viewPos));
	gl_Position.w = 1.0;
	tbnMatrix = tbn;
}
