
in vec2 screenCoord;

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"

uniform bool worldTimeChanged;

//----------------------------------------------------------------------------//

#if defined IS_OVERWORLD
	#if defined GI_ENABLED || defined SSAO_ENABLED
		layout(location = 0) out vec4 indirectData;
		layout(location = 1) out vec4 prevNormalDepth;
		layout(location = 2) out vec4 skyboxData;
		layout(location = 3) out vec2 cloudMetaOut;
		/* RENDERTARGETS: 9,11,1,12 */
	#else
		layout(location = 0) out vec4 skyboxData;
		layout(location = 1) out vec2 cloudMetaOut;
		/* RENDERTARGETS: 1,12 */
	#endif

	#if TEMPORAL_UPSCALING == 2
		ivec2[4] checkerboardOffset = ivec2[4](
			ivec2(0, 0), ivec2(1, 1),
			ivec2(1, 0), ivec2(0, 1)
		);
	#elif TEMPORAL_UPSCALING == 3
		ivec2[9] checkerboardOffset = ivec2[9](
			ivec2(0, 0), ivec2(2, 0), ivec2(0, 2),
			ivec2(2, 2), ivec2(1, 1), ivec2(1, 0),
			ivec2(1, 2), ivec2(0, 1), ivec2(2, 1)
		);
	#elif TEMPORAL_UPSCALING == 4
		ivec2[16] checkerboardOffset = ivec2[16](
			ivec2(0, 0), ivec2(2, 0), ivec2(0, 2), ivec2(2, 2),
			ivec2(1, 1), ivec2(3, 1), ivec2(1, 3), ivec2(3, 3),
			ivec2(1, 0), ivec2(3, 0), ivec2(1, 2), ivec2(3, 2),
			ivec2(0, 1), ivec2(2, 1), ivec2(0, 3), ivec2(2, 3)
		);
	#endif
#else
	layout(location = 0) out vec4 indirectData;
	layout(location = 1) out vec4 prevNormalDepth;
	/* RENDERTARGETS: 9,11 */
#endif

//----// FUNCTIONS //-----------------------------------------------------------------------------//

#include "/lib/Head/Functions.inc"

#ifdef SSAO_ENABLED
	#include "/lib/Lighting/AmbientOcclusion.glsl"
#endif

#ifdef GI_ENABLED
	#include "/lib/Lighting/GlobalIllumination.glsl"
#endif

#if defined IS_OVERWORLD
	#if defined DISTANT_HORIZONS
		float depthMax4x4Cloud(in vec2 coord) {
			vec2 fullPx = screenPixelSize * renderUVScale;
			vec2 lo = fullPx;
			vec2 hi = renderUVScale - fullPx;
			vec2 c = coord * renderUVScale;
			vec4 d0 = textureGather(dhDepthTex0, clamp(c + vec2( 2.0,  2.0) * fullPx, lo, hi));
			vec4 d1 = textureGather(dhDepthTex0, clamp(c + vec2(-2.0,  2.0) * fullPx, lo, hi));
			vec4 d2 = textureGather(dhDepthTex0, clamp(c + vec2( 2.0, -2.0) * fullPx, lo, hi));
			vec4 d3 = textureGather(dhDepthTex0, clamp(c + vec2(-2.0, -2.0) * fullPx, lo, hi));
			return max(max(maxOf(d0), maxOf(d1)), max(maxOf(d2), maxOf(d3)));
		}
	#else
		float depthMax4x4Cloud(in vec2 coord) {
			vec2 fullPx = screenPixelSize * renderUVScale;
			vec2 lo = fullPx;
			vec2 hi = renderUVScale - fullPx;
			vec2 c = coord * renderUVScale;
			vec4 d0 = textureGather(depthtex0, clamp(c + vec2( 2.0,  2.0) * fullPx, lo, hi));
			vec4 d1 = textureGather(depthtex0, clamp(c + vec2(-2.0,  2.0) * fullPx, lo, hi));
			vec4 d2 = textureGather(depthtex0, clamp(c + vec2( 2.0, -2.0) * fullPx, lo, hi));
			vec4 d3 = textureGather(depthtex0, clamp(c + vec2(-2.0, -2.0) * fullPx, lo, hi));
			return max(max(maxOf(d0), maxOf(d1)), max(maxOf(d2), maxOf(d3)));
		}
	#endif
#endif

