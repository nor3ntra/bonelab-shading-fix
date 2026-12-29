# Shader integration design

## Current prototype

`src/Shaders/SpecularOcclusion.hlsl` contains standalone math only. It is
not yet wired into LitMAS and is not a drop-in patch for the shipped game.

The function is intended to multiply only the reflection-probe (and SSR
fallback, if present) specular contribution. It must not darken diffuse
lighting or emission. The existing horizon-occlusion term should remain active.

## Inputs and units

| Input | Meaning | Required convention |
| --- | --- | --- |
| `noV` | Surface normal/view cosine | Saturated [0, 1] |
| `materialAO` | Ambient/material visibility | 1 = unoccluded |
| `roughness` | Perceptual roughness | [0, 1] |
| `localDiffuse` | Local baked/SH diffuse estimate | Linear RGB |
| `probeDiffuse` | Broad ambient level represented by the probe | Linear RGB, same exposure/units as localDiffuse |
| `bakedLightStrength` | Strength of baked-light normalisation | 0 disables it |
| `aoStrength` | Strength of AO-based specular occlusion | 0 disables it |

The baked-light ratio is only meaningful when local and probe lighting use
compatible units and exposure. The game-side integration must verify this
before enabling the term by default. In particular, do not feed gamma-space
colour or a tone-mapped screen colour into either input.

## Integration point

1. Identify the exact shader used by the target M4 renderer at runtime.
2. Confirm that the shader is the BONELAB-era LitMAS variant and that the
   matching URP source branch is correct.
3. Locate the reflection-probe specular term and the SSR fallback path.
4. Apply `BonelabGetSpecularOcclusion` to those specular terms only.
5. Keep the existing horizon term and final material AO behaviour intact.
6. Compile every required keyword variant in Unity 2021.3.16f1 and compare
   with the unmodified shader in headset.

## Why not blindly copy the newer SLZ implementation?

The newer branch's baked-light curve is a useful reference, but its response
is weak outside near-black diffuse values. This prototype exposes a separate
strength control and uses a local/probe ratio instead. This is an experiment,
not a claim that the ratio is calibrated for BONELAB; in-game lighting units
must be checked first.

## Validation cases

- Strengths 0, 0.5, 1, and 2 in a dim room and a bright room.
- Material AO at 0, 0.5, and 1.
- Roughness at 0.05, 0.5, and 1.
- Probe estimate near zero (must remain finite).
- Emissive LitMAS material (emission must not be darkened).
- SSR enabled and disabled.
- A non-LitMAS shader (must remain untouched).
