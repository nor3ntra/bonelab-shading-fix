#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Runtime controls are populated by the MelonLoader mod.
float _BonelabSpecularOcclusionEnabled;
float _BonelabSpecularOcclusionStrength;

// Ambient specular occlusion (AO + view direction + roughness).
// This attenuates only indirect environment/SSR reflections. It does not
// darken diffuse lighting or direct-light GGX highlights.
float SLZBonelabSpecularOcclusion(
    float noV,
    float materialAO,
    float perceptualRoughness)
{
    float strength = saturate(_BonelabSpecularOcclusionEnabled) *
                     saturate(_BonelabSpecularOcclusionStrength);

    // Lagarde-style specular occlusion approximation. Rough surfaces are
    // less sensitive to missing occluded directions; smooth surfaces are
    // more view-dependent. AO=1 preserves the full reflection.
    float ao = saturate(materialAO);
    float exponent = exp2(-16.0 * saturate(perceptualRoughness) - 1.0);
    float specularAO = saturate(
        pow(max(saturate(noV) + ao, 1e-4), exponent) - 1.0 + ao);

#if defined(_SCREEN_SPACE_OCCLUSION)
    // In SSAO variants, the patch factors material AO out of Unity's
    // combined indirect AO and passes screen AO separately. Reintroduce
    // material AO here, blending from the original AO to specular AO.
    return lerp(ao, specularAO, strength);
#else
    // Without SSAO, SLZ multiplies the final specular by material AO outside
    // this helper. Return a correction so AO is replaced, not multiplied
    // twice: AO * correction = lerp(AO, specularAO, strength).
    float correction = min(1.0, specularAO / max(ao, 1e-4));
    return lerp(1.0, correction, strength);
#endif
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
