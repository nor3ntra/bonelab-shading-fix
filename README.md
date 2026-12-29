# BONELAB Specular Occlusion

A Windows PCVR MelonLoader mod prototype for applying view- and roughness-aware specular occlusion to indirect reflections on BONELAB LitMAS materials, while preserving direct-light highlights.

## What is implemented

- A source patch for the BONELAB-era SLZ URP lighting code.
- View- and roughness-aware ambient specular occlusion in the standard reflection-probe path.
- The same occlusion term in screen-space reflections and their reflection-probe fallback.
- Original diffuse lighting, material roughness, and direct-light GGX highlights are preserved.
- A Unity 2021.3.16f1 AssetBundle builder which includes renamed LitMAS shader assets and a ShaderVariantCollection.
- An IL2CPP MelonLoader mod which loads the AssetBundle and replaces matching SLZ/LitMAS/* materials, including materials found after startup.
- MelonPreferences for enable state, specular-occlusion strength, scan cadence, and toggle key.
- Runtime diagnostics for Unity version, render pipeline, graphics API, shader names seen, and successful material replacements.

## Build requirements

This repository does not contain BONELAB game files, Unity's editor, MelonLoader binaries, or the SLZ source package. The preparation script downloads the pinned SLZ source revision to External/Custom-URP at build time; it is not copied into this repository.

You need:

1. BONELAB for Windows with MelonLoader installed.
2. Launch BONELAB once after installing MelonLoader so MelonLoader/Il2CppAssemblies is generated.
3. Unity Editor 2021.3.16f1 installed.
4. .NET 6 SDK, Python 3.10 or newer, and Git available on PATH.
5. A Windows PowerShell session.

The Unity version above follows the owner's handoff note. Confirm it matches the installed game build before compiling. A mismatched Unity shader compiler/package revision can produce a bundle that loads but renders incorrectly.

## Build and deploy

From the repository root:

~~~powershell
Set-ExecutionPolicy -Scope Process Bypass
.\scripts\build.ps1 -UnityEditorPath "C:\Program Files\Unity\Hub\Editor\2021.3.16f1\Editor\Unity.exe"
~~~

The build script defaults directly to the reported BONELAB game folder at `C:\Program Files\Meta Horizon\Software\Software\stress-level-zero-inc-bonelab`. It checks this folder for `BONELAB_Oculus_Windows64.exe` and uses it for the generated IL2CPP references and mod deployment. If your installation is elsewhere, pass the exact game folder (the folder containing `BONELAB_Oculus_Windows64.exe`) or a Meta library root with `-BonelabDir`.

The script performs these steps:

1. Fetches the exact SLZ Custom-URP commit f57d7bd6b76259150c1074f45bf0356ceae1a413. The generated Unity manifest references it as a local package using a path relative to `UnityProject/Packages` (`file:../../External/Custom-URP`), and the preparation script validates that the package name and resolved path are correct.
2. Patches ShaderLibrary/SLZLighting.hlsl and ShaderLibrary/SLZLightingSSR.hlsl. The patcher fails if the expected upstream integration points are missing or ambiguous.
3. Copies the LitMAS shader source and required include trees into the generated Unity project, renaming the shader assets while preserving their material property layouts.
4. Builds the IL2CPP MelonLoader DLL against the assemblies generated in the BONELAB installation.
5. Opens Unity Editor normally (not `-batchmode`) to build a Windows AssetBundle. This uses the Hub-activated Editor license rather than requesting the separate headless entitlement; the Editor window opens during the build and closes when the build method finishes.
6. Deploys the DLL, AssetBundle, and third-party notices into the game's Mods folder.

Build outputs are also left in Build/Mod and Build/AssetBundles/Windows.

To prepare the Unity project without building or deploying:

~~~powershell
python .\scripts\prepare_unity_project.py
~~~

To compile the DLL without running Unity:

~~~powershell
dotnet build .\src\Mod\BonelabSpecularOcclusion.csproj -c Release -p:BonelabDir="<folder containing BONELAB_Oculus_Windows64.exe>"
~~~

## In-game controls

- F8 toggles the effect at runtime.
- MelonLoader preferences are stored in the normal MelonPreferences.cfg file.

Preference identifiers:

| Preference | Default | Purpose |
|---|---:|---|
| Enabled | true | Global enable/disable |
| SpecularOcclusionStrength | 1.0 | Blend from original AO attenuation to view/roughness-aware specular occlusion (0–1) |
| RendererScanIntervalSeconds | 2.0 | How often newly loaded/spawned renderers are inspected |
| ToggleKey | F8 | Keyboard toggle key |

The game log should report the loaded replacement shader count and, once a matching material is encountered, the number of materials patched. If no material is replaced, the mod logs observed shader names. That output is important: the M4's actual shader name has not yet been independently verified against the owner's installed game.

## How the shader behaves

The shader reads the LitMAS material AO value (green channel of the MAS texture) and computes a view- and perceptual-roughness-aware specular visibility term. It applies that term only to reflection-probe and SSR contributions. It does not attenuate diffuse lighting or direct-light GGX highlights, and it does not rewrite the material's smoothness/roughness. Screen-space AO and material AO are handled separately: SLZ combines them with `min()`, so the patch uses the independent screen-space AO value and preserves the original `min(screenAO, materialAO)` result when strength is zero. At full strength it blends toward `min(screenAO, specularAO)`. Without the SSAO variant, the helper returns a correction factor so the final material-AO multiplier is replaced rather than counted twice.

The implementation is shared by all five copied LitMAS shader variants, so every material using those supported shader families receives the same effect. It does not automatically rewrite unrelated shader families. This is an AO-based approximation, not ray-traced visibility or a substitute for correct per-part material authoring. Exposed surfaces retain their specular highlights; occluded directions are attenuated.

## Current verification status

Source and build scripts have been added, but this repository has not yet been compiled with Unity or the owner's BONELAB IL2CPP assemblies, and it has not been tested in headset. The available development environment does not contain Unity Editor or the installed game. Do not treat a successful source commit as proof of a working in-game mod.

See HANDOFF.md for the exact remaining validation checklist and docs/SHADER_DESIGN.md for the integration details.
