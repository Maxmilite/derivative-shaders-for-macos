
layout(location = 0) out float stateOut;

/* RENDERTARGETS: 10 */

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"

// Dedicated 2x1 persistent buffer (colortex10, R32F) for Auto-Exposure (0,0)
// and DoF focus depth smoothing (1,0).
// Running in its own 2x1 FBO avoids stalling Temporal.frag's SIMD-group,
// avoids full-res colortex4 mipmap generation, and restores smooth temporal
// eye adaptation on Apple's GL-on-Metal driver (8-byte SwapPass).
void main() {
	ivec2 texel = ivec2(gl_FragCoord.xy);

	if (texel.x == 0) {
		#ifdef AUTO_EXPOSURE
			const int GRID_X = 16;
			const int GRID_Y = 9;
			vec2 invGrid = vec2(1.0 / float(GRID_X), 1.0 / float(GRID_Y));
			ivec2 maxTexel = ivec2(screenSize) - 1;

			float logLum = 0.0;
			float sumWeight = 0.0;

			for (int x = 0; x < GRID_X; ++x) {
				for (int y = 0; y < GRID_Y; ++y) {
					vec2 uv = (vec2(float(x), float(y)) + 0.5) * invGrid;
					ivec2 st = clamp(ivec2(uv * screenSize), ivec2(0), maxTexel);
					float luminance = GetLuminance(texelFetch(colortex4, st, 0).rgb);
					if (isnan(luminance) || isinf(luminance)) luminance = 0.0;
					luminance = clamp(luminance, 1e-10, 65535.0);

					float weight = 1.0 - remap(0.25, 0.75, length(uv * 2.0 - 1.0));
					weight = curve(weight) * 0.9 + 0.1;

					logLum += max(log(luminance), -18.0) * weight;
					sumWeight += weight;
				}
			}
			logLum /= max(sumWeight, 1.0);
			float avgExposure = expf(logLum * 0.75);

			#if defined IS_END
				float K = 12.0;
			#else
				float K = 19.0;
			#endif
			float calibration = exp2(AUTO_EXPOSURE_BIAS) * K * 1e-2;
			float a = K * 1e-2 * 18.0;
			float b = a - K * 1e-2 * 0.04;
			float targetExposure = calibration / (a - b * expf(-avgExposure * rcp(b)));

			float prevExposure = texelFetch(colortex10, ivec2(0, 0), 0).r;
			if (!(prevExposure > 1e-4 && prevExposure < 1e4)) {
				prevExposure = targetExposure;
			}

			float speed = targetExposure < prevExposure ? 1.5 : 1.0;
			stateOut = mix(targetExposure, prevExposure, expf(-speed * frameTime * EXPOSURE_SPEED));
		#else
			stateOut = rcp(MANUAL_EXPOSURE_VALUE) * 0.8;
		#endif
	} else {
		#ifdef DOF_ENABLED
			float centerDepth = texelFetch(depthtex2, ivec2(screenSize * 0.5), 0).x * 2.0 - 1.0;
			centerDepth = 1.0 / (centerDepth * gbufferProjectionInverse[2][3] + gbufferProjectionInverse[3][3]);
			float prevCenterDepth = texelFetch(colortex10, ivec2(1, 0), 0).r;
			if (!(prevCenterDepth > 1e-3 && prevCenterDepth < 1e5)) {
				prevCenterDepth = centerDepth;
			}
			stateOut = mix(prevCenterDepth, centerDepth, saturate(expf(-0.1 / (frameTime * FOCUSING_SPEED)) / (centerDepth + 0.2)));
		#else
			stateOut = 0.0;
		#endif
	}
}
