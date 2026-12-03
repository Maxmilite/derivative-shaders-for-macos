
#include "/lib/Head/Common.inc"

#ifdef GI_ENABLED
	#include "/program/Shadow/Shadow.frag"
#else
	/* DRAWBUFFERS: */
	void main() {}
#endif