#if defined GI_ENABLED || defined SSAO_ENABLED
	void TemporalLightAccumulation(in ivec2 fullTexel, in vec2 fullCoord, out vec4 outIndirect, out vec4 outNormalDepth) {
		float depth = GetDepth(fullTexel);

		#if defined DISTANT_HORIZONS
			float dhDepth = GetDepthDH(fullTexel);
			if (min(dhDepth, depth) >= 1.0) {
				outIndirect = vec4(vec3(0.0), 1.0);
				outNormalDepth = vec4(0.0);
				return;
			}
		#else
			if (depth >= 1.0) {
				outIndirect = vec4(vec3(0.0), 1.0);
				outNormalDepth = vec4(0.0);
				return;
			}
		#endif

		vec3 screenPos = vec3(fullCoord, depth);
		vec3 viewPos = ScreenToViewSpace(screenPos);
		float currDist = GetDepthLinear(depth);

		#if defined DISTANT_HORIZONS
			if (depth >= 1.0) {
				screenPos = vec3(fullCoord, dhDepth);
				viewPos = ScreenToViewSpaceDH(screenPos);
				currDist = GetDepthLinearDH(dhDepth);
			}
		#endif

		vec3 normal = GetNormals(fullTexel);
		outNormalDepth = vec4(normal, currDist);

		vec4 currLight = vec4(vec3(0.0), 1.0);

		#ifdef SSAO_ENABLED
			float dither = texelFetch(noisetex, fullTexel & 255, 0).a;
			dither = fract(dither + frameCounter * rPI);
			#if defined DISTANT_HORIZONS
				if (depth >= 1.0) currLight.a = SpiralAO_DH(fullCoord, viewPos, normal, dither);
				else
			#endif
			if (depth > 0.56) currLight.a = SpiralAO(fullCoord, viewPos, normal, dither);
		#endif

		#ifdef GI_ENABLED
			vec3 worldNormal = mat3(gbufferModelViewInverse) * normal;
			currLight.rgb = CalculateRSM(viewPos, worldNormal, RandNextF());
		#endif

		vec2 prevCoord = Reproject(screenPos).xy;
		#if defined DISTANT_HORIZONS
			if (depth >= 1.0) prevCoord = ReprojectDH(screenPos).xy;
		#endif
		if (clamp(prevCoord, screenPixelSize, 1.0 - screenPixelSize) != prevCoord || worldTimeChanged) {
			outIndirect = currLight;
			return;
		}

		vec4 prevData = texture(colortex11, prevCoord);
		float cameraMovement = distance(cameraPosition, previousCameraPosition);

		float weight = step((distance(currDist, prevData.a) - cameraMovement) / max(abs(currDist), 1e-4), 0.1);
		weight *= step(0.5, dot(normal, prevData.xyz));

		vec4 blendWeight = vec4(vec3(0.97), 0.75) * weight;
		vec4 prevLight = texture(colortex9, prevCoord);

		outIndirect = clamp16F(mix(currLight, prevLight, blendWeight));
	}
