
out vec3 finalData;

#include "/lib/Head/Common.inc"
#include "/lib/Head/Uniforms.inc"

#include "/lib/Head/Noise.inc"

// 逐 pass 调试：DEBUG_VIEW > 0 时直接输出指定缓冲，跳过 CAS（见 lib/Post/DebugView.glsl）
#include "/lib/Post/DebugView.glsl"

#define INFO 0		// [0 1 2 3]
#define Version 0	// [0 1 2 3]

//#define DEBUG_DRAWBUFFERS

//----------------------------------------------------------------------------//

#define minOf(a, b, c, d, e, f, g, h, i) min(a, min(b, min(c, min(d, min(e, min(f, min(g, min(h, i))))))))
#define maxOf(a, b, c, d, e, f, g, h, i) max(a, max(b, max(c, max(d, max(e, max(f, max(g, max(h, i))))))))

#define SampleColor(texel) texelFetch(colortex15, texel, 0).rgb

// Contrast Adaptive Sharpening (CAS)
// Reference: Lou Kramer, FidelityFX CAS, AMD Developer Day 2019,
// https://gpuopen.com/wp-content/uploads/2019/07/FidelityFX-CAS.pptx
vec3 CASFilter(in ivec2 texel) {
	#ifndef CAS_ENABLED
		return SampleColor(texel);
	#endif

	vec3 b = SampleColor(texel + ivec2( 0, -1));
	vec3 d = SampleColor(texel + ivec2(-1,  0));
	vec3 e = SampleColor(texel);
	vec3 f = SampleColor(texel + ivec2( 1,  0));
	vec3 h = SampleColor(texel + ivec2( 0,  1));

	vec3 minColor = min(e, min(min(b, d), min(f, h)));
	vec3 maxColor = max(e, max(max(b, d), max(f, h)));

	vec3 sharpeningAmount = sqrt(min(1.0 - maxColor, minColor) / max(maxColor, vec3(1e-5)));
    vec3 w = sharpeningAmount * mix(-0.125, -0.2, CAS_STRENGTH);

	//float minG = minOf(a.g, b.g, c.g, d.g, e.g, f.g, g.g, h.g, i.g);
	//float maxG = maxOf(a.g, b.g, c.g, d.g, e.g, f.g, g.g, h.g, i.g);

    //float sharpeningAmount = sqrt(min(1.0 - maxG, minG) / maxG);
    //float w = sharpeningAmount * mix(-0.125, -0.2, CAS_STRENGTH);

	return ((b + d + f + h) * w + e) / (4.0 * w + 1.0);
}

//----------------------------------------------------------------------------//

