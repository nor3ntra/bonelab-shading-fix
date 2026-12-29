# Shader design and integration

## Runtime path

The Unity preparation script pins Stress Level Zero's Custom-URP BONELAB branch commit f57d7bd6b76259150c1074f45bf0356ceae1a413. It does not vendor third-party shader source into this repository. The source is fetched into External/Custom-URP when the project is prepared.

The patcher modifies two shared lighting files:

- ShaderLibrary/SLZLighting.hlsl: standard reflection-probe specular.
- ShaderLibrary/SLZLightingSSR.hlsl: SSR blend and reflection-probe fallback.

The LitMAS shader assets are copied from ModResources/SLZShaders~/LitMAS*.shader into the generated Unity project's Assets tree. Their shader names change from SLZ/LitMAS/... to Bonelab/SpecularOcclusion/..., but their material properties and forward-pass includes are retained. The shared URP lighting library is patched, so all copied LitMAS shader variants that use the common SLZ lighting functions inherit the fix.

## Occlusion math

The helper is `src/Shaders/SpecularOcclusion.hlsl`. It takes the local baked diffuse contribution captured after lightmap/SH evaluation but before real-time direct lighting is added. It also provides a perceptual-roughness floor: the LitMAS MAS texture stores smoothness in its blue channel, and `SLZGetSurfDataMetallicGloss` converts that value into perceptual roughness. The floor is applied after the material's normal-map smoothness contribution, so it affects both direct GGX highlights and indirect reflection blur. The floor is blended out when the master toggle is disabled.

Baked-light visibility:

    localLevel = luminance(max(bakedDiffuse, 0))
    bakedVisibility = saturate(1 - exp2(-40 * localLevel))
    bakedVisibility = lerp(1, bakedVisibility, BakedLightStrength)

Material-AO specular visibility:

    exponent = exp2(-16 * perceptualRoughness - 1)
    aoVisibility = saturate(pow(max(saturate(NoV) + AO, 1e-4), exponent) - 1 + AO)
    aoVisibility = lerp(1, aoVisibility, MaterialAOStrength)

The fragment functions preserve the raw material-AO value before SLZ resets its final multiplier when screen-space AO is enabled. They divide the existing indirect-AO value by the material-AO portion to recover the separate screen-space term, then pass the raw material AO to the new specular-visibility function. This lets the new formula replace the previous uniform AO multiplier rather than double-count it. The result is blended against 1 by the master enable scalar and multiplies only the environment-probe contribution. In the SSR path, it multiplies both the SSR contribution and the probe contribution that remains as the SSR fallback. It does not modify diffuse lighting or emission. The existing horizon-occlusion function remains in place.

The baked-light curve is the same exponential family used in SLZ's newer public rendering code. It is intentionally exposed as a blend strength because the lighting units in the shipping game have not been measured. Do not claim that its response has been calibrated to the M4 screenshot until it has been tested in-game.

## Shader global controls

The MelonLoader mod sets these global shader values:

- _BonelabSpecularOcclusionEnabled
- _BonelabSpecularOcclusionStrength
- _BonelabSpecularOcclusionAOStrength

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
4. Probe and baked-light values are assumed to be in compatible linear rendering units for the selected curve. This assumption needs headset tuning.
5. The code must be compiled against the owner's MelonLoader Il2CppAssemblies and run against the installed Windows game.
6. The effect must be compared with F8 on and off in the same dim and bright scenes, with SSR and SSAO configurations checked separately.
