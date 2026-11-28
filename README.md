# Derivative for macOS

**An unofficial macOS / Apple Silicon port of [Derivative](https://download.minegraph.cn/derivative/) by HaringPro.**

Derivative is an Iris shaderpack built around a precomputed-atmosphere sky model, raymarched volumetric clouds, volumetric fog and light, screen-space reflections, SSAO, coloured soft shadows and a full HDR post chain.

Upstream targets desktop OpenGL 4.5+ with compute shaders and SSBOs. macOS exposes **OpenGL 4.1 at most** (emulated on top of Metal), so the pack does not compile there at all. This repository is the pack rewritten to run inside that ceiling — same look, same settings, same pipeline order, no visual downgrade that was avoidable.

<img src="image/noon.jpg" width="100%">

---

## Status

Tested on **Apple M5 / macOS, Metal GL driver `4.1 Metal - 90.5`**, Minecraft 26.3 (Fabric) + Iris 1.11.7.

| | |
|---|---|
| Compiles & renders | ✅ every program in the pack |
| Sky / atmosphere (Bruneton LUT) | ✅ |
| Volumetric clouds | ✅ |
| Volumetric fog + volumetric light | ✅ |
| Water: refraction, caustics, fog, reflections | ✅ |
| Screen-space reflections | ✅ |
| SSAO + bilateral upsample | ✅ |
| Shadows, soft shadows, coloured shadows | ✅ bilinear PCF emulated in shader |
| TAA, bloom, exposure, colour grading | ✅ |
| Iris settings screen | ✅ all upstream options present |
| Auto-exposure eye adaptation | ⚠️ works, but **instantaneous** (no temporal smoothing) |
| Depth of field | ⚠️ compiles; focus smoothing unsupported (off by default) |
| Compute-based upscalers (FSR/TSR) | ❌ no compute on macOS |
| Distant Horizons path | ⚠️ untested |

## Requirements

- macOS on **Apple Silicon** (Intel Macs are not tested; they often stop at GL 4.1 with different driver quirks)
- **Minecraft 26.3** + **Fabric Loader 0.20.1**
- **Iris 1.11.7** (Sodium strongly recommended)
- OpenGL 4.1 core — that is the hard ceiling of macOS, not a choice

## Installation

1. Install Iris for your Minecraft version.
2. Copy this folder (or a zip of it) into your shaderpacks directory:
   `~/Library/Application Support/minecraft/shaderpacks/`
3. In game: `Options → Video Settings → Shader Packs → Derivative for macOS`.

The pack ships as a plain directory; the `shaders/` folder must sit directly inside the pack folder.

## Performance

Measured on an M5, noon, clear weather, fixed camera. Frame cost is almost perfectly linear in
pixel count, with a large fixed floor:

```
frame_time ≈ 16 ms (geometry + shadow pass + per-pass overhead) + 8.35 ms per megapixel
```

| Internal resolution | Pixels | Frame time | fps |
|---|---|---|---|
| 2940×1588 (Retina window 1470×794) | 4.67 Mpx | 55 ms | 16 |
| 1920×1080 (window 960×540) | 2.07 Mpx | 33 ms | 30 |
| 1470×794 (window 735×397) | 1.17 Mpx | 25 ms | 40 |

Vanilla Minecraft (no shader pack) is ~150 fps in the same window. Note that 60 fps is unreachable
at Retina resolution regardless of shader tuning — the 16 ms fixed cost alone caps it.

**This branch ships a performance-oriented default** (≈ 2× the original fps at equal resolution):

| Change | Costs |
|---|---|
| `SSAO_ENABLED` off | contact shadows / corner darkening |
| `BLOOM_ENABLED` + `BLOOMY_FOG` off | glow around bright highlights |
| `shadowEntities` / `shadowBlockEntities` = false | mobs, items, chests cast no shadow (the player still does) |
| `shadowDistance` 192 → 128 | shadows end 128 blocks out (but 16 texel/block instead of 10.7 — **sharper** near the camera) |

Restore full quality: uncomment the three `#define`s in `shaders/Settings.glsl` and set
`shadowEntities = true` in `shaders/shaders.properties`.

Further levers, measured:

| Lever | Saves | Costs |
|---|---|---|
| `shadowDistance` 128 → 96 | ~2 ms | no shadows past 96 blocks |
| `PCF_SAMPLES` 16 → 4 | ~5 ms | noisier penumbra |
| `VOLUMETRIC_LIGHT` / `VOLUMETRIC_FOG` off | ~4.6 ms | no light shafts, no fog scattering |
| `TAA_ENABLED` off | ~2 ms | aliasing, shadow noise visible |
| `shadowMapResolution` 2048 → 1024 | ~0.8 ms | not worth it |

Per-pass breakdown at Retina resolution (`dev/glprof.sh`, 32 passes total):

| Pass | ms | Share |
|---|---|---|
| final (presentation, not shading) | 12.6 | 19% |
| deferred5 (main lighting, ~half is PCF) | 7.1 | 11% |
| Shadow Terrain solid | 7.0 | 11% |
| Terrain solid | 4.1 | 6% |
| composite15 (grade/tonemap) | 3.4 | 5% |
| Clear textures (Iris depth copy) | 3.1 | 5% |
| deferred2 (SSAO) | 3.0 | 5% |

The shadow pass is geometry-bound, not fill-bound: halving `shadowMapResolution` buys 8% of that
pass, halving the shadow *distance* buys 35%.

## Screenshots

| Noon | Sunset | Midnight |
|---|---|---|
| <img src="image/noon.jpg"> | <img src="image/sunset.jpg"> | <img src="image/midnight.jpg"> |

## What had to change

Everything below is a workaround for a specific behaviour of Apple's GL-on-Metal driver, discovered by bisecting the pack against a custom operator-test shaderpack. None of it changes the author's maths.

### Language / compile level

| Upstream | macOS 4.1 | Why |
|---|---|---|
| `#version 450` | `#version 410` | hard ceiling |
| compute shaders (`SpatialFilter.comp`, `ReflectionFilter.comp`, …) | fragment-shader ports | no compute in 4.1 |
| SSBOs, `imageLoad/Store` | removed / buffer permutations | not available |
| `in const float x` | `const float x` (parameter order) | Apple requires qualifier order |
| `const float k = f(otherConst)` inside functions | plain locals | Apple rejects non-constant initialisers |
| global initialised from `gl_FragCoord` / uniforms | lazily initialised on first use | **Apple's linker SIGSEGVs** on it |
| `flat out mat3` written component-wise | written as a whole | driver miscompiles partial writes |
| `frexp()` | `ldexp()` / manual | not implemented by Apple |

### Driver bugs worked around

1. **`sampler2DShadow` hardware comparison always returns 0.** The whole scene was classified as shadowed. Replaced with manual depth comparison, including a 2×2 bilinear blend to reproduce the hardware PCF filtering quality.
2. **Vertex-shader reads of render targets are unreliable** (return 0). Auto-exposure used to be computed in a vertex shader and read `colortex4` — it now runs in a fragment stage, once per frame on a single pixel, with strided point sampling instead of a mip fetch (colortex has no mipmaps anyway).
3. **Same-pass read/write of a colour buffer returns stale data.** Upstream reads last frame's exposure from `colortex5.a` while writing `colortex5` in the same pass. That feedback is what gives eye adaptation its smoothing; it cannot be reproduced without an extra buffer, so exposure adapts instantly.
4. **Buffer format directives** are only honoured by Iris when written as `const int colortexNFormat = …;` **inside a multi-line block comment, on its own line**. A missing `const` silently downgrades every render target to RGBA8, which clamps the whole HDR pipeline to `[0,1]` — a bug that looks like a colour/tone-mapping problem, not a format problem.

## Repository layout

```
shaders/                the shaderpack itself
  program/              deferred / composite / post programs
  world0/ world-1/ world1/  per-dimension entry points
  lib/                  shared GLSL (atmosphere, lighting, post, …)
  texture/              LUTs (atmosphere, noise)
  Settings.glsl         user-facing options
  shaders.properties    Iris/OF directives
image/                  screenshots
```

## Credits

- **HaringPro** — author of the original [Derivative](https://download.minegraph.cn/derivative/). This is a port of his work, not my own shaderpack.
- Original thanks, preserved from upstream: qwertyuiop (moyongxin), GeForceLegend — technical guidance; Yi-Meng, factorization — promotion.
- Port, Apple driver workarounds and testing: [@Maxmilite](https://github.com/Maxmilite).

## License

**Derivative is licensed "All Rights Reserved", © 2024 HaringPro** (see `LICENSE`). This repository is a modified copy of that work, so it inherits those terms: redistribution, modification and re-upload require the original author's permission.

This port is published for personal and community use on macOS. If you are the author and want it taken down or relicensed, open an issue and it will be handled immediately.

---

## 中文说明

这是把 **HaringPro 的 Derivative 光影包移植到 macOS** 的版本（非官方）。

原版依赖 OpenGL 4.5+ 的 compute shader 与 SSBO，而 macOS 最高只提供 **OpenGL 4.1**（跑在 Metal 之上），原包在 Mac 上完全无法编译。这个仓库把整包降到 4.1 之内重写：管线顺序、作者的大气散射/体积云/体积光算法、设置项全部保留，只改动"Apple 驱动做不到"的部分。

**已验证可用**：天空与大气 LUT、体积云、体积雾与体积光、水面折射/焦散/反射/水下雾、SSR、SSAO 双边上采样、软阴影与彩色阴影、TAA、Bloom、自动曝光、色彩分级，以及 Iris 设置界面里的全部上游选项。

**已知损失**：

- 自动曝光的**时间平滑**（人眼适应过程）做不了——原作者在同一 pass 里读写同一缓冲取上一帧曝光，这在 Apple 驱动上拿到的是无效值，因此曝光变成瞬时响应；
- 景深（DOF）的对焦平滑同理，默认关闭；
- 依赖 compute 的 FSR/TSR 类升采样不可用。

**性能**：M5 / 2560×1440 / 默认设置约 10–25 fps（原版无光影约 150 fps），瓶颈在填充率。降低 `shadowMapResolution`、关闭 `VOLUMETRIC_LIGHT`/`VOLUMETRIC_FOG`、降低云质量收益最明显。

**安装**：把本目录放进 `~/Library/Application Support/minecraft/shaderpacks/`，然后在 Iris 的 Shader Packs 里选择即可。

**授权**：原包为 **All Rights Reserved（© 2024 HaringPro）**，本移植沿用该授权，转载/分发需获得原作者许可。
