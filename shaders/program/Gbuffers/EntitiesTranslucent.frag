
// Forward-lit translucent entity & block-entity pass for MC 26.3+ (Iris executeTranslucent).
// In MC 26.3, RenderTypes.entityTranslucent (3rd-person player model, mannequin, slime outer,
// nametags, sign text, translucent items/BEs) executes AFTER deferred5 inside executeClassicTransparency.
// Writing forward-lit RGBA directly to colortex4 with alpha blending keeps characters visible,
// preserves true alpha layering (outer skin / slime jelly / nametags), and makes them visible
// behind/reflected in water & stained glass (which execute immediately afterward).

layout(location = 0) out vec4 sceneOut;

/* DRAWBUFFERS:4 */

#include "/lib/Head/Common.inc"
#include "/lib/Head/Material.inc"
#include "/lib/Surface/BRDF.glsl"

uniform sampler2D tex;
#ifdef MC_NORMAL_MAP
	uniform sampler2D normals;
#endif
#ifdef MC_SPECULAR_MAP
	uniform sampler2D specular;
#endif

#if defined IS_OVERWORLD || defined IS_END
	uniform sampler2D shadowtex0;
	uniform sampler2D shadowtex1;
	#ifdef COLORED_SHADOWS
		uniform sampler2D shadowcolor0;
	#endif
	uniform mat4 shadowModelView;
	uniform mat4 shadowProjection;
#endif

uniform mat4 gbufferModelViewInverse;
uniform vec3 worldLightVector;

#ifdef IS_OVERWORLD
	uniform vec3 worldSunVector;
	uniform float wetness;
	uniform float wetnessCustom;
	uniform float isLightningFlashing;
#endif

#ifdef IS_NETHER
	uniform float BiomeNetherWastesSmooth;
	uniform float BiomeWarpedForestSmooth;
	uniform float BiomeCrimsonForestSmooth;
	uniform float BiomeSoulSandValleySmooth;
	uniform float BiomeBasaltDeltasSmooth;
#endif

#ifdef IS_END
	uniform int bossBattle;
#endif

uniform vec4 entityColor;
uniform float nightVision;
uniform int isEyeInWater;
uniform int frameCounter;

#ifdef HELD_TORCHLIGHT
	uniform int heldBlockLightValue;
	uniform int heldBlockLightValue2;
#endif

in vec4 tint;
in vec2 texcoord;
in vec4 viewPos;
in vec2 lightmap;
in vec3 flatNormal;

flat in int materialIDs;
flat in vec3 blocklightColor;

#ifdef IS_OVERWORLD
	flat in vec3 directIlluminance;
	flat in vec4 skySHR;
	flat in vec4 skySHG;
	flat in vec4 skySHB;
#endif

