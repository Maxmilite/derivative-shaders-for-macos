// =============================================================================
// DebugView.glsl — 逐 pass 隔离显示
//
// 由 dev/peek.sh 改写下面的 DEBUG_VIEW 来切换，最终在 Final/composite 里生效：
// 直接把某个 colortex / depth / shadow 缓冲当作最终画面输出（跳过 CAS）。
//
// 注意"在哪个 pass 采样"：
//   c3 被 composite15(Grade) 覆写、c4 被 composite1 / bloom 覆写、
//   c5 被 composite3(Temporal) 覆写且 flip 成双缓冲 —— 这几项必须在
//   composite 里抢先采样（见 DEBUG_IN_COMPOSITE），其余缓冲活到 final。
//   composite 采到的结果统一写进 c1，final 再从 c1 取出显示。
//
// 索引                     内容                                     归一化
// ---------------------------------------------------------------------------
//  0  正常输出（CAS 锐化）                                           -
//  1  c6  albedo（sRGB 编码，直显即贴图色）                           原样
//  2  c3  normal（八面体解码后映射到 [0,1]）                          ×0.5+0.5
//  3  c7  lightmap（r=方块光, g=天空光）                              原样
//  4  c7.z materialID                                                /64
//  5  depthtex0                                                      原样
//  6  c5 天空捕获图（左下 256×512 铺满屏幕）                          Reinhard
//  7  c4 大气透过率（同一区域）                                       原样
//  8  c0.a 环境光遮蔽（半分辨率，左下象限）                           原样
//  9  c1 云 / 体积雾（rgb=内散射）                                    Reinhard×2
// 10  c2 反射（rgb 用 a=1-Fresnel 调制亮度）                          Reinhard
// 11  c4 场景 HDR（deferred5/composite1 输出）                        Reinhard
// 12  c5 TAA 输出颜色（Grade 之前，需 TAA 开启）                      Reinhard
// 13  c4 bloom 图块（需 BLOOM 开启）                                  Reinhard
// 14  shadowtex1 深度（阴影贴图）                                     原样
// 15  c0.xy specular（roughness, f0）                                原样
// 16  c6.x 雾透过率（需 BLOOMY_FOG）                                  原样
// 17  c3.zw 打包的 specular 原始字节                                  原样
// 19  c5 天空捕获图（raw，不压 HDR）—— 配合 Deferred0 的坐标自检
// 21  场景 HDR 的 log2 编码（不裁切，看真实动态范围）
// 22  场景 HDR 线性裁剪在 1.0（白 = 曝光前已超白 = 过曝）
// 18  自定义 uniform: R=BiomeGreenShift/2 G=wetness B=volFogDensity/4
// =============================================================================

#include "/lib/Head/DebugProbe.glsl"
#define DEBUG_VIEW DEBUG_PROBE

// 必须在 composite 里抢先采样的视图（见文件头说明）

// c4 在 composite 里是"读+写同一缓冲"（反馈回路 → 驱动返回 0），
// 所以读 c4 的视图改在 composite3(Temporal) 采样：它读 c4 但不写 c4，
// 结果写进 c5，final 直接读 c5（调试时关掉 flip.composite1.colortex5）。
#define DEBUG_IN_TEMPORAL (DEBUG_VIEW == 1 || DEBUG_VIEW == 11 || DEBUG_VIEW == 21 || DEBUG_VIEW == 22 || DEBUG_VIEW == 24)
#define DEBUG_IN_GRADE (DEBUG_VIEW == 23)
#define DEBUG_IN_COMPOSITE (DEBUG_VIEW == 2 || DEBUG_VIEW == 6 || DEBUG_VIEW == 17 || DEBUG_VIEW == 19 || DEBUG_VIEW == 25)

#include "/lib/Head/Common.inc"

#if DEBUG_VIEW == 18
	uniform float BiomeGreenShift, volFogDensity, BiomeSandstorm; // wetness 已在 Uniforms.inc
#endif

