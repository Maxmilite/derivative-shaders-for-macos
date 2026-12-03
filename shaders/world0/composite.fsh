#version 410 compatibility

#define IS_OVERWORLD

layout(location = 0) out vec4 fogData;
layout(location = 1) out vec4 cloudHistoryForward;
layout(location = 2) out vec2 cloudMetaForward;

/* RENDERTARGETS: 8,1,12 */

uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
#ifdef GI_ENABLED
	uniform sampler2D shadowcolor1;
#endif

flat in vec3 directIlluminance;
flat in vec3 skyIlluminance;

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"
#include "/lib/Atmosphere/Atmosphere.glsl"

//----// FUNCTIONS //-----------------------------------------------------------------------------//

#include "/lib/Head/Functions.inc"

#include "/lib/Atmosphere/VolumetricFog.glsl"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 halfTexel = ivec2(gl_FragCoord.xy);

	// Forward half-res cloud history & metadata (alt -> main) to keep even flip parity (0 SwapPass)
	cloudHistoryForward = texelFetch(colortex1, halfTexel, 0);
	cloudMetaForward = texelFetch(colortex12, halfTexel, 0).xy;

	fogData = vec4(0.0, 0.0, 0.0, 1.0);

	#if defined VOLUMETRIC_FOG || defined VOLUMETRIC_LIGHT || defined UW_VOLUMETRIC_LIGHT
		#if !defined VOLUMETRIC_FOG && !defined VOLUMETRIC_LIGHT
			if (isEyeInWater != 1) return;
		#endif

		ivec2 fullTexel = clamp(halfTexel * 2, ivec2(0), ivec2(screenSize) - 1);
		vec2 fullCoord = (vec2(fullTexel) + 0.5) * screenPixelSize;
		float depth = GetDepth(fullTexel);

		vec3 viewPos = ScreenToViewSpaceRaw(vec3(fullCoord, depth));

		#if defined DISTANT_HORIZONS
			if (depth >= 1.0) viewPos = ScreenToViewSpaceRawDH(vec3(fullCoord, GetDepthDH(fullTexel)));
		#endif

		vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos;
		vec3 worldDir = normalize(worldPos);

		float dither = R1(frameCounter, texelFetch(noisetex, fullTexel & 255, 0).a);

		#if defined VOLUMETRIC_FOG || defined VOLUMETRIC_LIGHT
			if (isEyeInWater == 0) fogData = CalculateVolumetricFog(worldPos, worldDir, dither);
		#endif

		#ifdef UW_VOLUMETRIC_LIGHT
			if (isEyeInWater == 1) fogData.rgb = UnderwaterVolumetricLight(worldPos, worldDir, dither);
		#endif
	#endif
}
