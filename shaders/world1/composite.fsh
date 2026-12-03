#version 410 compatibility

#define IS_END

layout(location = 0) out vec4 fogData;

/* RENDERTARGETS: 8 */

uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
#ifdef GI_ENABLED
	uniform sampler2D shadowcolor1;
#endif

in vec2 screenCoord;

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"
#include "/lib/Atmosphere/Atmosphere.glsl"

//----// FUNCTIONS //-----------------------------------------------------------------------------//

#include "/lib/Head/Functions.inc"

#include "/lib/Atmosphere/VolumetricFogEnd.glsl"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 halfTexel = ivec2(gl_FragCoord.xy);
	ivec2 fullTexel = clamp(halfTexel * 2, ivec2(0), ivec2(screenSize) - 1);
	vec2 fullCoord = (vec2(fullTexel) + 0.5) * screenPixelSize;

	float depth = GetDepth(fullTexel);
	vec3 viewPos = ScreenToViewSpaceRaw(vec3(fullCoord, depth));

	vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos;
	vec3 worldDir = normalize(worldPos);

	fogData = vec4(0.0, 0.0, 0.0, 1.0);
	float dither = R1(frameCounter, texelFetch(noisetex, fullTexel & 255, 0).a);

	if (isEyeInWater == 0) fogData = CalculateVolumetricFog(worldPos, worldDir, dither);

	#ifdef UW_VOLUMETRIC_LIGHT
		if (isEyeInWater == 1) fogData.rgb = UnderwaterVolumetricLight(worldPos, worldDir, dither);
	#endif
}