// 天空捕获区在屏幕左下角，尺寸 skyCaptureRes.x(+1 列常量) × skyCaptureRes.y*2
ivec2 DebugSkyTexel(ivec2 texel) {
	vec2 uv = (vec2(texel) + 0.5) * screenPixelSize;
	ivec2 t = ivec2(uv * vec2(skyCaptureRes.x + 1, skyCaptureRes.y * 2));
	return clamp(t, ivec2(0), ivec2(skyCaptureRes.x, skyCaptureRes.y * 2 - 1));
}

vec3 DebugViewSample(ivec2 texel) {
	#define PREVIEW(x) ((x) / ((x) + 1.0)) // Reinhard：把任意 HDR 压进 [0,1]

	vec3 result;

	#if DEBUG_VIEW == 1
		result = texelFetch(colortex6, texel, 0).rgb;
	#elif DEBUG_VIEW == 2
		result = DecodeNormal(texelFetch(colortex3, texel, 0).xy) * 0.5 + 0.5;
	#elif DEBUG_VIEW == 3
		vec4 lmap = texelFetch(colortex7, texel, 0);
		result = vec3(lmap.r, lmap.g, 0.0);
	#elif DEBUG_VIEW == 4
		result = vec3(float(int(texelFetch(colortex7, texel, 0).z * 255.0)) / 64.0);
	#elif DEBUG_VIEW == 5
		result = vec3(texelFetch(depthtex0, texel, 0).x);
	#elif DEBUG_VIEW == 6
		result = PREVIEW(texelFetch(colortex13, DebugSkyTexel(texel), 0).rgb * 0.05);
	#elif DEBUG_VIEW == 7
		result = texelFetch(colortex14, DebugSkyTexel(texel), 0).rgb;
	#elif DEBUG_VIEW == 8
		result = vec3(texelFetch(colortex9, texel / 2, 0).a);
	#elif DEBUG_VIEW == 9
		result = PREVIEW(texelFetch(colortex8, texel / 2, 0).rgb * 2.0);
	#elif DEBUG_VIEW == 10
		vec4 refl = texelFetch(colortex2, texel, 0);
		result = PREVIEW(refl.rgb) * saturate(refl.a); // 亮 = 反射强(Fresnel 高)
	#elif DEBUG_VIEW == 11
		result = PREVIEW(texelFetch(colortex4, texel, 0).rgb * 0.05);
	#elif DEBUG_VIEW == 12
		result = PREVIEW(texelFetch(colortex5, texel, 0).rgb * 0.05);
	#elif DEBUG_VIEW == 13
		result = PREVIEW(textureBicubic(colortex4, vec2(texel) * screenPixelSize * 0.5).rgb * 0.05);
	#elif DEBUG_VIEW == 14
		result = vec3(texture(shadowtex1, (vec2(texel) + 0.5) * screenPixelSize).x);
	#elif DEBUG_VIEW == 15
		result = vec3(texelFetch(colortex0, texel, 0).xy, 0.0);
	#elif DEBUG_VIEW == 16
		result = vec3(texelFetch(colortex6, texel, 0).x);
	#elif DEBUG_VIEW == 17
		vec4 raw = texelFetch(colortex3, texel, 0);
		result = vec3(raw.z, raw.w, 0.0);
	#elif DEBUG_VIEW == 21
		// log2 编码：1e-3..16 映射到 0..1，中灰 ≈ 1.0，不裁切任何信息
		result = saturate((log2(max(texelFetch(colortex4, texel, 0).rgb, 1e-3)) + 10.0) / 14.0);
	#elif DEBUG_VIEW == 22
		// 线性、裁切在 1.0：白 = 该通道 ≥ 1.0（即"曝光前就已经超白"）
		result = saturate(texelFetch(colortex4, texel, 0).rgb);
	#elif DEBUG_VIEW == 19
		result = texelFetch(colortex13, DebugSkyTexel(texel), 0).rgb;
	#elif DEBUG_VIEW == 18
		result = vec3(BiomeGreenShift * 0.5, wetness, volFogDensity * 0.25);
	#else
		result = vec3(1.0, 0.0, 1.0); // 未定义索引 → 品红
	#endif

	// NaN/Inf 显示成青色，一眼能看出数值炸了
	if (any(notEqual(result, result)) || any(isinf(result))) result = vec3(0.0, 1.0, 1.0);

	return result;
}
