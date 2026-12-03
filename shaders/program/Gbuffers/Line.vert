
in vec3 vaPosition;
in vec4 vaColor;
in vec3 vaNormal;

uniform mat4 modelViewMatrix;
uniform mat4 projectionMatrix;
uniform float viewWidth;
uniform float viewHeight;
uniform vec2 taaOffset;
uniform vec2 renderUVScale;

flat out vec4 tint;

#include "/Settings.glsl"

void main() {
	const float VIEW_SHRINK = 1.0 - (1.0 / 256.0);
	const mat4 VIEW_SCALE = mat4(
		VIEW_SHRINK, 0.0, 0.0, 0.0,
		0.0, VIEW_SHRINK, 0.0, 0.0,
		0.0, 0.0, VIEW_SHRINK, 0.0,
		0.0, 0.0, 0.0, 1.0
	);

	vec4 linePosStart = projectionMatrix * (VIEW_SCALE * (modelViewMatrix * vec4(vaPosition, 1.0)));
	vec4 linePosEnd   = projectionMatrix * (VIEW_SCALE * (modelViewMatrix * vec4(vaPosition + vaNormal, 1.0)));

	vec3 ndc1 = linePosStart.xyz / linePosStart.w;
	vec3 ndc2 = linePosEnd.xyz / linePosEnd.w;

	vec2 resolution = vec2(viewWidth, viewHeight);
	vec2 lineDir = (ndc2.xy - ndc1.xy) * resolution;
	float dirLenSq = dot(lineDir, lineDir);
	vec2 lineScreenDirection = dirLenSq > 1e-8 ? lineDir * inversesqrt(dirLenSq) : vec2(1.0, 0.0);
	vec2 lineOffset = vec2(-lineScreenDirection.y, lineScreenDirection.x) * 2.5 / resolution;
	if (lineOffset.x < 0.0) lineOffset *= -1.0;

	if (gl_VertexID % 2 == 0) {
		gl_Position = vec4((ndc1 + vec3(lineOffset, 0.0)) * linePosStart.w, linePosStart.w);
	} else {
		gl_Position = vec4((ndc1 - vec3(lineOffset, 0.0)) * linePosStart.w, linePosStart.w);
	}

	#ifdef TAA_ENABLED
		gl_Position.xy += taaOffset * gl_Position.w;
	#endif
	#if RENDER_SCALE < 100
		gl_Position.xy = gl_Position.xy * renderUVScale - (1.0 - renderUVScale) * gl_Position.w;
	#endif

	tint = vaColor;
}
