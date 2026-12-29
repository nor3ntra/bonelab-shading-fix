# Shader design and integration

## Runtime path

The Unity preparation script pins Stress Level Zero's Custom-URP BONELAB branch commit f57d7bd6b76259150c1074f45bf0356ceae1a413. It does not vendor third-party shader source into this repository. The source is fetched into External/Custom-URP when the project is prepared.

The patcher modifies two shared lighting files:

- ShaderLibrary/SLZLighting.hlsl: standard reflection-probe specular.
- ShaderLibrary/SLZLightingSSR.hlsl: SSR blend and reflection-probe fallback.

The LitMAS shader assets are copied from ModResources/SLZShaders~/LitMAS*.shader into the generated Unity project's Assets tree. Their shader names change from SLZ/LitMAS/... to Bonelab/SpecularOcclusion/..., but their material properties and forward-pass includes are retained. The shared URP lighting library is patched, so all copied LitMAS shader variants that use the common SLZ lighting functions inherit the fix.

## Occlusion math

The helper in `src/Shaders/SpecularOcclusion.hlsl` uses a Lagarde-style view/roughness-aware ambient specular occlusion approximation:

    exponent = exp2(-16 * perceptualRoughness - 1)
    specularAO = saturate(pow(max(NoV + materialAO, 1e-4), exponent) - 1 + materialAO)

Only the environment-probe and SSR reflection contributions are changed. Diffuse, emission, direct-light GGX highlights, baked directional-light specular, and the material's authored roughness are left untouched.

The AO composition is important. SLZ's `CreateAmbientOcclusionFactor` combines screen-space AO and the material AO with `min(screenAO, materialAO)`, not multiplication. The patch therefore samples the uncombined screen-space AO separately. When SSAO is enabled, the helper returns a correction factor relative to the existing screen-space AO multiplier; at strength zero the result is exactly the original `min(screenAO, materialAO)`, and at full strength it becomes `min(screenAO, specularAO)`. Without SSAO, the original final material-AO multiplication remains in place, and the helper returns a correction so material AO is replaced rather than stacked. The same correction is applied to SSR hits and their reflection-probe fallback. The existing horizon-occlusion function remains in place.

This is an AO-based approximation rather than ray-traced or bent-normal visibility. It is applied by the shared SLZ lighting functions used by the five copied LitMAS shader variants. Other shader families are not modified by this bundle.

## Shader global controls

The MelonLoader mod sets these global shader values:

- _BonelabSpecularOcclusionEnabled
- _BonelabSpecularOcclusionStrength

When the mod is absent, these global values default to zero and the new function returns 1, preserving original shader output.

## Material replacement

The mod loads the Windows AssetBundle from Mods/BonelabSpecularOcclusion/bonelab-specular-occlusion. It creates a replacement dictionary from the loaded shader names. For any renderer material whose shader name begins with SLZ/LitMAS/, it looks for the matching Bonelab/SpecularOcclusion/ shader and assigns it to the material. Because the replacement assets preserve shader properties, existing material textures and scalar values are retained.

The mod rescans active renderers periodically so materials created after initial scene load can also be replaced. This is a pragmatic discovery mechanism; it is not yet proven optimal for large scenes. The scan interval is configurable.

## Unity build

The project uses Unity 2021.3.16f1 and the pinned SLZ URP source. The AssetBundle builder gathers the renamed LitMAS shaders and a ShaderVariantCollection containing common forward, lightmap, SSAO, SSR, and detail keyword variants. It writes a Windows standalone AssetBundle.

If the shader variant collection cannot be warmed at runtime, Unity compiles required variants on demand. A first-use hitch is possible.

## Known risks / validation required

1. The installed game's render pipeline must be confirmed. The copied shaders declare the Universal Render Pipeline and will not be suitable for a built-in-render-pipeline game.
2. The M4 must actually use one of the SLZ/LitMAS shaders. The mod logs the shader names it observes if no replacement occurs.
3. The target game's Unity version and the editor version must match. The owner's handoff specifies 2021.3.16f1; verify against the installed build.
4. The material AO channel and screen-space AO are the current occlusion inputs. The approximation's response and roughness dependence still need headset tuning in both exposed and crevice regions.
5. The code must be compiled against the owner's MelonLoader Il2CppAssemblies and run against the installed Windows game.
6. The effect must be compared with F8 on and off in the same dim and bright scenes, with SSR and SSAO configurations checked separately.