#if defined IS_OVERWORLD || defined IS_END
	#include "/lib/Lighting/ShadowDistortion.glsl"

	float ShadowBilinearET(sampler2D shadowSampler, vec2 coord, float z, float res) {
		float invRes = 1.0 / res;
		vec2 tc = coord * res - 0.5;
		vec2 f = fract(tc);
		vec2 gatherCoord = clamp((floor(tc) + 1.0) * invRes, vec2(0.5 * invRes), vec2(1.0 - 0.5 * invRes));
		vec4 d = step(vec4(z), textureGather(shadowSampler, gatherCoord));
		return mix(mix(d.w, d.z, f.x), mix(d.x, d.y, f.x), f.y);
	}

	vec3 EvaluateEntityShadow(in vec3 worldPos, in vec3 worldNormal, in float NdotL, in float dither) {
		float res = float(textureSize(shadowtex1, 0).x);
		float resBiasScale = clamp(2048.0 / res, 1.0, 2.0);
		vec3 normalOffset = worldNormal * (dotSelf(worldPos) * 4e-5 + 2.5e-2) * (2.0 - saturate(NdotL)) * resBiasScale;

		vec3 shadowClipPos = transMAD(shadowModelView, worldPos + normalOffset);
		shadowClipPos = projMAD(shadowProjection, shadowClipPos);

		float edgeDist = max(abs(shadowClipPos.x), abs(shadowClipPos.y));
		if (edgeDist >= 1.0) return vec3(1.0);
		float distanceFade = saturate(pow16(edgeDist));

		float distortFactor = DistortionFactor(shadowClipPos.xy);
		vec3 shadowProjPos = DistortShadowSpace(shadowClipPos, distortFactor) * 0.5 + 0.5;
		if (shadowProjPos.z >= 1.0) return vec3(1.0);

		float z = shadowProjPos.z - 2e-4;
		float radius = 2.0 / res;
		float angle = dither * TAU;
		vec2 rot = vec2(cos(angle), sin(angle)) * radius;
		const mat2 rot90 = mat2(0.0, -1.0, 1.0, 0.0);

		#ifdef COLORED_SHADOWS
			vec3 acc = vec3(0.0);
			ivec2 hi = ivec2(res) - 1;
			for (uint i = 0u; i < 4u; ++i, rot = rot90 * rot) {
				vec2 sc = shadowProjPos.xy + rot * sqrt((float(i) + dither) * 0.25);
				float d1 = ShadowBilinearET(shadowtex1, sc, z, res);
				if (d1 > 1e-4) {
					float d0 = ShadowBilinearET(shadowtex0, sc, z, res);
					if (d0 != d1) {
						ivec2 st = clamp(ivec2(sc * res), ivec2(0), hi);
						acc += pow4(texelFetch(shadowcolor0, st, 0).rgb) * d1;
					} else {
						acc += vec3(d1);
					}
				}
			}
			return mix(acc * 0.25, vec3(1.0), distanceFade);
		#else
			float acc = 0.0;
			for (uint i = 0u; i < 4u; ++i, rot = rot90 * rot) {
				vec2 sc = shadowProjPos.xy + rot * sqrt((float(i) + dither) * 0.25);
				acc += ShadowBilinearET(shadowtex1, sc, z, res);
			}
			return vec3(mix(acc * 0.25, 1.0, distanceFade));
		#endif
	}

	float FakeBouncedLightET(in vec3 normal) {
		normal.y = -normal.y;
		vec3 bounceVector = normalize(worldLightVector + vec3(0.0, 1.0, 0.0));
		float bounce = saturate(dot(normal, bounceVector) * 0.4 + 0.6);
		return bounce * (2.0 - bounce) * 3e-2;
	}
#endif

#ifdef IS_OVERWORLD
	vec3 FromSHET(in vec4 cR, in vec4 cG, in vec4 cB, in vec3 lightDir) {
		vec2 foo = vec2(0.5 * sqrt(rPI), sqrt(0.75 * rPI));
		vec4 sh = vec4(foo.x, foo.y * lightDir.yzx);
		return vec3(dot(sh, cR), dot(sh, cG), dot(sh, cB));
	}
#endif

#ifdef IS_NETHER
	vec3 NetherLightingColorET() {
		vec3 color = BiomeNetherWastesSmooth   * vec3(0.99, 0.34, 0.1) * 0.9;
		color +=     BiomeWarpedForestSmooth   * vec3(0.79, 0.82, 1.0) * 0.5;
		color +=     BiomeCrimsonForestSmooth  * vec3(1.0, 0.80, 0.57);
		color +=     BiomeSoulSandValleySmooth * vec3(0.6, 0.77, 1.0)  * 0.35;
		color +=     BiomeBasaltDeltasSmooth   * vec3(1.0, 0.78, 0.62) * 2.0;
		return color;
	}
#endif

float BlocklightFalloffET(in float blocklight) {
	float b = rcp(sqr(16.0 - 15.0 * blocklight)) + sqr(blocklight) * 0.05;
	return remap(rcp(sqr(16.0)), 1.0, b);
}

float InterleavedGradientNoiseET(in vec2 coord) {
	#ifdef TAA_ENABLED
		coord += float(frameCounter & 63) * 5.588238;
	#endif
	return fract(52.9829189 * fract(dot(coord, vec2(0.06711056, 0.00583715))));
}

