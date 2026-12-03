#version 410 compatibility

#define IS_OVERWORLD

#include "/lib/Head/Common.inc"

layout(location = 0) out vec3 sceneData;

#ifdef BLOOMY_FOG
	layout(location = 1) out float fogTransmittance;
	/* DRAWBUFFERS:46 */
#else
	/* DRAWBUFFERS:4 */
#endif

in vec2 screenCoord;

flat in vec3 directIlluminance;
flat in vec3 skyIlluminance;

#include "/lib/Head/Uniforms.inc"
#include "/lib/Atmosphere/Atmosphere.glsl"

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

#include "/lib/Post/DebugView.glsl"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 texel = ivec2(gl_FragCoord.xy);

	#if DEBUG_IN_COMPOSITE
		#ifdef BLOOMY_FOG
			fogTransmittance = 1.0;
		#endif
		#if DEBUG_VIEW == 25
			sceneData = vec3(1000.0); // format probe
			return;
		#endif
		sceneData = DebugViewSample(texel);
		return;
	#endif

	#if DEBUG_NORMAL != 0
		vec3 debugNormal = DecodeNormal(texelFetch(colortex3, texel, 0).xy);
	#endif

	vec4 gbuffer7 = texelFetch(colortex7, texel, 0);
	int materialIDT = int(gbuffer7.z * 255.0);
	TranslucentMask materialMaskT = CalculateMasksT(materialIDT);

	float depth = GetDepthFix(texel);
	vec3 viewPos = ScreenToViewSpace(vec3(screenCoord, depth));

	#if defined DISTANT_HORIZONS
		bool dhRange = depth >= 1.0;
		if (dhRange) {
			depth = GetDepthDH(texel);
			viewPos = ScreenToViewSpaceDH(vec3(screenCoord, depth));
		}
	#endif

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
			vec3 worldPos = mat3(gbufferModelViewInverse) * viewPos;
			vec3 worldDir = normalize(worldPos);
			worldPos += gbufferModelViewInverse[3].xyz;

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
				#if defined DISTANT_HORIZONS
					vec2 refractCoord;
					if (dhRange) refractCoord = CalculateRefractCoordDH(materialMaskT, normal, worldPos, viewPos, depthSoild, depth);
					else refractCoord = CalculateRefractCoord(materialMaskT, normal, worldPos, viewPos, depthSoild, depth);
				#else
					vec2 refractCoord = CalculateRefractCoord(materialMaskT, normal, worldPos, viewPos, depthSoild, depth);
				#endif
				ivec2 refractTexel = clamp(ivec2(refractCoord * screenSize), ivec2(0), maxTexel);
				sceneData = texelFetch(colortex4, refractTexel, 0).rgb;
			#endif

			if ((materialMaskT.water || materialMaskT.ice) && isEyeInWater == 0) {
				#if defined DISTANT_HORIZONS
					vec3 viewPosSoild = dhRange
						? ScreenToViewSpaceDH(vec3(refractCoord, GetDepthSoildDH(refractTexel)))
						: ScreenToViewSpace(vec3(refractCoord, GetDepthSoild(refractTexel)));
				#else
					vec3 viewPosSoild = ScreenToViewSpace(vec3(refractCoord, GetDepthSoild(refractTexel)));
				#endif
				float LdotV = dot(worldLightVector, worldDir);
				float skyLightmap = cube(gbuffer7.g);
				WaterFog(sceneData, materialMaskT, skyLightmap, LdotV, distance(viewPos, viewPosSoild));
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

			#ifndef MC_SPECULAR_MAP
			if (wetnessCustom > 1e-2) {
			#endif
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
			#ifndef MC_SPECULAR_MAP
			}
			#endif
		}
	} else {
		sceneData = texelFetch(colortex4, texel, 0).rgb;
	}

	float fogDist = length(viewPos);

	if (isEyeInWater == 1) UnderwaterFog(sceneData, materialMaskT, fogDist);
	if (isEyeInWater == 0 && depth < 1.0) {
		#if defined DISTANT_HORIZONS
			#define far float(dhRenderDistance)
		#endif

		#if defined LAND_ATMOSPHERIC_SCATTERING || defined BORDER_FOG
			vec3 worldPosFog = mat3(gbufferModelViewInverse) * viewPos;
			vec3 worldDirFog = normalize(worldPosFog);
			worldPosFog += gbufferModelViewInverse[3].xyz;
		#endif

		#ifdef LAND_ATMOSPHERIC_SCATTERING
			float airNumberDensity       = 2.5035422e25; // m^3
			float ozoneConcentrationPeak = 4e-6; // unitless
			float ozoneNumberDensity     = airNumberDensity * exp(-35e3 / 8e3) * (134.628 / 48.0) * ozoneConcentrationPeak;
			vec3  ozoneCrossSection      = vec3(4.51103766177301E-21, 3.2854797958699E-21, 1.96774621921165E-22) * 0.0001;

			vec3  rayleighColor = vec3(6.433377384678407e+24, 1.0873673940138444e+25, 2.4861429602679963e+25);
			float rayleighK     = 9.993284137187039e-31;

			vec3 atmosphere_coefficientRayleigh = rayleighK * rayleighColor;
			vec3 atmosphere_coefficientOzone    = ozoneCrossSection * ozoneNumberDensity;
			vec3 atmosphere_coefficientMie      = vec3(4e-6);

			vec3 baseAttenuationCoefficient = atmosphere_coefficientRayleigh + atmosphere_coefficientMie + atmosphere_coefficientOzone;
			mat2x3 atmosphere_coefficientsScattering = mat2x3(atmosphere_coefficientRayleigh, atmosphere_coefficientMie * 0.9);

			float dist = fogDist * eyeSkylightFix * 20.0;

			vec3 opticalDepth = baseAttenuationCoefficient * dist;

			vec3 transmittance   = exp(-opticalDepth);
			vec3 visibleFraction = min(oneMinus(transmittance) / opticalDepth, 1.0);

			float LdotV = dot(worldLightVector, worldDirFog);

			vec3 scattering = atmosphere_coefficientsScattering * vec2(RayleighPhase(LdotV), HenyeyGreensteinPhase(LdotV, mie_phase_g)) * directIlluminance;
			scattering += atmosphere_coefficientsScattering * vec2(0.25 * rPI) * skyIlluminance;
			scattering *= dist * visibleFraction;

			sceneData = sceneData * transmittance + scattering * 20.0 * oneMinus(wetness * 0.6);
		#elif !defined BORDER_FOG
			float density = eyeSkylightFix * 0.4 * (1.0 + wetness);
			float transmittance = expf(-fogDist / far * density);

			sceneData *= transmittance;
			sceneData += skyIlluminance * oneMinus(wetness * 0.8) * oneMinus(transmittance);
		#endif

		#ifdef BORDER_FOG
			// Bliss-style seamless horizon & chunk-border blend:
			// Reaches 1.0 one full chunk (~20 blocks) inside `far` so the outermost loaded ocean/terrain
			// chunks dissolve completely into the continuous horizon sky before the world cutoff.
			float horizDist = length(worldPosFog.xz);
			float safeFar = max(far, 32.0);
			float borderRatio = horizDist / safeFar;
			float edgeEnd = clamp(1.0 - 20.0 / safeFar, 0.78, 0.92);
			float edgeStart = clamp(edgeEnd - 0.28 * (5.0 / max(BORDER_FOG_FALLOFF, 0.5)), 0.35, edgeEnd - 0.10);
			float aerialHaze = smoothstep(0.42, edgeEnd, borderRatio) * 0.08;
			float borderEdge = smoothstep(edgeStart, edgeEnd, borderRatio);
			borderEdge = borderEdge * borderEdge * (3.0 - 2.0 * borderEdge);
			float density = saturate(max(aerialHaze, borderEdge)) * eyeSkylightFix;

			vec2 skyCoord = ProjectSky(worldDirFog);
			vec3 skyRadiance = texture(colortex13, skyCoord).rgb;
			// Match solar corona across the low ocean horizon at sunrise/sunset without bleeding through tall peaks
			if (borderEdge > 1e-3 && worldDirFog.y < 0.03 && dot(worldDirFog, worldSunVector) > 0.7) {
				vec3 sunTrans = texture(colortex14, skyCoord).rgb;
				if (maxOf(sunTrans) > 1e-4) {
					skyRadiance += RenderSun(worldDirFog, worldSunVector) * sunTrans * smoothstep(0.03, 0.0, worldDirFog.y);
				}
			}
			sceneData = mix(sceneData, skyRadiance, density);
		#endif
	}

	#if defined VOLUMETRIC_FOG || defined VOLUMETRIC_LIGHT || defined UW_VOLUMETRIC_LIGHT
		vec4 VFData = vec4(0.0, 0.0, 0.0, 1.0);
		#if defined VOLUMETRIC_FOG || defined VOLUMETRIC_LIGHT
			bool hasVF = isEyeInWater == 1 || eyeSkylightFix > 1e-5;
		#else
			bool hasVF = isEyeInWater == 1;
		#endif
		if (hasVF) {
			if (depth >= 1.0) {
				// Sky has no depth edges: 1-tap hardware bilinear replaces 4-tap depth-aware upscale
				VFData = texture(colortex8, screenCoord);
			} else {
				#if defined DISTANT_HORIZONS
					if (dhRange) VFData = SpatialUpscaleDH(colortex8, gl_FragCoord.xy, GetDepthLinearDH(depth));
					else VFData = SpatialUpscale(colortex8, gl_FragCoord.xy, GetDepthLinear(depth));
				#else
					VFData = SpatialUpscale(colortex8, gl_FragCoord.xy, GetDepthLinear(depth));
				#endif
			}
			sceneData *= VFData.a;
			sceneData += VFData.rgb;
		}

		#ifdef BLOOMY_FOG
			fogTransmittance = VFData.a;
			#if FOG_TYPE == 3
				fogTransmittance = fogTransmittance * 0.3 + 0.7;
			#endif
		#endif
	#elif defined BLOOMY_FOG
		fogTransmittance = 1.0;
	#endif

	CommonFog(sceneData, fogDist);

	#ifdef BLOOMY_FOG
		float fogDensity = wetness * eyeSkylightFix * 2e-3;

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
