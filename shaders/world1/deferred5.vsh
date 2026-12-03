#version 410 compatibility

out vec2 screenCoord;

flat out vec3 blocklightColor;
flat out vec3 viewLightVector;

uniform mat4 gbufferModelView;
uniform vec3 worldLightVector;

#include "/lib/Head/Common.inc"

void main() {
	gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
	screenCoord = gl_MultiTexCoord0.xy;

	blocklightColor = Blackbody(float(TORCHLIGHT_COLOR_TEMPERATURE));
	viewLightVector = mat3(gbufferModelView) * worldLightVector;
}
