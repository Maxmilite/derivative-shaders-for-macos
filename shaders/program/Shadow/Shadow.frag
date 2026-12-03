
#include "/lib/Head/Common.inc"

layout (location = 0) out vec3 shadowcolor0Out;
#ifdef GI_ENABLED
	layout (location = 1) out vec4 shadowcolor1Out;
	/* DRAWBUFFERS:01 */
#else
	/* DRAWBUFFERS:0 */
#endif

in vec2 texcoord;
#ifdef GI_ENABLED
	in vec2 lightmap;
#endif

in vec3 tint;
in vec3 viewPos;
in vec3 minecraftPos;

flat in float isWater;

flat in mat3 tbnMatrix;

uniform sampler2D tex;

#ifdef WATER_CAUSTICS
	uniform sampler2D noisetex;

	uniform float frameTimeCounter;

	#if defined DISTANT_HORIZONS
		uniform float dhFarPlane;
	#else
		uniform float far;
	#endif

	#include "/lib/Water/WaterWave.glsl"

	vec3 fastRefract(in vec3 dir, in vec3 normal, in float eta) {
		float NdotD = dot(normal, dir);
		float k = 1.0 - eta * eta * oneMinus(NdotD * NdotD);
		if (k < 0.0) return vec3(0.0);

		return dir * eta - normal * (sqrt(k) + NdotD * eta);
	}
#endif

//----// MAIN //----------------------------------------------------------------------------------//
void main() {
	if (isWater > 0.5) {
	#ifdef WATER_CAUSTICS
		vec3 wavesNormal = GetWavesNormalCaustics(minecraftPos.xz - minecraftPos.y);

		vec3 normal = tbnMatrix * wavesNormal;

		vec3 oldPos = viewPos;
		vec3 newPos = oldPos + fastRefract(vec3(0.0, 0.0, -1.0), normal, 1.0 / WATER_REFRACT_IOR) * 6.0;

		float oldArea = dotSelf(dFdx(oldPos)) * dotSelf(dFdy(oldPos));
		float newArea = dotSelf(dFdx(newPos)) * dotSelf(dFdy(newPos));

		float caustics = inversesqrt(oldArea / max(newArea, 1e-12)) * 0.3;

		shadowcolor0Out = vec3(sqrt2(caustics));
		#ifdef GI_ENABLED
			shadowcolor1Out.xy = EncodeNormal(normal);
			shadowcolor1Out.w = minecraftPos.y * rcp(512.0) + 0.25;
		#endif
	#else
		shadowcolor0Out = vec3(0.8);
		#ifdef GI_ENABLED
			shadowcolor1Out.xy = EncodeNormal(tbnMatrix[2]);
		#endif
	#endif
	} else {
		vec4 albedo = texture(tex, texcoord);
		if (albedo.a < 0.1) discard;

		if (albedo.a > 254.0 / 255.0) {
			shadowcolor0Out = albedo.rgb * tint;
		} else {
			shadowcolor0Out = mix(vec3(1.0), albedo.rgb * tint, pow(albedo.a, 0.4));
		}
		#ifdef GI_ENABLED
			shadowcolor1Out.xy = EncodeNormal(tbnMatrix[2]);
		#endif
	}

	#ifdef GI_ENABLED
		shadowcolor1Out.z = lightmap.y;
	#endif
}
