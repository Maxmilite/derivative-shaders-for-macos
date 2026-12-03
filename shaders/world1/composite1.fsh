#version 410 compatibility

#include "/lib/Head/Common.inc"

layout(location = 0) out vec3 sceneData;

#ifdef BLOOMY_FOG
	layout(location = 1) out float fogTransmittance;
	/* DRAWBUFFERS:46 */
#else
	/* DRAWBUFFERS:4 */
#endif

in vec2 screenCoord;

#include "/lib/Head/Uniforms.inc"

//----// STRUCTS //-------------------------------------------------------------------------------//

#include "/lib/Head/Mask.inc"
#include "/lib/Head/Material.inc"

//----// FUNCTIONS //-----------------------------------------------------------------------------//

#include "/lib/Head/Functions.inc"

#include "/lib/Surface/Refraction.glsl"
#if !defined SPECULAR_MAP && !defined MOTION_BLUR
	#include "/lib/Surface/BRDF.glsl"
#endif

#include "/lib/Surface/ReflectionFilter.glsl"

#include "/lib/Atmosphere/Fogs.glsl"

#include "/lib/Water/WaterFog.glsl"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 texel = ivec2(gl_FragCoord.xy);

	#if DEBUG_NORMAL != 0
		vec3 debugNormal = DecodeNormal(texelFetch(colortex3, texel, 0).xy);
	#endif

	int materialIDT = int(texelFetch(colortex7, texel, 0).z * 255.0);
	TranslucentMask materialMaskT = CalculateMasksT(materialIDT);

	float depth = GetDepthFix(texel);
	vec3 viewPos = ScreenToViewSpace(vec3(screenCoord, depth));

	if (depth < 1.0) {
		if (materialMaskT.translucent) {
			vec4 gbuffer3 = texelFetch(colortex3, texel, 0);
			#ifdef COMPACT_GBUFFER3
				vec4 albedoT = texelFetch(colortex6, texel, 0);
			#else
				vec4 albedoT = vec4(UnpackUnorm2x8(gbuffer3.z), UnpackUnorm2x8(gbuffer3.w));
			#endif
			vec3 normal = DecodeNormal(gbuffer3.xy);
			float depthSoild = GetDepthSoild(texel);

			vec3 viewDir = normalize(viewPos);
			vec3 worldPos = transMAD(gbufferModelViewInverse, viewPos);
			vec3 worldDir = mat3(gbufferModelViewInverse) * viewDir;

			ivec2 maxTexel = ivec2(screenSize) - 1;
			#ifdef RAYTRACED_REFRACTION
				#ifdef REFRACTIVE_DISPERSION
					vec2 refractCoord  = CalculateRefractCoord(materialMaskT, normal, viewDir, viewPos, depth, 1.5);
					vec2 refractCoordR = CalculateRefractCoord(materialMaskT, normal, viewDir, viewPos, depth, 1.45);
					vec2 refractCoordB = CalculateRefractCoord(materialMaskT, normal, viewDir, viewPos, depth, 1.55);
					ivec2 refractTexel  = clamp(ivec2(refractCoord  * screenSize), ivec2(0), maxTexel);
					ivec2 refractTexelR = clamp(ivec2(refractCoordR * screenSize), ivec2(0), maxTexel);
					ivec2 refractTexelB = clamp(ivec2(refractCoordB * screenSize), ivec2(0), maxTexel);

					sceneData.g = texelFetch(colortex4, refractTexel, 0).g;
					sceneData.r = texelFetch(colortex4, refractTexelR, 0).r;
					sceneData.b = texelFetch(colortex4, refractTexelB, 0).b;
				#else
					vec2 refractCoord = CalculateRefractCoord(materialMaskT, normal, viewDir, viewPos, depth, 1.5);
					ivec2 refractTexel = clamp(ivec2(refractCoord * screenSize), ivec2(0), maxTexel);
					sceneData = texelFetch(colortex4, refractTexel, 0).rgb;
				#endif
			#else
				vec2 refractCoord = CalculateRefractCoord(materialMaskT, normal, worldPos, viewPos, depthSoild, depth);
				ivec2 refractTexel = clamp(ivec2(refractCoord * screenSize), ivec2(0), maxTexel);
				sceneData = texelFetch(colortex4, refractTexel, 0).rgb;
			#endif

			if ((materialMaskT.water || materialMaskT.ice) && isEyeInWater == 0) {
				vec3 viewPosSoild = ScreenToViewSpace(vec3(refractCoord, GetDepthSoild(refractTexel)));
				float LdotV = dot(worldLightVector, worldDir);
				WaterFog(sceneData, materialMaskT, 1.0, LdotV, distance(viewPos, viewPosSoild));
			}

			if (materialMaskT.stainedGlass) TransparentAbsorption(sceneData, albedoT);
			if (materialMaskT.ice) sceneData *= sqr(albedoT.rgb);

			vec4 reflectionData = texelFetch(colortex2, texel, 0);
			#if !defined SPECULAR_MAP && !defined MOTION_BLUR
				float reflNdotV = max(1e-6, dot(normal, -viewDir));
				float reflSpec = (isEyeInWater == 1)
					? FresnelDielectricN(reflNdotV, 1.0 / WATER_REFRACT_IOR)
					: FresnelDielectricN(reflNdotV, materialMaskT.water ? WATER_REFRACT_IOR : GLASS_REFRACT_IOR);
				sceneData = sceneData * oneMinus(reflSpec) + reflectionData.rgb;
			#else
				sceneData = sceneData * reflectionData.a + reflectionData.rgb;
			#endif
		} else {
			sceneData = texelFetch(colortex4, texel, 0).rgb;

			#ifdef MC_SPECULAR_MAP
			if (depth >= GetDepthSoild(texel) - 1e-6) {
			Material material = GetMaterialData(texelFetch(colortex0, texel, 0).xy);
			if (material.hasReflections) {
				vec4 reflectionData = texelFetch(colortex2, texel, 0);
				#ifdef REFLECTION_FILTER
					if (material.isRough) {
						vec3 normal = DecodeNormal(texelFetch(colortex3, texel, 0).xy);
						vec3 viewDir = normalize(viewPos);
						reflectionData.rgb = ReflectionFilter(texel, reflectionData, material.roughness, normal, viewDir, 1.0, RandNext2F() - 0.5).rgb;
					}
				#endif
				if (material.isMetal > 1e-4) {
					vec3 albedo = SRGBtoLinear(texelFetch(colortex6, texel, 0).rgb);
					sceneData += reflectionData.rgb * mix(vec3(1.0), albedo, material.isMetal);
				} else {
					sceneData += reflectionData.rgb;
				}
			}
			}
			#endif
		}
	} else {
		sceneData = texelFetch(colortex4, texel, 0).rgb;
	}

	float fogDist = length(viewPos);

	if (isEyeInWater == 1) UnderwaterFog(sceneData, materialMaskT, fogDist);

	vec4 VFData = (depth >= 1.0) ? texture(colortex8, screenCoord) : SpatialUpscale(colortex8, gl_FragCoord.xy, GetDepthLinear(depth));

	sceneData *= VFData.a;
	sceneData += VFData.rgb;

	CommonFog(sceneData, fogDist);

	#ifdef BLOOMY_FOG
		fogTransmittance = saturate(VFData.a * 0.5 + 0.5);

		float fogDensity = 4e-3;

		if (isEyeInWater == 1) fogDensity = 0.06 * WATER_FOG_DENSITY;
		if (isEyeInWater > 1) fogDensity = 1.0;

		fogTransmittance = min(expf(-fogDensity * fogDist), fogTransmittance);
	#endif

	#if DEBUG_NORMAL == 0
		sceneData = clamp16F(sceneData);
	#elif DEBUG_NORMAL == 1
		sceneData = debugNormal;
	#else
		sceneData = mat3(gbufferModelViewInverse) * debugNormal;
	#endif
}