void main() {
	vec4 albedo = texture(tex, texcoord) * tint;

	#ifdef ENTITY_STATUS_COLOR
		albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
	#endif

	if (materialIDs == 12) albedo = vec4(0.6, 0.5, 1.0, 1.0);

	#ifdef WHITE_WORLD
		albedo.rgb = vec3(1.0);
	#endif

	if (albedo.a < 0.004) { discard; return; }

	// View-space normal (safe against degenerate normals on text quads & double-sided quads)
	float flatLenSq = dot(flatNormal, flatNormal);
	vec3 normalView = flatLenSq > 1e-6 ? flatNormal * inversesqrt(flatLenSq) : vec3(0.0, 0.0, 1.0);
	if (!gl_FrontFacing) normalView = -normalView;

	#ifdef MC_NORMAL_MAP
		vec3 deltaPos1 = dFdx(viewPos.xyz);
		vec3 deltaPos2 = dFdy(viewPos.xyz);
		vec2 deltaUV1 = dFdx(texcoord);
		vec2 deltaUV2 = dFdy(texcoord);
		vec3 geoCross = cross(deltaPos1, deltaPos2);
		float geoLenSq = dot(geoCross, geoCross);
		float uvArea = abs(deltaUV1.x * deltaUV2.y - deltaUV1.y * deltaUV2.x);
		if (geoLenSq > 1e-10 && uvArea > 1e-10) {
			vec3 geoN = geoCross * inversesqrt(geoLenSq);
			vec3 dp1Perp = cross(geoN, deltaPos1);
			vec3 dp2Perp = cross(deltaPos2, geoN);
			vec3 T = dp2Perp * deltaUV1.x + dp1Perp * deltaUV2.x;
			vec3 B = dp2Perp * deltaUV1.y + dp1Perp * deltaUV2.y;
			float invMax = inversesqrt(max(max(dotSelf(T), dotSelf(B)), 1e-10));
			mat3 tbn = mat3(T * invMax, B * invMax, geoN);
			vec3 normalTex = texture(normals, texcoord).rgb;
			DecodeNormalTex(normalTex);
			normalView = normalize(tbn * normalTex);
		}
	#endif

	#ifdef MC_SPECULAR_MAP
		vec4 specTex = texture(specular, texcoord);
	#else
		vec4 specTex = vec4(0.0);
	#endif

	vec3 worldNormal = normalize(mat3(gbufferModelViewInverse) * normalView);
	vec3 worldPosRel = mat3(gbufferModelViewInverse) * viewPos.xyz;
	vec3 worldDir = normalize(worldPosRel);
	vec3 worldPos = worldPosRel + gbufferModelViewInverse[3].xyz;
	float opaqueDepth = max(-viewPos.z, 0.01);

	vec2 mcLightmap = lightmap;

	#ifdef IS_OVERWORLD
		if (wetnessCustom > 1e-2 && materialIDs != 12) {
			float wetFact = wetnessCustom * remap(0.5, 0.9, worldNormal.y) * saturate(mcLightmap.y * 10.0 - 9.0);
			#ifdef FORCE_WET_EFFECT
				specTex.r = mix(specTex.r, 1.0, wetFact);
				specTex.g = max(specTex.g, 0.04 * wetFact);
			#endif
			vec3 wetAlbedo = ColorSaturation(albedo.rgb, 0.75) * 0.85;
			albedo.rgb = mix(albedo.rgb, wetAlbedo, wetFact);
		}
	#endif

	if (materialIDs == 13) {
		specTex.rg = max(specTex.rg, vec2(0.85, 0.04));
	}

	Material material = GetMaterialData(specTex);
	vec3 albedoLinear = SRGBtoLinear(albedo.rgb);
	float albedoLuminance = length(albedoLinear);
	float blockLight = BlocklightFalloffET(mcLightmap.x);
	float NdotV = saturate(dot(worldNormal, -worldDir));

	vec3 litColor = vec3(0.0);

	#if defined IS_OVERWORLD
		float skyLM = isEyeInWater == 1 ? 0.75 : cube(mcLightmap.y);
		float LdotV = dot(worldLightVector, -worldDir);
		float NdotL = dot(worldNormal, worldLightVector);
		float halfwayNorm = inversesqrt(max(2.0 * LdotV + 2.0, 1e-6));
		float NdotH = (NdotL + NdotV) * halfwayNorm;
		float LdotH = LdotV * halfwayNorm + halfwayNorm;

		float cloudShadow = mix(1.0, 0.03, wetness);
		vec3 waterTint = isEyeInWater == 1 ? vec3(0.6, 0.9, 1.2) / max(3.0, opaqueDepth * 0.1 * WATER_FOG_DENSITY) : vec3(1.0);
		vec3 sunlightMult = 64.0 * waterTint * SUNLIGHT_INTENSITY * directIlluminance * cloudShadow;

		vec3 shadow = vec3(0.0);
		vec3 diffuse = vec3(1.0);
		vec3 specular = vec3(0.0);
		if (NdotL > 1e-3 && skyLM > 1e-5) {
			float dither = InterleavedGradientNoiseET(gl_FragCoord.xy);
			shadow = EvaluateEntityShadow(worldPos, worldNormal, NdotL, dither);
			if (maxOf(shadow) > 1e-6) {
				diffuse = DiffuseHammon(LdotV, NdotV, NdotL, NdotH, material.roughness, albedoLinear);
				specular = SpecularBRDF(LdotH, NdotV, NdotL, NdotH, sqr(material.roughness), material.f0) * mix(vec3(1.0), albedoLinear, material.isMetal);
				specular *= SPECULAR_HIGHLIGHT_BRIGHTNESS + wetnessCustom;
				shadow *= saturate(skyLM * 1e6) * sunlightMult;
			}
		}

		// Skylight (matches world0/deferred5.fsh)
		if (skyLM > 1e-5) {
			vec3 skylight = max(FromSHET(skySHR, skySHG, skySHB, worldNormal), vec3(0.0));
			skylight *= worldNormal.y * 2.0 + 3.0;
			vec3 skySunLight = (worldNormal.y * 0.24 + 0.4) * directIlluminance;
			skylight = mix(skylight, skySunLight, wetness * 0.7);
			vec3 lightningCol = isLightningFlashing * vec3(0.45, 0.43, 1.0) * 0.03;
			skylight = skylight * (0.8 - wetness * 0.2) + lightningCol * 1.2;
			#ifdef AURORA
				float auroraAmt = smoothstep(0.0, 0.2, -worldSunVector.y) * AURORA_STRENGTH;
				skylight *= 1.0 + vec3(0.0, 3.0, 1.5) * auroraAmt;
			#endif
			litColor += skylight * skyLM * SKYLIGHT_INTENSITY;
		}

		// Basic ambient & fake bounced light
		litColor += BASIC_BRIGHTNESS + nightVision * 0.1;
		litColor += FakeBouncedLightET(worldNormal) * sqr(skyLM) * sunlightMult;

		// Block light & held torchlight
		if (blockLight > 1e-5) {
			litColor += blockLight * 2.0 * blocklightColor * TORCHLIGHT_BRIGHTNESS;
		}
		#ifdef HELD_TORCHLIGHT
			if (heldBlockLightValue + heldBlockLightValue2 > 1e-3) {
				float falloff = rcp(dotSelf(worldPos) + 1.0) * fma(NdotV, 0.8, 0.2);
				litColor += falloff * 0.2 * max(float(heldBlockLightValue), float(heldBlockLightValue2)) * HELDLIGHT_BRIGHTNESS * blocklightColor;
			}
		#endif

		// Emissive entities (lightning, orbs, crystals)
		litColor += float(materialIDs == 12) * 12.0 + float(materialIDs == 20) * albedoLuminance * TORCHLIGHT_BRIGHTNESS;
		litColor += material.emissiveness * 1.5;

		litColor += shadow * diffuse;
		litColor *= albedoLinear;
		float metalMult = isEyeInWater == 0 ? material.isMetal * (0.2 * smoothstep(0.3, 0.8, skyLM) + 0.8) : material.isMetal;
		litColor *= oneMinus(metalMult);
		litColor += shadow * specular;
		litColor = clamp16F(litColor);

	#elif defined IS_NETHER
		float metalMask = oneMinus(material.isMetal * 0.9);
		litColor = NetherLightingColorET() * metalMask * (worldNormal.y + 3.0) * (BASIC_BRIGHTNESS_NETHER + nightVision * 0.2);
		if (blockLight > 1e-5) {
			litColor += blockLight * 20.0 * blocklightColor * TORCHLIGHT_BRIGHTNESS * metalMask;
		}
		#ifdef HELD_TORCHLIGHT
			if (heldBlockLightValue + heldBlockLightValue2 > 1e-3) {
				float falloff = rcp(dotSelf(worldPos) + 1.0) * fma(NdotV, 0.8, 0.2);
				litColor += falloff * 2.0 * max(float(heldBlockLightValue), float(heldBlockLightValue2)) * HELDLIGHT_BRIGHTNESS * blocklightColor * metalMask;
			}
		#endif
		litColor += float(materialIDs == 12) * 12.0 + float(materialIDs == 20) * albedoLuminance * TORCHLIGHT_BRIGHTNESS;
		litColor += material.emissiveness * 1.5;
		litColor *= albedoLinear;
		litColor = clamp16F(litColor);

	#elif defined IS_END
		#ifdef DARK_END
			bool darkEnd = bossBattle == 2 || bossBattle == 3;
		#else
			bool darkEnd = false;
		#endif
		float LdotV = dot(worldLightVector, -worldDir);
		float NdotL = max0(dot(worldNormal, worldLightVector));
		float halfwayNorm = inversesqrt(max(2.0 * LdotV + 2.0, 1e-6));
		float NdotH = (NdotL + NdotV) * halfwayNorm;
		float LdotH = LdotV * halfwayNorm + halfwayNorm;

		vec3 waterTint = isEyeInWater == 1 ? vec3(0.6, 0.9, 1.2) / max(3.0, opaqueDepth * 0.1 * WATER_FOG_DENSITY) : vec3(1.0);
		vec3 sunlightMult = (darkEnd ? vec3(0.04, 0.03, 0.06) : vec3(3.0, 2.7, 2.0)) * waterTint;

		vec3 shadow = vec3(0.0);
		vec3 diffuse = vec3(1.0);
		vec3 specular = vec3(0.0);
		if (NdotL > 1e-3) {
			float dither = InterleavedGradientNoiseET(gl_FragCoord.xy);
			shadow = EvaluateEntityShadow(worldPos, worldNormal, NdotL, dither);
			if (maxOf(shadow) > 1e-6) {
				diffuse = DiffuseHammon(LdotV, NdotV, NdotL, NdotH, material.roughness, albedoLinear);
				specular = SpecularBRDF(LdotH, NdotV, NdotL, NdotH, sqr(material.roughness), material.f0) * mix(vec3(1.0), albedoLinear, material.isMetal);
				specular *= SPECULAR_HIGHLIGHT_BRIGHTNESS;
				shadow *= sunlightMult;
			}
		}

		litColor += BASIC_BRIGHTNESS_END + nightVision;
		if (darkEnd) litColor *= vec3(0.2, 0.15, 0.3);
		litColor += FakeBouncedLightET(worldNormal) * sunlightMult;
		if (blockLight > 1e-5) {
			litColor += blockLight * 2.0 * blocklightColor * TORCHLIGHT_BRIGHTNESS;
		}
		#ifdef HELD_TORCHLIGHT
			if (heldBlockLightValue + heldBlockLightValue2 > 1e-3) {
				float falloff = rcp(dotSelf(worldPos) + 1.0) * fma(NdotV, 0.8, 0.2);
				litColor += falloff * 0.2 * max(float(heldBlockLightValue), float(heldBlockLightValue2)) * HELDLIGHT_BRIGHTNESS * blocklightColor;
			}
		#endif
		litColor += float(materialIDs == 12) * 12.0 + float(materialIDs == 20) * albedoLuminance * TORCHLIGHT_BRIGHTNESS;
		litColor += material.emissiveness * 1.5;

		litColor += shadow * diffuse;
		litColor *= albedoLinear;
		litColor *= oneMinus(material.isMetal * 0.8);
		litColor += shadow * specular;
		litColor = clamp16F(litColor * 2.0);
	#endif

	sceneOut = vec4(litColor, albedo.a);
}
