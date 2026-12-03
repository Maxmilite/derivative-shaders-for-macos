
layout(location = 0) out vec4 albedoData;

/* DRAWBUFFERS:4 */

uniform sampler2D tex;

in vec2 texcoord;

void main() {
	vec4 albedo = texture(tex, texcoord);

	if (albedo.a < 0.1) discard;

	albedoData = albedo;
}
