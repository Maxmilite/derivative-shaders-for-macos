
#include "/lib/Head/Common.inc"

#ifdef GI_ENABLED
	#include "/program/Shadow/Shadow.frag"
#else
	/* DRAWBUFFERS: */

	in vec2 texcoord;

	uniform sampler2D tex;

	void main() {
		if (texture(tex, texcoord).a < 0.1) discard;
	}
#endif
