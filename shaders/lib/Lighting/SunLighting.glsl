
#include "/lib/Surface/BRDF.glsl"

#define PCF_SAMPLES 6 // [4 6 8 10 12 14 16 18 20 22 24 26 28 30 32 48 64]

const float shadowDistanceRenderMul = 1.0; // [-1.0 1.0]

const int shadowMapResolution = 1024;  // Shadowmap resolution [1024 1536 2048 4096 8192 16384 32768]
const float	shadowDistance	  = 80.0; // [64.0 80.0 96.0 112.0 128.0 160.0 192.0 224.0 256.0 320.0 384.0 512.0 768.0 1024.0 2048.0 4096.0 8192.0 16384.0 32768.0 65536.0]

const float realShadowMapRes = shadowMapResolution * MC_SHADOW_QUALITY;


//------------------------------------------------------------------------------------------------//

#include "ShadowDistortion.glsl"

vec3 WorldPosToShadowProjPosBias(in vec3 worldOffsetPos, out float distortFactor) {
	vec3 shadowClipPos = transMAD(shadowModelView, worldOffsetPos);
	shadowClipPos = projMAD(shadowProjection, shadowClipPos);

	distortFactor = DistortionFactor(shadowClipPos.xy);
	return DistortShadowSpace(shadowClipPos, distortFactor) * 0.5 + 0.5;
}

//------------------------------------------------------------------------------------------------//

// Returns vec2(penumbraRadius, sssDepth).
// Outputs blockerCount (0 = cleanly unoccluded -> skip PCF),
// deepBlockerCount (>= 6.5 = deeply occluded in solid umbra -> skip PCF without acne flicker),
// and hasColoredBlocker (false = no translucent blocker in disk -> skip shadowtex0 in PCF).
vec2 BlockerSearch(in vec3 shadowProjPos, in float dither, out float blockerCount, out float deepBlockerCount, out bool hasColoredBlocker) {
	float searchDepth = 0.0;
	float sumWeight = 0.0;
	float deepWeight = 0.0;
	float sssDepth = 0.0;
	hasColoredBlocker = false;

	ivec2 hi = ivec2(realShadowMapRes) - 1;
	float searchRadius = 2.0 * shadowProjection[0].x;
	float zBias = shadowProjPos.z - 1.5e-4;
	float zDeep = shadowProjPos.z - 1.5e-3;

	// Center check catches thin blockers & prevents grazing acne from triggering unoccluded skip
	ivec2 centerTexel = clamp(ivec2(shadowProjPos.xy * realShadowMapRes), ivec2(0), hi);
	float centerDepth0 = texelFetch(shadowtex0, centerTexel, 0).x;
	float centerNear = step(centerDepth0, shadowProjPos.z + 1.5e-4);
	float centerDeep = step(centerDepth0, zDeep);
	#ifdef COLORED_SHADOWS
		if (centerNear > 0.5) {
			float centerDepth1 = texelFetch(shadowtex1, centerTexel, 0).x;
			if (centerDepth1 > centerDepth0 + 1e-5) hasColoredBlocker = true;
		}
	#endif

	const mat2 rot60 = mat2(0.5, -0.8660254, 0.8660254, 0.5);
	vec2 rot = cossin(dither * TAU) * searchRadius;
	for (uint i = 0u; i < 6u; ++i, rot = rot60 * rot) {
		float fi = float(i) + dither;
		vec2 sampleCoord = shadowProjPos.xy + rot * sqrt(fi * (1.0 / 6.0));
		ivec2 st = clamp(ivec2(sampleCoord * realShadowMapRes), ivec2(0), hi);

		float depthSample = texelFetch(shadowtex0, st, 0).x;
		float weight = step(depthSample, zBias);

		#ifdef COLORED_SHADOWS
			if (weight > 0.5 && !hasColoredBlocker) {
				float depth1 = texelFetch(shadowtex1, st, 0).x;
				if (depth1 > depthSample + 1e-5) hasColoredBlocker = true;
			}
		#endif

		sssDepth += max0(shadowProjPos.z - depthSample);
		searchDepth += depthSample * weight;
		sumWeight += weight;
		deepWeight += step(depthSample, zDeep);
	}

	blockerCount = sumWeight + centerNear;
	deepBlockerCount = deepWeight + centerDeep;
	sssDepth *= (8.0 / 6.0);

	if (sumWeight < 0.5) {
		// No blockers found: avoid 0/0 = NaN -> min(NaN, 1.0) = 1.0 max-radius bug!
		return vec2(0.0, sssDepth * shadowProjectionInverse[2].z);
	}

	searchDepth /= sumWeight;
	searchDepth = clamp(2.0 * (shadowProjPos.z - searchDepth) / max(searchDepth, 1e-6), 0.0, 1.0);

	return vec2(searchDepth * shadowProjection[0].x, sssDepth * shadowProjectionInverse[2].z);
}

