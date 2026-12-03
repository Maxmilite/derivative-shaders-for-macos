
#include "/lib/Surface/BRDF.glsl"

#define RAYTRACE_SAMPLES 12 // [4 8 12 16 24 32 48 64 128 256 512]
//#define REAL_SKY_REFLECTION

#define RAYTRACE_REFINEMENT // Improves ray trace quality by refining the rays with minimal performance overhead.
#define RAYTRACE_REFINEMENT_STEPS 3 // [2 3 4 5 6 7 8 9 10 12 14 16 18 20 22 24 26 28 30 32]

bool ScreenSpaceRayTrace(in vec3 viewPos, in vec3 viewDir, in float dither, in uint steps, inout vec3 rayPos) {
    float maxLength = 1.0 / steps;
    float minLength = length(screenPixelSize);
    ivec2 maxTexel = ivec2(screenSize) - 1;

    vec3 position = ViewToScreenSpace(viewDir * abs(viewPos.z) + viewPos);
    vec3 delta = position - rayPos;
    float deltaLenSq = dot(delta, delta);
    if (!(deltaLenSq > 1e-12)) return false;
    vec3 screenDir = delta * inversesqrt(deltaLenSq);
    float stepWeight = 1.0 / max(abs(screenDir.z), 1e-6);

    vec3 safeDir = mix(screenDir, vec3(1e-6), lessThan(abs(screenDir), vec3(1e-6)));
    float stepLength = minOf((step(0.0, safeDir) - rayPos) / safeDir) * rcp(steps);
    if (!(stepLength >= 0.0 && stepLength < 1e4)) return false;

    screenDir.xy *= screenSize;
    rayPos.xy *= screenSize;

    vec3 rayStep = screenDir * stepLength;
    rayPos += rayStep * dither + screenDir * minLength;

    float depthTolerance = max(abs(rayStep.z) * 3.0, 0.02 / sqr(viewPos.z)); // From DrDesten

    #ifdef REAL_SKY_REFLECTION
        bool hitSky = false;
    #endif
	bool hit = false;

    if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;
    float depth = texelFetch(depthtex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

    for (uint i = 0u; i < steps; ++i) {
        if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;
        if (rayPos.z >= 1.0) {
            #ifdef REAL_SKY_REFLECTION
                hitSky = true;
            #endif
            break;
        }

        stepLength = abs(depth - rayPos.z) * stepWeight;
        rayPos += screenDir * clamp(stepLength, minLength, maxLength);
        if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;

        depth = texelFetch(depthtex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

        if (depth < rayPos.z && abs(depthTolerance - (rayPos.z - depth)) < depthTolerance) {
			hit = true;
			break;
        }
    }

	if (!hit) return false;

    rayStep = screenDir * clamp(stepLength, minLength, maxLength);

    #ifdef RAYTRACE_REFINEMENT
        for (uint i = 0u; i < RAYTRACE_REFINEMENT_STEPS; ++i) {
            if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) break;

            rayStep *= 0.5;

            depth = texelFetch(depthtex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

            if (depth < rayPos.z && abs(depthTolerance - (rayPos.z - depth)) < depthTolerance) {
                rayPos -= rayStep;
            } else {
                rayPos += rayStep;
            }
        }
    #endif

    if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;

    #ifdef REAL_SKY_REFLECTION
        return depth - isEyeInWater >= 1.0 && hitSky; // Real sky reflection
    #else
        return depth < 1.0;
    #endif
}

#if defined DISTANT_HORIZONS
    bool ScreenSpaceRayTraceDH(in vec3 viewPos, in vec3 viewDir, in float dither, in uint steps, inout vec3 rayPos) {
        float maxLength = 1.0 / steps;
        float minLength = length(screenPixelSize);
        ivec2 maxTexel = ivec2(screenSize) - 1;

        vec3 position = ViewToScreenSpaceDH(viewDir * abs(viewPos.z) + viewPos);
        vec3 delta = position - rayPos;
        float deltaLenSq = dot(delta, delta);
        if (!(deltaLenSq > 1e-12)) return false;
        vec3 screenDir = delta * inversesqrt(deltaLenSq);
        float stepWeight = 1.0 / max(abs(screenDir.z), 1e-6);

        vec3 safeDir = mix(screenDir, vec3(1e-6), lessThan(abs(screenDir), vec3(1e-6)));
        float stepLength = minOf((step(0.0, safeDir) - rayPos) / safeDir) * rcp(steps);
        if (!(stepLength >= 0.0 && stepLength < 1e4)) return false;

        screenDir.xy *= screenSize;
        rayPos.xy *= screenSize;

        vec3 rayStep = screenDir * stepLength;
        rayPos += rayStep * dither + screenDir * minLength;

        float depthTolerance = max(abs(rayStep.z) * 3.0, 0.02 / sqr(viewPos.z)); // From DrDesten

        #ifdef REAL_SKY_REFLECTION
            bool hitSky = false;
        #endif
        bool hit = false;

        if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;
        float depth = texelFetch(dhDepthTex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

        for (uint i = 0u; i < steps; ++i) {
            if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;
            if (rayPos.z >= 1.0) {
                #ifdef REAL_SKY_REFLECTION
                    hitSky = true;
                #endif
                break;
            }

            stepLength = abs(depth - rayPos.z) * stepWeight;
            rayPos += screenDir * clamp(stepLength, minLength, maxLength);
            if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;

            depth = texelFetch(dhDepthTex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

            if (depth < rayPos.z && abs(depthTolerance - (rayPos.z - depth)) < depthTolerance) {
                hit = true;
                break;
            }
        }

        if (!hit) return false;

        rayStep = screenDir * clamp(stepLength, minLength, maxLength);

        #ifdef RAYTRACE_REFINEMENT
            for (uint i = 0u; i < RAYTRACE_REFINEMENT_STEPS; ++i) {
                if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) break;

                rayStep *= 0.5;

                depth = texelFetch(dhDepthTex1, clamp(ivec2(rayPos.xy), ivec2(0), maxTexel), 0).x;

                if (depth < rayPos.z && abs(depthTolerance - (rayPos.z - depth)) < depthTolerance) {
                    rayPos -= rayStep;
                } else {
                    rayPos += rayStep;
                }
            }
        #endif

        if (!(rayPos.x >= 0.0 && rayPos.x < screenSize.x && rayPos.y >= 0.0 && rayPos.y < screenSize.y)) return false;

        #ifdef REAL_SKY_REFLECTION
            return depth - isEyeInWater >= 1.0 && hitSky; // Real sky reflection
        #else
            return depth < 1.0;
        #endif
    }
#endif

/*
float SignExtract(in float x) {
    return uintBitsToFloat((floatBitsToUint(x) & 0x80000000u) | floatBitsToUint(1.0));
}

mat3 GetRotationMatrix(in vec3 from, in vec3 to) {
    float cosine = dot(from, to);

    float tmp = SignExtract(cosine);
        tmp = 1.0 / (tmp + cosine);

    vec3 axis = cross(to, from);
    vec3 tmpv = axis * tmp;

    return mat3(
        axis.x * tmpv.x + cosine, axis.x * tmpv.y - axis.z, axis.x * tmpv.z + axis.y,
        axis.y * tmpv.x + axis.z, axis.y * tmpv.y + cosine, axis.y * tmpv.z - axis.x,
        axis.z * tmpv.x - axis.y, axis.z * tmpv.y + axis.x, axis.z * tmpv.z + cosine
    );
}
*/

// https://ggx-research.github.io/publication/2023/06/09/publication-ggx.html
vec3 sampleGGXVNDF(in vec3 viewDir, in float roughness, in vec2 xy) {
    #define SPECULAR_TAIL_CLAMP

    #ifdef SPECULAR_TAIL_CLAMP
        xy.y = clamp(xy.y * 0.25, 1e-3, 0.25);
    #endif
    // Transform viewer direction to the hemisphere configuration
    viewDir = normalize(vec3(roughness * viewDir.xy, viewDir.z));

    // Sample a reflection direction off the hemisphere
    float phi = TAU * xy.x;
    float cosTheta = oneMinus(xy.y) * (1.0 + viewDir.z) - viewDir.z;
    float sinTheta = sqrt(saturate(1.0 - cosTheta * cosTheta));
    vec3 reflected = vec3(cossin(phi) * sinTheta, cosTheta);

    // Evaluate halfway direction
    // This gives the normal on the hemisphere
    vec3 halfway = reflected + viewDir;

    // Transform the halfway direction back to hemiellispoid configuation
    // This gives the final sampled normal
    return normalize(vec3(roughness * halfway.xy, halfway.z));
}
//#endif
