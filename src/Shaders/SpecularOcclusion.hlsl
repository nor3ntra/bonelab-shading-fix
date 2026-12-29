#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Runtime controls are populated by the MelonLoader mod.
float _BonelabSpecularOcclusionEnabled;
float _BonelabSpecularOcclusionStrength;

// View- and roughness-aware ambient specular occlusion. This returns a
// correction factor for the existing SLZ material/screen AO multiplication.
// It only changes environment-probe and SSR reflections; direct-light GGX
// highlights, diffuse lighting, and material roughness are left untouched.
float SLZBonelabSpecularOcclusion(
    float noV,
    float materialAO,
    float perceptualRoughness,
    float screenSpaceAO)
{
    float strength = saturate(_BonelabSpecularOcclusionEnabled) *
                     saturate(_BonelabSpecularOcclusionStrength);

    // Lagarde-style specular visibility approximation.
    float ao = saturate(materialAO);
    float exponent = exp2(-16.0 * saturate(perceptualRoughness) - 1.0);
    float specularAO = saturate(
        pow(max(saturate(noV) + ao, 1e-4), exponent) - 1.0 + ao);

#if defined(_SCREEN_SPACE_OCCLUSION)
    // SLZ's CreateAmbientOcclusionFactor combines screen and material AO
    // using min(), not multiplication. The caller passes raw screen AO here.
    // Return a correction to the existing screenAO multiplier so strength=0
    // exactly reproduces min(screenAO, materialAO).
    float screenAO = saturate(screenSpaceAO);
    float originalCombinedAO = min(screenAO, ao);
    float specularCombinedAO = min(screenAO, specularAO);
    float originalCorrection = min(1.0, originalCombinedAO / max(screenAO, 1e-4));
    float specularCorrection = min(1.0, specularCombinedAO / max(screenAO, 1e-4));
    return lerp(originalCorrection, specularCorrection, strength);
#else
    // Without SSAO, SLZ multiplies the final colour by material AO outside
    // this helper. Return a correction so material AO is replaced rather than
    // stacked: AO * correction = lerp(AO, specularAO, strength).
    float correction = min(1.0, specularAO / max(ao, 1e-4));
    return lerp(1.0, correction, strength);
#endif
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