// 5-tap anti-ringing Catmull-Rom + integrated zero-extra-tap RCAS upscaler
vec3 textureCatmullRomFast(in sampler2D tex, in vec2 position, const float sharpness) {
	vec2 fullPx = screenPixelSize * renderUVScale;
	vec2 minUV = 0.5 * fullPx;
	vec2 maxUV = renderUVScale - 0.5 * fullPx;

	vec2 centerPosition = floor(position - 0.5) + 0.5;
	vec2 f = position - centerPosition;
	vec2 f2 = f * f;
	vec2 f3 = f * f2;

	vec2 w0 = -sharpness        * f3 + 2.0 * sharpness         * f2 - sharpness * f;
	vec2 w1 = (2.0 - sharpness) * f3 - (3.0 - sharpness)       * f2 + 1.0;
	vec2 w2 = (sharpness - 2.0) * f3 + (3.0 - 2.0 * sharpness) * f2 + sharpness * f;
	vec2 w3 = sharpness         * f3 - sharpness               * f2;

	vec2 w12 = w1 + w2;

	vec2 tc0  = clamp(fullPx * (centerPosition - 1.0), minUV, maxUV);
	vec2 tc3  = clamp(fullPx * (centerPosition + 2.0), minUV, maxUV);
	vec2 tc12 = clamp(fullPx * (centerPosition + w2 / w12), minUV, maxUV);

	float l0 = w12.x * w0.y;
	float l1 = w0.x  * w12.y;
	float l2 = w12.x * w12.y;
	float l3 = w3.x  * w12.y;
	float l4 = w12.x * w3.y;

	vec3 c0 = texture(tex, vec2(tc12.x, tc0.y )).rgb;
	vec3 c1 = texture(tex, vec2(tc0.x,  tc12.y)).rgb;
	vec3 c2 = texture(tex, vec2(tc12.x, tc12.y)).rgb;
	vec3 c3 = texture(tex, vec2(tc3.x,  tc12.y)).rgb;
	vec3 c4 = texture(tex, vec2(tc12.x, tc3.y )).rgb;

	vec3 color = (c0 * l0 + c1 * l1 + c2 * l2 + c3 * l3 + c4 * l4) / (l0 + l1 + l2 + l3 + l4);

	// Anti-ringing clamp prevents dark/bright halos on high-contrast block edges
	vec3 minC = min(c2, min(min(c0, c1), min(c3, c4)));
	vec3 maxC = max(c2, max(max(c0, c1), max(c3, c4)));
	color = clamp(color, minC, maxC);

	#ifdef CAS_ENABLED
		vec3 sharpAmt = sqrt(min(1.0 - maxC, minC) / max(maxC, vec3(1e-5)));
		vec3 w = sharpAmt * mix(-0.125, -0.2, CAS_STRENGTH);
		color = ((c0 + c1 + c3 + c4) * w + color) / (4.0 * w + 1.0);
	#endif

	return saturate(color);
}

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);

	#ifdef DEBUG_DRAWBUFFERS
		finalData = texelFetch(colortex4, texel, 0).rgb;
		return;
	#endif

	#if DEBUG_VIEW > 0
		#if DEBUG_VIEW == 24
			finalData = vec3(texelFetch(colortex5, texel, 0).r * 0.001); // 白=1000 存活(16F+)，黑=被钳到 1.0(8bit)
		#elif DEBUG_VIEW == 25
			finalData = vec3(texelFetch(colortex4, texel, 0).r * 0.001);
		#elif DEBUG_IN_COMPOSITE
			finalData = texelFetch(colortex4, texel, 0).rgb; // composite 写进 c4
		#elif DEBUG_IN_GRADE
			finalData = texelFetch(colortex15, texel, 0).rgb; // Grade 写进 c15
		#elif DEBUG_IN_TEMPORAL
			finalData = texelFetch(colortex5, texel, 0).rgb; // Temporal 写进 c5
		#else
			finalData = DebugViewSample(texel);
		#endif
		return;
	#endif

	#if RENDER_SCALE < 100
		vec2 uv = gl_FragCoord.xy / fullScreenSize;
		#ifdef MOTION_BLUR
			vec2 fullPx = screenPixelSize * renderUVScale;
			vec2 sampleUV = clamp(uv * renderUVScale, 0.5 * fullPx, renderUVScale - 0.5 * fullPx);
			vec3 center = texture(colortex15, sampleUV).rgb;
			#ifdef CAS_ENABLED
				ivec2 maxSrc = ivec2(screenSize) - 1;
				ivec2 srcTexel = clamp(ivec2(gl_FragCoord.xy * renderUVScale), ivec2(0), maxSrc);
				vec3 b = texelFetch(colortex15, clamp(srcTexel + ivec2( 0, -1), ivec2(0), maxSrc), 0).rgb;
				vec3 d = texelFetch(colortex15, clamp(srcTexel + ivec2(-1,  0), ivec2(0), maxSrc), 0).rgb;
				vec3 f = texelFetch(colortex15, clamp(srcTexel + ivec2( 1,  0), ivec2(0), maxSrc), 0).rgb;
				vec3 h = texelFetch(colortex15, clamp(srcTexel + ivec2( 0,  1), ivec2(0), maxSrc), 0).rgb;
				vec3 minC = min(center, min(min(b, d), min(f, h)));
				vec3 maxC = max(center, max(max(b, d), max(f, h)));
				vec3 sharpAmt = sqrt(min(1.0 - maxC, minC) / max(maxC, vec3(1e-5)));
				vec3 w = sharpAmt * mix(-0.125, -0.2, CAS_STRENGTH);
				finalData = saturate(((b + d + f + h) * w + center) / (4.0 * w + 1.0));
			#else
				finalData = center;
			#endif
		#else
			// CAS already applied at render-scale resolution in Grade.glsl; single hardware bilinear upscale!
			finalData = texture(colortex15, uv).rgb;
		#endif
	#else
		if (abs(MC_RENDER_QUALITY - 1.0) < 1e-2) {
			finalData = CASFilter(texel);
		} else {
			finalData = textureCatmullRomFast(colortex15, gl_FragCoord.xy * MC_RENDER_QUALITY, 0.65);
		}
	#endif
	finalData += (bayer16(gl_FragCoord.xy) - 0.5) * rcp(255.0);
}