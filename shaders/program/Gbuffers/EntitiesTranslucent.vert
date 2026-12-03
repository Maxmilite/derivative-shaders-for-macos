
#include "/lib/Head/Common.inc"

#ifdef PROGRAM_GBUFFERS_BLOCK_TRANSLUCENT
	uniform int blockEntityId;
#else
	uniform int entityId;
#endif
uniform vec2 taaOffset;
uniform vec2 renderUVScale;

#ifdef IS_OVERWORLD
	uniform sampler2D colortex13;
#endif

out vec4 tint;
out vec2 texcoord;
out vec4 viewPos;
out vec2 lightmap;
out vec3 flatNormal;

flat out int materialIDs;
flat out vec3 blocklightColor;

#ifdef IS_OVERWORLD
	flat out vec3 directIlluminance;
	flat out vec4 skySHR;
	flat out vec4 skySHG;
	flat out vec4 skySHB;

	float fastAcosVert(in float x) {
		float a = abs(x);
		float r = 1.570796 - 0.175394 * a;
		r *= sqrt(max(0.0, 1.0 - a));
		return x < 0.0 ? PI - r : r;
	}

	vec2 ProjectSkyVert(in vec3 direction) {
		vec2 coord = vec2(atan(-direction.x, -direction.z) * rTAU + 0.5, fastAcosVert(clamp(direction.y, -1.0, 1.0)) * rPI);
		coord.x = coord.x * oneMinus(4.0 / skyCaptureRes.x) + 2.0 / skyCaptureRes.x;
		coord.y = clamp(coord.y, 0.5 / float(skyCaptureRes.y), 1.0 - 0.5 / float(skyCaptureRes.y));
		return saturate(coord * vec2(float(skyCaptureRes.x) / 256.0, 0.5));
	}

	vec4 ToSHVert(in float value, in vec3 dir) {
		vec2 foo = vec2(0.5 * PI * sqrt(rPI), 0.3849 * PI * sqrt(0.75 * rPI));
		return vec4(foo.x, foo.y * dir.yzx) * value;
	}

	void AccumulateSkySH(in vec3 rayDir, inout vec4 cR, inout vec4 cG, inout vec4 cB) {
		vec3 skyCol = texture(colortex13, ProjectSkyVert(rayDir)).rgb;
		cR += ToSHVert(skyCol.r, rayDir);
		cG += ToSHVert(skyCol.g, rayDir);
		cB += ToSHVert(skyCol.b, rayDir);
	}
#endif

void main() {
	tint = gl_Color;
	texcoord = gl_MultiTexCoord0.xy;

	lightmap = clamp(gl_MultiTexCoord1.xy * (1.0 / 240.0), 0.0, 1.0);

	vec3 rawNormal = gl_NormalMatrix * gl_Normal;
	float nLenSq = dot(rawNormal, rawNormal);
	flatNormal = nLenSq > 1e-6 ? rawNormal * inversesqrt(nLenSq) : vec3(0.0, 0.0, 1.0);

	viewPos = gl_ModelViewMatrix * gl_Vertex;
	gl_Position = gl_ProjectionMatrix * viewPos;

	#ifdef TAA_ENABLED
		gl_Position.xy += taaOffset * gl_Position.w;
	#endif
	#if RENDER_SCALE < 100
		gl_Position.xy = gl_Position.xy * renderUVScale - (1.0 - renderUVScale) * gl_Position.w;
	#endif

	#ifdef PROGRAM_GBUFFERS_BLOCK_TRANSLUCENT
		materialIDs = max(blockEntityId - 10000, 0);
	#else
		materialIDs = max(entityId - 10000, 0);
	#endif

	blocklightColor = Blackbody(float(TORCHLIGHT_COLOR_TEMPERATURE));

	#ifdef IS_OVERWORLD
		directIlluminance = texelFetch(colortex13, ivec2(skyCaptureRes.x, 0), 0).rgb;

		vec4 cR = vec4(0.0);
		vec4 cG = vec4(0.0);
		vec4 cB = vec4(0.0);
		AccumulateSkySH(vec3( 0.000, 1.000,  0.000), cR, cG, cB);
		AccumulateSkySH(vec3( 0.854, 0.520,  0.000), cR, cG, cB);
		AccumulateSkySH(vec3(-0.854, 0.520,  0.000), cR, cG, cB);
		AccumulateSkySH(vec3( 0.000, 0.520,  0.854), cR, cG, cB);
		AccumulateSkySH(vec3( 0.000, 0.520, -0.854), cR, cG, cB);
		skySHR = cR * 0.2;
		skySHG = cG * 0.2;
		skySHB = cB * 0.2;
	#endif
}
