#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Runtime controls are populated by the MelonLoader mod. With the controls
// left at zero, the patched shaders render exactly as their unmodified source.
float _BonelabSpecularOcclusionEnabled;
float _BonelabSpecularOcclusionStrength;
float _BonelabSpecularOcclusionAOStrength;

float SLZBonelabLuminance(float3 linearRgb)
{
    return dot(max(linearRgb, 0.0), float3(0.2126, 0.7152, 0.0722));
}

// Call only for indirect probe/SSR specular. bakedDiffuse must be the local
// lightmap/SH contribution captured before real-time direct lighting is added.
float SLZBonelabSpecularOcclusion(
    float noV,
    float materialAO,
    float perceptualRoughness,
    float3 bakedDiffuse)
{
    float enabled = saturate(_BonelabSpecularOcclusionEnabled);
    if (enabled <= 0.0)
        return 1.0;

    float localDiffuseLevel = SLZBonelabLuminance(bakedDiffuse);

    // SLZ's newer renderer uses this same exponential family. It strongly
    // attenuates probe energy in near-black baked regions, then approaches 1.
    float bakedVisibility = saturate(1.0 - exp2(-40.0 * max(localDiffuseLevel, 0.0)));
    bakedVisibility = lerp(1.0, bakedVisibility,
        saturate(_BonelabSpecularOcclusionStrength));

    // Frostbite/Gotanda specular visibility approximation from material AO.
    // AO convention: 1 = fully visible, 0 = fully occluded.
    float ao = saturate(materialAO);
    float exponent = exp2(-16.0 * saturate(perceptualRoughness) - 1.0);
    float aoVisibility = saturate(
        pow(max(saturate(noV) + ao, 1e-4), exponent) - 1.0 + ao);
    // When screen-space AO is disabled, SLZ multiplies the final lit result
    // by surfData.occlusion after this function returns. Divide that existing
    // material-AO factor out here so the new specular visibility replaces,
    // rather than stacks on top of, the old uniform specular AO multiplier.
    // When screen-space AO is enabled, SLZ resets surfData.occlusion to 1 and
    // passes material AO through indSSAO, so this compensation is neutral.
    aoVisibility = min(1.0, aoVisibility / max(ao, 1e-4));
    aoVisibility = lerp(1.0, aoVisibility,
        saturate(_BonelabSpecularOcclusionAOStrength));

    return lerp(1.0, bakedVisibility * aoVisibility, enabled);
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
