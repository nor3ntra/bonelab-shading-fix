# BONELAB specular occlusion: current handoff

Last updated 2026-12-29.

## Goal

Attenuate environment-probe and SSR reflections where material/screen AO indicates occluded directions, while retaining direct-light highlights and authored material roughness. The motivating example is an M4 whose shaded creases and cavities should not reflect like fully exposed surfaces. This AO-based effect is not a generic darkness multiplier.

Owner-provided environment notes:
- BONELAB uses Unity 2021.3.16f1 (not independently checked against the installed executable).
- Windows PCVR via Virtual Desktop.
- AMD GPU and Quest headset.
- The graphics API and render pipeline are not yet verified from the game process.

## Implemented in this repository

- src/Shaders/SpecularOcclusion.hlsl implements view- and roughness-aware material-AO specular occlusion. It affects environment probes and SSR only; direct-light specular, diffuse, and authored material roughness are preserved.
- scripts/prepare_unity_project.py downloads the pinned SLZ Custom-URP BONELAB revision, patches the normal and SSR lighting paths, and prepares a local Unity project. It validates the upstream package name and writes the correct `file:../../External/Custom-URP` local dependency relative to `UnityProject/Packages`.
- UnityProject/Assets/BonelabSpecularOcclusion/Editor/BuildAssetBundle.cs builds the renamed LitMAS shader assets into a Windows AssetBundle and creates a common-keyword ShaderVariantCollection.
- src/Mod/BonelabSpecularOcclusion.csproj targets net6.0 and references the user's generated MelonLoader IL2CPP assemblies.
- src/Mod/BonelabSpecularOcclusionMod.cs loads the bundle, sets global shader controls, replaces matching SLZ/LitMAS material shaders, scans for later-created renderers, logs discovered shader names, and provides an F8 toggle.
- scripts/build.ps1 performs source preparation, managed compilation, Unity AssetBundle building, and deployment. The Unity stage runs in normal Editor mode rather than `-batchmode`, so a Hub-activated Personal license does not need to satisfy the separate headless entitlement check; the Editor window opens during the build.

## Source revision and integration sites

The source patch uses StressLevelZero/Custom-URP commit:

f57d7bd6b76259150c1074f45bf0356ceae1a413

This is the BONELAB branch identified during the initial investigation. The actual revision used by the shipped game remains unverified.

The patcher changes:
- ShaderLibrary/SLZLighting.hlsl: SLZImageBasedSpecular and SLZPBRFragment.
- ShaderLibrary/SLZLightingSSR.hlsl: SLZImageBasedSpecularSSR and SLZPBRFragmentSSR.

The mod copies only LitMAS*.shader assets and their include trees into the generated Unity project's Assets folder. Third-party shader source is fetched at build time and is not committed into this repository. See THIRD_PARTY_NOTICES.md.

## Build prerequisites

Required on the owner's Windows PC:
- BONELAB with MelonLoader installed.
- One successful BONELAB launch after MelonLoader installation, so MelonLoader/Il2CppAssemblies exists.
- Unity Editor 2021.3.16f1.
- .NET 6 SDK, Python 3.10 or newer, Git, and PowerShell.

Build/deploy command from the repository root:

    .\scripts\build.ps1 -UnityEditorPath "C:\Program Files\Unity\Hub\Editor\2021.3.16f1\Editor\Unity.exe"

The build script defaults directly to the reported game folder at `C:\Program Files\Meta Horizon\Software\Software\stress-level-zero-inc-bonelab` and checks it for `BONELAB_Oculus_Windows64.exe`. If the game is installed elsewhere, pass the exact game folder containing `BONELAB_Oculus_Windows64.exe`, or a Meta library root, with `-BonelabDir`. The Unity Editor path must still match your local installation. The build script deploys:
- Mods/BonelabSpecularOcclusion.dll
- Mods/BonelabSpecularOcclusion/bonelab-specular-occlusion

Build outputs remain under Build/.

## Not yet verified

The current tool environment does not have Unity Editor, the owner's BONELAB install, or the generated game assemblies. Therefore none of the following has been verified yet:
- .NET build of the mod against the owner's actual MelonLoader/Il2CppAssemblies.
- Unity import/compilation of the modified shader assets.
- Windows AssetBundle build and runtime bundle load.
- The shipped render pipeline and graphics API.
- Whether the M4 uses SLZ/LitMAS/LitMAS Opaque or any other shader in the copied LitMAS set.
- Whether the AssetBundle replacement shader compiles all required variants on the target installation.
- In-headset image quality, performance, or F8 comparison.

## First in-game validation run

After build and launch, inspect MelonLoader/Logs:
1. Confirm the logged Unity version and graphics API.
2. Confirm the logged pipeline is a Scriptable Render Pipeline / URP rather than Built-in.
3. Confirm the bundle loaded replacement LitMAS shaders and warmed the variants.
4. Confirm at least one material is reported patched.
5. If no material is patched, send the logged "Observed renderer shader" names. That identifies whether the M4 is using a different shader family.
6. Compare F8 disabled/enabled in the same dim location. Capture the M4, then repeat in a bright room to catch over-occlusion.

Do not infer successful operation solely from the DLL loading. A visible change to the M4 is the acceptance test.

## Tuning notes

`SpecularOcclusionStrength` blends from the original SLZ AO attenuation to a view/roughness-aware specular-AO approximation. The patch preserves SLZ's original `min(screenAO, materialAO)` composition when strength is zero; it does not divide the combined AO value to infer screen AO. Direct-light highlights, diffuse lighting, and material roughness are unchanged. All five copied LitMAS shader variants share the effect. Other shader families still require separate shader integration.

If the game uses a different Unity version, pipeline, or shader family, adjust the source strategy before attempting binary shader patching. Do not assume that changing HLSL alone changes shaders already compiled into the game.
