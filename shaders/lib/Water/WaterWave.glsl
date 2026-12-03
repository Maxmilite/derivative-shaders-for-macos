
float textureSmooth(in vec2 coord) {
	coord += 0.5f;

	vec2 whole = floor(coord);
	vec2 part  = curve(coord - whole);

	coord = whole + part - 0.5f;

	return texture(noisetex, coord * rcp(256.0)).x;
}

float WaterLodScale(in vec2 p) {
	vec2 dp = abs(dFdx(p) + dFdy(p));
	#if defined DISTANT_HORIZONS
		return 0.8 + dot(dp, vec2(2e2 / dhFarPlane));
	#else
		return 0.8 + dot(dp, vec2(80.0 / far));
	#endif
}

float WaterHeightRaw(in vec2 p, in float lodScale) {
	float wavesTime = frameTimeCounter * 1.2 * WATER_WAVE_SPEED;
	p.y *= 0.8;

	float wave = textureSmooth((p + vec2(0.0, p.x - wavesTime)) * 0.8);
	wave += textureSmooth((p - vec2(-wavesTime, p.x)) * 1.6) * 0.5;
	wave += textureSmooth((p + vec2(wavesTime * 0.6, p.x - wavesTime)) * 2.4) * 0.2;

	return wave * (1.0588235 / lodScale);
}

float WaterHeightFast(in vec2 p, in float lodScale) {
	float wavesTime = frameTimeCounter * 1.2 * WATER_WAVE_SPEED;
	p.y *= 0.8;

	float wave = textureSmooth((p + vec2(0.0, p.x - wavesTime)) * 0.8);
	wave += textureSmooth((p - vec2(-wavesTime, p.x)) * 1.6) * 0.5;

	return wave * (1.2 / lodScale);
}

float WaterHeight(in vec2 p) {
	return WaterHeightRaw(p, WaterLodScale(p));
}

vec3 GetWavesNormal(in vec2 position) {
	float lodScale    = WaterLodScale(position);
	float wavesCenter = WaterHeightRaw(position, lodScale);
	float wavesLeft   = WaterHeightRaw(position + vec2(0.04, 0.0), lodScale);
	float wavesUp     = WaterHeightRaw(position + vec2(0.0, 0.04), lodScale);

	vec2 wavesNormal = vec2(wavesCenter - wavesLeft, wavesCenter - wavesUp);

	return normalize(vec3(wavesNormal * WATER_WAVE_HEIGHT, 0.5));
}

vec3 GetWavesNormalCaustics(in vec2 position) {
	float lodScale = WaterLodScale(position);
	float wavesTime = frameTimeCounter * 1.2 * WATER_WAVE_SPEED;
	vec2 p = vec2(position.x, position.y * 0.8);
	const float invNoise = 0.8 / 256.0;
	vec2 base = (p + vec2(0.0, p.x - wavesTime)) * invNoise;
	float c = texture(noisetex, base).x;
	float l = texture(noisetex, base + vec2(0.04, 0.04) * invNoise).x;
	float u = texture(noisetex, base + vec2(0.0, 0.032) * invNoise).x;
	vec2 wavesNormal = vec2(c - l, c - u) * (1.8 / lodScale);
	return normalize(vec3(wavesNormal * WATER_WAVE_HEIGHT, 0.5));
}

vec3 GetWavesNormalFast(in vec2 position) {
	float lodScale    = WaterLodScale(position);
	float wavesCenter = WaterHeightFast(position, lodScale);
	float wavesLeft   = WaterHeightFast(position + vec2(0.04, 0.0), lodScale);
	float wavesUp     = WaterHeightFast(position + vec2(0.0, 0.04), lodScale);

	vec2 wavesNormal = vec2(wavesCenter - wavesLeft, wavesCenter - wavesUp);

	return normalize(vec3(wavesNormal * WATER_WAVE_HEIGHT, 0.5));
}
