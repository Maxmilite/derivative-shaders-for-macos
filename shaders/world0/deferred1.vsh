#version 410 compatibility

flat out vec3 sunIlluminance;
flat out vec3 moonIlluminance;
flat out vec3 skyIlluminance;

#include "/lib/Head/Common.inc"

#ifdef CLOUDS_WEATHER
	flat out vec3 cloudDynamicWeather;
#endif

uniform sampler2D colortex13;

void main() {
	// colortex8 is natively 0.5x0.5; scale quad to cover screenSize / TEMPORAL_UPSCALING
	gl_Position = vec4(gl_Vertex.xy * (4.0 / float(TEMPORAL_UPSCALING)) - 1.0, 0.0, 1.0);

	sunIlluminance = texelFetch(colortex13, ivec2(skyCaptureRes.x, 2), 0).rgb;
	moonIlluminance = texelFetch(colortex13, ivec2(skyCaptureRes.x, 3), 0).rgb;
	skyIlluminance = texelFetch(colortex13, ivec2(skyCaptureRes.x, 1), 0).rgb;

	#ifdef CLOUDS_WEATHER
		cloudDynamicWeather = texelFetch(colortex13, ivec2(skyCaptureRes.x, 5), 0).xyz;
	#endif
}
