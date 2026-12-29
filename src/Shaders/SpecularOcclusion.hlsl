#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Runtime controls are populated by the MelonLoader mod.
float _BonelabSpecularOcclusionEnabled;
float _BonelabSpecularOcclusionStrength;

// View- and roughness-aware ambient specular occlusion. This only affects
// environment-probe and screen-space-reflection contributions. Direct-light
// GGX highlights, diffuse lighting, and material roughness remain unchanged.
float SLZBonelabSpecularOcclusion(
    float noV,
    float materialAO,
    float perceptualRoughness,
    float screenSpaceAO)
{
    float strength = saturate(_BonelabSpecularOcclusionEnabled) *
                     saturate(_BonelabSpecularOcclusionStrength);

    // Lagarde-style specular occlusion approximation. A fully open AO value
    // preserves the reflection; roughness widens the set of directions that
    // can contribute and therefore reduces the view-dependent occlusion.
    float ao = saturate(materialAO);
    float exponent = exp2(-16.0 * saturate(perceptualRoughness) - 1.0);
    float specularAO = saturate(
        pow(max(saturate(noV) + ao, 1e-4), exponent) - 1.0 + ao);

#if defined(_SCREEN_SPACE_OCCLUSION)
    // SLZ combines screen AO and material AO with min(), not multiplication.
    // At strength=0 this exactly retains that original combined attenuation.
    float originalVisibility = min(saturate(screenSpaceAO), ao);
    float specularVisibility = min(saturate(screenSpaceAO), specularAO);
    return lerp(originalVisibility, specularVisibility, strength);
#else
    // Without SSAO, SLZ multiplies the final colour by material AO outside
    // this helper. Return a correction so AO is replaced rather than stacked:
    // materialAO * correction = lerp(materialAO, specularAO, strength).
    float correction = min(1.0, specularAO / max(ao, 1e-4));
    return lerp(1.0, correction, strength);
#endif
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