// macOS GL 4.1: Hardware sampler2DShadow compare always returns 0 on Apple GL-on-Metal.
// Using single-instruction textureGather (4 texels in 1 op) with shadowHardwareFiltering1=false
// gives mathematically identical 2x2 bilinear PCF at 4x fewer texture instructions.
float ShadowBilinear(sampler2D shadowSampler, vec2 coord, float z) {
	vec2 tc = coord * realShadowMapRes - 0.5;
	vec2 f = fract(tc);
	vec2 gatherCoord = clamp((floor(tc) + 1.0) * (1.0 / realShadowMapRes), vec2(0.5 / realShadowMapRes), vec2(1.0 - 0.5 / realShadowMapRes));
	vec4 d = step(vec4(z), textureGather(shadowSampler, gatherCoord));
	// GL 4.1 textureGather layout: w=(0,0), z=(1,0), x=(0,1), y=(1,1)
	return mix(mix(d.w, d.z, f.x), mix(d.x, d.y, f.x), f.y);
}
float ShadowBilinear1(vec2 coord, float z) { return ShadowBilinear(shadowtex1, coord, z); }
#ifdef COLORED_SHADOWS
float ShadowBilinear0(vec2 coord, float z) { return ShadowBilinear(shadowtex0, coord, z); }
#endif

vec3 PercentageCloserFilter(in vec3 shadowProjPos, in float dither, in float penumbraScale, in bool checkColored) {
	shadowProjPos.z -= 1e-4 - dither * 5e-5;

	float rSteps = 1.0 / float(PCF_SAMPLES);

	vec3 result = vec3(0.0);

	vec2 rot = cossin(dither * TAU) * penumbraScale;
	vec2 angleStep = cossin(TAU * 0.125);
	mat2 rotStep = mat2(angleStep, -angleStep.y, angleStep.x);
	ivec2 hi = ivec2(realShadowMapRes) - 1;

	#ifdef COLORED_SHADOWS
	if (checkColored) {
		for (uint i = 0u; i < PCF_SAMPLES; ++i, rot *= rotStep) {
			float fi = float(i) + dither;
			vec2 sampleCoord = shadowProjPos.xy + rot * sqrt(fi * rSteps);

			float sampleDepth1 = ShadowBilinear1(sampleCoord, shadowProjPos.z);
			if (sampleDepth1 > 1e-4) {
				float sampleDepth0 = ShadowBilinear0(sampleCoord, shadowProjPos.z);
				if (sampleDepth0 != sampleDepth1) {
					ivec2 sampleTexel = clamp(ivec2(sampleCoord * realShadowMapRes), ivec2(0), hi);
					result += pow4(texelFetch(shadowcolor0, sampleTexel, 0).rgb) * sampleDepth1;
				} else {
					result += sampleDepth1;
				}
			}
		}
		return result * rSteps;
	}
	#endif

	float scalarResult = 0.0;
	for (uint i = 0u; i < PCF_SAMPLES; ++i, rot *= rotStep) {
		float fi = float(i) + dither;
		vec2 sampleCoord = shadowProjPos.xy + rot * sqrt(fi * rSteps);
		scalarResult += ShadowBilinear1(sampleCoord, shadowProjPos.z);
	}
	return vec3(scalarResult * rSteps);
}

//------------------------------------------------------------------------------------------------//

