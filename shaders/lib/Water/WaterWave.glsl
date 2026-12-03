
float textureSmooth(in vec2 coord) {
	coord += 0.5f;

	vec2 whole = floor(coord);
	vec2 part  = curve(coord - whole);

	coord = whole + part - 0.5f;

	return texture(noisetex, coord * rcp(256.0)).x;
}

#if WATER_WAVE_STYLE == 1

// SEUS-style C3-smooth analytic 2D Simplex trochoidal water waves (optimized zero-trig hash):
// Triangular lattice => zero straight grid creases, crisp organic SEUS wave crests.

vec2 WaterHashGrad(in vec2 p) {
	vec2 ip = mod(p, 256.0);
	vec3 p3 = fract(vec3(ip.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy) * 2.0 - 1.0;
}

// Returns vec3(value in [-1, 1], dVal/dx, dVal/dy)
vec3 WaterSimplexGrad(in vec2 p) {
	const float K1 = 0.3660254037844386; // (sqrt(3) - 1) / 2
	const float K2 = 0.2113248654051871; // (3 - sqrt(3)) / 6

	vec2 i = floor(p + (p.x + p.y) * K1);
	vec2 a = p - i + (i.x + i.y) * K2;
	vec2 o = step(a.yx, a.xy);
	vec2 b = a - o + K2;
	vec2 c = a - 1.0 + 2.0 * K2;

	vec2 g0 = WaterHashGrad(i);
	vec2 g1 = WaterHashGrad(i + o);
	vec2 g2 = WaterHashGrad(i + 1.0);

	vec3 m = max(0.5 - vec3(dot(a, a), dot(b, b), dot(c, c)), 0.0);
	vec3 m2 = m * m;
	vec3 m3 = m2 * m;
	vec3 m4 = m2 * m2;

	vec3 d = vec3(dot(g0, a), dot(g1, b), dot(g2, c));

	float val = 70.0 * dot(m4, d);
	vec2 grad = 70.0 * (
		m4.x * g0 - 8.0 * m3.x * d.x * a +
		m4.y * g1 - 8.0 * m3.y * d.y * b +
		m4.z * g2 - 8.0 * m3.z * d.z * c
	);
	return vec3(val, grad);
}

vec3 WaterWaveOctave(in vec2 p, in mat2 basis, in vec2 offset) {
	vec3 ng = WaterSimplexGrad(basis * p + offset);
	float n = ng.x;

	float e = exp(1.25 * n);
	float de = 1.25 * e;
	float rDen = sqrt(n * n + 0.11);
	float r = 1.0 - rDen;
	float dr = -n / rDen;

	float w = e * 0.62 + r * 0.38;
	float dw = de * 0.62 + dr * 0.38;

	vec2 worldGrad = (dw * ng.yz) * basis;
	return vec3(w, worldGrad);
}

float WaterLodScale(in vec2 p) {
	vec2 dp = abs(dFdx(p) + dFdy(p));
	#if defined DISTANT_HORIZONS
		return 0.8 + dot(dp, vec2(2e2 / dhFarPlane));
	#else
		return 0.8 + dot(dp, vec2(80.0 / far));
	#endif
}

// Fast 2-tap textureSmooth parallax heightfield even in SEUS mode (saves ~14x simplex evals/px)
float WaterHeightFast(in vec2 p, in float lodScale) {
	float wavesTime = frameTimeCounter * 1.2 * WATER_WAVE_SPEED;
	p.y *= 0.8;

	float wave = textureSmooth((p + vec2(0.0, p.x - wavesTime)) * 0.8);
	wave += textureSmooth((p - vec2(-wavesTime, p.x)) * 1.6) * 0.5;

	return wave * (1.2 / lodScale);
}

float WaterHeight(in vec2 p) {
	return WaterHeightFast(p, WaterLodScale(p));
}

vec3 GetWavesNormal(in vec2 position) {
	float t = frameTimeCounter * 1.15 * WATER_WAVE_SPEED;
	float fp = clamp(max(length(dFdx(position)), length(dFdy(position))), 0.004, 4.0) * 1.15;

	const mat2 b0 = mat2( 0.44,  0.32, -0.16,  0.88);
	const mat2 b1 = mat2( 0.74, -1.12,  0.56,  1.48);
	const mat2 b2 = mat2( 1.08,  2.55, -1.40,  1.96);
	const mat2 b3 = mat2(-1.50, -5.05,  2.95, -2.60);

	float aa0 = exp(-(0.85 * fp) * (0.85 * fp));
	vec3 o0 = WaterWaveOctave(position, b0, vec2(0.15, -0.52) * t);
	vec2 grad = o0.yz * aa0;
	vec2 wp = position - o0.yz * (0.075 * aa0);

	float aa1 = exp(-(1.75 * fp) * (1.75 * fp));
	vec2 g1 = vec2(0.0);
	if (aa1 > 0.01) {
		vec3 o1 = WaterWaveOctave(wp, b1, vec2(-0.42, 0.68) * t);
		g1 = o1.yz;
		grad += g1 * (0.56 * aa1);
	}

	float aa2 = exp(-(3.50 * fp) * (3.50 * fp));
	if (aa2 > 0.01) {
		vec2 wp2 = wp - g1 * (0.028 * aa1);
		vec3 o2 = WaterWaveOctave(wp2, b2, vec2(0.78, -0.58) * t);
		grad += o2.yz * (0.28 * aa2);
	}

	float aa3 = exp(-(6.80 * fp) * (6.80 * fp));
	if (aa3 > 0.01) {
		vec3 o3 = WaterWaveOctave(wp, b3, vec2(-1.10, -0.88) * t);
		grad += o3.yz * (0.14 * aa3);
	}

	return normalize(vec3(-grad * (0.044 * WATER_WAVE_HEIGHT), 1.0));
}

vec3 GetWavesNormalCaustics(in vec2 position) {
	float t = frameTimeCounter * 1.15 * WATER_WAVE_SPEED;

	const mat2 b0 = mat2( 0.44,  0.32, -0.16,  0.88);
	const mat2 b1 = mat2( 0.74, -1.12,  0.56,  1.48);

	vec3 o0 = WaterWaveOctave(position, b0, vec2(0.15, -0.52) * t);
	vec2 wp = position - o0.yz * 0.075;
	vec3 o1 = WaterWaveOctave(wp, b1, vec2(-0.42, 0.68) * t);

	vec2 grad = o0.yz + o1.yz * 0.56;
	return normalize(vec3(-grad * (0.055 * WATER_WAVE_HEIGHT), 1.0));
}

vec3 GetWavesNormalFast(in vec2 position) {
	float t = frameTimeCounter * 1.15 * WATER_WAVE_SPEED;
	float fp = clamp(max(length(dFdx(position)), length(dFdy(position))), 0.004, 4.0) * 1.15;

	const mat2 b0 = mat2( 0.44,  0.32, -0.16,  0.88);
	const mat2 b1 = mat2( 0.74, -1.12,  0.56,  1.48);

	float aa0 = exp(-(0.85 * fp) * (0.85 * fp));
	vec3 o0 = WaterWaveOctave(position, b0, vec2(0.15, -0.52) * t);
	vec2 grad = o0.yz * aa0;
	vec2 wp = position - o0.yz * (0.075 * aa0);

	float aa1 = exp(-(1.75 * fp) * (1.75 * fp));
	if (aa1 > 0.01) {
		vec3 o1 = WaterWaveOctave(wp, b1, vec2(-0.42, 0.68) * t);
		grad += o1.yz * (0.56 * aa1);
	}

	return normalize(vec3(-grad * (0.044 * WATER_WAVE_HEIGHT), 1.0));
}

#else

// Classic Derivative 3-octave smooth water waves (default: fast, zero grid lines, best FPS)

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

#endif