#endif

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 halfTexel = ivec2(gl_FragCoord.xy);
	ivec2 fullTexel = clamp(halfTexel * 2, ivec2(0), ivec2(screenSize) - 1);
	vec2 fullCoord = (vec2(fullTexel) + 0.5) * screenPixelSize;

	#if defined GI_ENABLED || defined SSAO_ENABLED
		TemporalLightAccumulation(fullTexel, fullCoord, indirectData, prevNormalDepth);
	#elif !defined IS_OVERWORLD
		indirectData = vec4(vec3(0.0), 1.0);
		prevNormalDepth = vec4(0.0);
	#endif

	#if defined IS_OVERWORLD
		ivec2 halfSize = textureSize(colortex1, 0);
		// Exact half-res texel center UV: prevents -0.25 texel reprojection drift and velocity penalty
		// when stationary, allowing temporal accumulation to reach full blendWeight (~0.975).
		vec2 cloudCoord = (vec2(halfTexel) + 0.5) / vec2(halfSize);

		float centerDepth = GetDepth(fullTexel);
		#if defined DISTANT_HORIZONS
			float maxSkyDepth = min(centerDepth, depthMax4x4Cloud(cloudCoord));
		#else
			float maxSkyDepth = depthMax4x4Cloud(cloudCoord);
		#endif

		// Early-out interior terrain pixels (~65% of screen): no cloud reprojection needed
		if (maxSkyDepth < 1.0) {
			cloudMetaOut = vec2(0.0, 1.0 - centerDepth);
			skyboxData = vec4(0.0, 0.0, 0.0, 1.0);
			return;
		}

		#if defined DISTANT_HORIZONS
			vec2 previousCoord = ReprojectDH(vec3(cloudCoord, 1.0)).xy;
		#else
			vec2 previousCoord = Reproject(vec3(cloudCoord, 1.0)).xy;
		#endif

		ivec2 prevHalfTexel = clamp(ivec2(previousCoord * vec2(halfSize)), ivec2(0), halfSize - 1);
		vec2 prevMeta = texelFetch(colortex12, prevHalfTexel, 0).xy;

		// Only treat pixels whose previous history was interior terrain (prevMeta.x < 0.5) as disoccluded
		bool disoccluded = saturate(previousCoord) != previousCoord
			|| prevMeta.x < 0.5
			|| worldTimeChanged;

		if (disoccluded) {
			cloudMetaOut = vec2(1.0, 1.0 - centerDepth);
			#if TEMPORAL_UPSCALING == 2
				// 5-tap sky-aware cross filter on colortex8 suppresses single-frame noise on disoccluded edges
				ivec2 cTex = clamp(halfTexel, ivec2(0), halfSize - 1);
				vec4 acc = texelFetch(colortex8, cTex, 0) * 2.0;
				float wSum = 2.0;
				const ivec2 cross4[4] = ivec2[4](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
				ivec2 maxFull = ivec2(screenSize) - 1;
				for (int k = 0; k < 4; ++k) {
					ivec2 nTex = clamp(cTex + cross4[k], ivec2(0), halfSize - 1);
					ivec2 nFull = clamp(nTex * 2, ivec2(0), maxFull);
					if (GetDepth(nFull) >= 1.0) {
						acc += texelFetch(colortex8, nTex, 0);
						wSum += 1.0;
					}
				}
				skyboxData = acc / wSum;
			#else
				vec2 halfPixelSize = 1.0 / vec2(halfSize);
				float scale = 2.0 / float(TEMPORAL_UPSCALING);
				skyboxData = texture(colortex8, min(cloudCoord * scale, vec2(scale) - halfPixelSize));
			#endif
		} else {
			float frameIdx = min(1.0 + prevMeta.x, MAX_BLENDED_FRAMES + 16.0);
			cloudMetaOut = vec2(frameIdx, 1.0 - centerDepth);

			int cloudsRenderFactor = TEMPORAL_UPSCALING * TEMPORAL_UPSCALING;
			ivec2 offset = checkerboardOffset[frameCounter % cloudsRenderFactor];

			// Clouds are kilometers away (minimal walking parallax): keep high temporal weight while moving/panning
			// so edges never collapse back into raw single-frame raymarch noise, while still resetting on teleports.
			float cameraMovement = expf(-0.35 * distance(cameraPosition, previousCameraPosition));
			float clampedFrames = min(prevMeta.x, MAX_BLENDED_FRAMES);
			#if TEMPORAL_UPSCALING == 2
				float blendWeight = 1.0 - rcp(max(clampedFrames, 1.0));
			#else
				float blendWeight = 1.0 - rcp(max(clampedFrames - float(cloudsRenderFactor), 1.0));
			#endif
			blendWeight *= mix(1.0, cameraMovement, blendWeight);
			vec2 pixelVelocity = 1.0 - abs(fract(previousCoord * vec2(halfSize)) * 2.0 - 1.0);
			float velFactor = sqrt(pixelVelocity.x * pixelVelocity.y);
			blendWeight *= velFactor * 0.12 + 0.88;

			// 1-tap hardware bilinear history read (replaces 9-tap Catmull-Rom)
			vec4 prevData = clamp16F(texture(colortex1, previousCoord));

			#if TEMPORAL_UPSCALING == 2
				vec4 currData = texelFetch(colortex8, clamp(halfTexel, ivec2(0), halfSize - 1), 0);
				skyboxData = mix(currData, prevData, blendWeight);
			#else
				ivec2 maxCloudIdx = (ivec2(screenSize) - 1) / TEMPORAL_UPSCALING;
				ivec2 cloudIdx = clamp((fullTexel + 1 - offset) / TEMPORAL_UPSCALING, ivec2(0), maxCloudIdx);
				ivec2 hitFullTexel = cloudIdx * TEMPORAL_UPSCALING + offset;
				if (all(greaterThanEqual(hitFullTexel, fullTexel)) && all(lessThanEqual(hitFullTexel, fullTexel + 1))) {
					vec4 currData = texelFetch(colortex8, cloudIdx, 0);
					skyboxData = mix(currData, prevData, blendWeight);
				} else {
					skyboxData = prevData;
				}
			#endif
		}
	#endif
}