float ScreenSpaceShadow(in vec3 viewPos, in vec3 rayPos, in vec3 lightVector, in float dither, in float sssAmount) {
	vec3 position = ViewToScreenSpace(lightVector * abs(viewPos.z) * 0.1 + viewPos);
	vec3 screenDir = normalize(position - rayPos);

	float absorption = (sssAmount > 1e-4) ? pow(sssAmount, sqrt(length(viewPos)) * 0.5) : 0.0;

	screenDir.xy *= screenSize;
	rayPos.xy *= screenSize;

	vec3 rayStep = screenDir * max(0.01, 0.05 - sssAmount * 0.05) * gbufferProjection[1][1] * rcp(8.0);
	rayPos += rayStep * (1.25 - sssAmount * 0.5 + dither);

	float zTolerance = 0.025;
	float shadow = 1.0;
	float nearFar = near * far;
	float nearMinusFar = near - far;

	for (uint i = 0u; i < 8u; ++i, rayPos += rayStep) {
		if (clamp(rayPos.xy, vec2(0.0), screenSize) != rayPos.xy) break;
		if (rayPos.z >= 1.0) break;

		float depth = texelFetch(depthtex0, ivec2(rayPos.xy), 0).x;

		if (depth < rayPos.z) {
			float linearSample = nearFar / (depth * nearMinusFar + far);
			float currentDepth = nearFar / (rayPos.z * nearMinusFar + far);
			float dz = currentDepth - linearSample;

			// Minimum front-offset prevents grazing vertical faces from self-shadowing across frames
			if (dz > 0.015 * (1.0 + currentDepth * 0.04) && dz / currentDepth < zTolerance) {
				if (absorption < 1e-2) return 0.0;
				shadow *= absorption;
				if (shadow < 1e-2) return shadow;
			}
		}
	}

	return shadow;
}

#if defined DISTANT_HORIZONS
	float ScreenSpaceShadowDH(in vec3 viewPos, in vec3 rayPos, in vec3 lightVector, in float dither, in float sssAmount) {
		vec3 position = ViewToScreenSpaceDH(lightVector * abs(viewPos.z) * 0.1 + viewPos);
		vec3 screenDir = normalize(position - rayPos);

		float absorption = (sssAmount > 1e-4) ? pow(sssAmount, sqrt(length(viewPos)) * 0.5) : 0.0;

		screenDir.xy *= screenSize;
		rayPos.xy *= screenSize;

		vec3 rayStep = screenDir * max(0.01, 0.05 - sssAmount * 0.05) * dhProjection[1][1] * rcp(12.0);
		rayPos += rayStep * (1.0 - sssAmount + dither);

		float zTolerance = 0.025;
		float shadow = 1.0;

		for (uint i = 0u; i < 12u; ++i, rayPos += rayStep) {
			if (clamp(rayPos.xy, vec2(0.0), screenSize) != rayPos.xy) break;

			float depth = texelFetch(dhDepthTex0, ivec2(rayPos.xy), 0).x;

			if (depth < rayPos.z) {
				float linearSample = GetDepthLinearDH(depth);
				float currentDepth = GetDepthLinearDH(rayPos.z);

				if (abs(linearSample - currentDepth) / currentDepth < zTolerance) {
					if (absorption < 1e-2) return 0.0;
					shadow *= absorption;
					if (shadow < 1e-2) return shadow;
				}
			}
		}

		return shadow;
	}
#endif

float CalculateFakeBouncedLight(in vec3 normal) {
	normal.y = -normal.y;
	vec3 bounceVector = normalize(worldLightVector + vec3(0.0, 1.0, 0.0));
	float bounce = saturate(dot(normal, bounceVector) * 0.4 + 0.6);

	return bounce * (2.0 - bounce) * 3e-2;
}

vec3 CalculateSubsurfaceScattering(in vec3 albedo, in float sssAmount, in float sssDepth, in float LdotV) {
	vec3 coeff = albedo * inversesqrt(GetLuminance(albedo) + 1e-6);
	coeff = oneMinus(0.75 * saturate(coeff)) * (28.0 / sssAmount);

	vec3 subsurfaceScattering =  expf(0.375 * coeff * sssDepth) * HenyeyGreensteinPhase(-LdotV, 0.6);
		 subsurfaceScattering += expf(0.125 * coeff * sssDepth) * (0.33 * HenyeyGreensteinPhase(-LdotV, 0.35) + 0.17 * rPI);

	return subsurfaceScattering * sssAmount * PI;
}
