
layout(location = 0) out vec4 indirectData;
layout(location = 1) out vec4 prevNormalDepthOut;

/* RENDERTARGETS: 9,11 */

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"

//----// FUNCTIONS //-----------------------------------------------------------------------------//

#include "/lib/Head/Functions.inc"

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	ivec2 texel = ivec2(gl_FragCoord.xy);
	ivec2 halfSize = textureSize(colortex9, 0);

	indirectData = texelFetch(colortex9, texel, 0);
	vec4 normalDepthData = texelFetch(colortex11, texel, 0);
	prevNormalDepthOut = normalDepthData;

	ivec2 fullTexel = clamp(texel * 2, ivec2(0), ivec2(screenSize) - 1);
	float depth = texelFetch(depthtex0, fullTexel, 0).x;
	if (depth < 1.0) {
		vec3 viewPos = ScreenToViewSpace(vec3((vec2(fullTexel) + 0.5) * screenPixelSize, depth));
		float NdotV = saturate(dot(normalDepthData.xyz, -normalize(viewPos)));

		float sumWeight = 1.0;

		for (uint i = 0u; i < 8u; ++i) {
			ivec2 offset = offset3x3N[i];
			ivec2 sampleTexel = texel + offset;
			if (clamp(sampleTexel, ivec2(0), halfSize - 1) != sampleTexel) continue;

			vec4 prevData = texelFetch(colortex11, sampleTexel, 0);

			float weight = exp2(-dotSelf(offset) * 0.05);
			weight *= exp2(-abs(prevData.w - normalDepthData.w) * 4.0 * NdotV); // Distance weight
			weight *= pow16(max0(dot(prevData.xyz, normalDepthData.xyz))); // Normal weight

			vec4 sampleLight = texelFetch(colortex9, sampleTexel, 0);

			indirectData += sampleLight * weight;
			sumWeight += weight;
		}

		indirectData /= sumWeight;
	}
}
