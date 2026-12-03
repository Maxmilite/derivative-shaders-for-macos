// 2x1 forward pass: copies colortex10 (alt -> main) so FinalPassRenderer has ZERO SwapPasses.
layout(location = 0) out float aeStateForward;

/* RENDERTARGETS: 10 */

uniform sampler2D colortex10;

void main() {
	aeStateForward = texelFetch(colortex10, ivec2(gl_FragCoord.xy), 0).r;
}
