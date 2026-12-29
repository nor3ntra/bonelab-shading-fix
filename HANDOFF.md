# BONELAB specular occlusion: handoff

Written 2026-12-29. Read this before doing any work in this repo.

## Goal

The owner wants specular occlusion modded into BONELAB (Unity **2021.3.16f1**, per the owner).
Symptom, from an in-headset screenshot: an M4 held in a dim room shows reflections on the gun
(edges, rail, receiver, stock) that should not be there, because the surroundings should block them.
The screenshot is from Virtual Desktop; the owner has an AMD GPU and a Quest headset
(so assume PCVR / D3D11, not verified).

## Status

Done:
- Repo was empty at the start. This file is the first content.
- Read Stress Level Zero's public rendering source (findings below).

Not done: no shader code, no mod code, nothing built, nothing tested in game.

## Findings

### Sources
- https://github.com/StressLevelZero has 10 public repos. The relevant ones:
  `Custom-URP`, `Custom-RenderPipelineCore`, `SLZ-Rendering`, `MarrowSDK`.
- `Custom-URP` has 12 branches. Two matter:
  - `Bonelab`: commit `f57d7bd`, 2023-01-20, URP package `8148.0.3-1`.
  - `master`: commit `be8f55d`, 2024-09-25, package `8148.0.7-5`.
- Which of these the shipped game was built from is **not verified**.

### Where the shaders are
- `Bonelab` branch: `ModResources/SLZShaders~/LitMAS*.shader`,
  lighting injected from `LitMASInclude/ShaderInjector/*Forward.hlsl`.
- `master`: `Shaders/LitMAS/`.
- Shared lighting: `ShaderLibrary/SLZLighting.hlsl` and `SLZLightingSSR.hlsl`.
- Shader name of the main one: `SLZ/LitMAS/LitMAS Opaque`.
  Whether the M4 uses it is **not verified**.
- LitMAS texture packing: R = metallic, G = AO, B = smoothness.

### Current behaviour, `Bonelab` branch
- `SLZImageBasedSpecular` samples the reflection probe with occlusion `1.0`.
- The only darkening of probe specular: SSAO (if enabled), a horizon term
  (`SLZSpecularHorizonOcclusion`), and the material AO, multiplied over the whole
  lit result at the end of `SLZPBRFragment`.
- Nothing ties the probe's brightness to the local baked lighting.
  This is the likely cause of the symptom.

### Current behaviour, `master` branch
SLZ added specular occlusion later, in both the plain and SSR paths:

```hlsl
// SLZExtentions.hlsl
real3 BakedLightingToSpecularOcclusion(real3 diffuse)
{
    return saturate(1.0 - exp2(diffuse * -40));
}
```

- Used as `probe * BakedLightingToSpecularOcclusion(diffuse)`.
- Also uses `GetSpecularOcclusionFromAmbientOcclusion(NoV, occlusion, roughness)`
  (from `Custom-RenderPipelineCore/ShaderLibrary/CommonLighting.hlsl`).
- Caveat (arithmetic, not tested in game): the curve only bites in near-black.
  diffuse 0.02 gives 0.43, 0.05 gives 0.75, 0.1 gives 0.94.
  A straight port may barely change a dim scene like the screenshot.

### Conflict to resolve
The owner earlier said BONELAB uses the built-in render pipeline, and a summary of the
MarrowSDK ProjectSetup wiki page said the same. SLZ's source is a **URP fork**, and the
owner now says "custom pipeline". Check the game's files before relying on either.

## Proposed approach (not yet implemented)

### Occlusion term
Multiply probe (and SSR fallback) specular by:
1. Material AO term: `GetSpecularOcclusionFromAmbientOcclusion`.
2. Probe normalisation: `saturate(lum(local SH/lightmap diffuse) / lum(probe at its blurriest mip))`,
   with an adjustable strength. This darkens reflections when the object is much darker
   than what the probe captured. Units need checking in game.
3. Keep the existing horizon term.

### Delivery
The game ships compiled shaders, so editing HLSL alone changes nothing. Planned route:
1. Unity 2021.3.16f1 project with the SLZ URP package; patched copies of the LitMAS shaders.
2. Editor script that builds them into an AssetBundle, with the needed keyword variants.
3. MelonLoader mod (BONELAB is IL2CPP) that loads the bundle and swaps `material.shader`
   by shader name, including on newly spawned objects.

Fallback if rebuilt shaders do not match the shipped ones: patch the compiled D3D11
shader bytecode. Much harder; not investigated.

## To do
- [ ] Confirm render pipeline, graphics API and the M4's shader name from the game
      (the mod can log these).
- [ ] Decide which SLZ branch matches the shipped shaders.
- [ ] Write the patched lighting function and LitMAS changes.
- [ ] Compile-check the HLSL.
- [ ] Write the AssetBundle build script.
- [ ] Write the MelonLoader mod (load, swap, strength setting, on/off toggle for comparison).
- [ ] Build instructions for the owner.
- [ ] Owner: build the bundle in Unity, build the DLL against their game's
      `MelonLoader/Il2CppAssemblies`, test in headset.

## Constraints
- The cloud workspace has no Unity Editor and no game files, so bundle building and
  in-game testing have to happen on the owner's PC.
- Check the license of SLZ / Unity files before committing copies of them here.
