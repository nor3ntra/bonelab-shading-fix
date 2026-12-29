#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Runtime controls are populated by the MelonLoader mod. With the controls
// left at zero, the patched shaders render exactly as their unmodified source.
float _BonelabSpecularOcclusionEnabled;
float _BonelabSpecularOcclusionStrength;
float _BonelabSpecularOcclusionAOStrength;
float _BonelabSpecularRoughnessFloor;

float SLZBonelabLuminance(float3 linearRgb)
{
    return dot(max(linearRgb, 0.0), float3(0.2126, 0.7152, 0.0722));
}

// LitMAS stores perceptual smoothness in the MAS texture's blue channel.
// Raising the minimum perceptual roughness broadens both direct-light and
// environment highlights. F8/master disable restores the original material.
float SLZBonelabAdjustPerceptualRoughness(float smoothness)
{
    float originalRoughness = 1.0 - saturate(smoothness);
    float roughnessFloor = saturate(_BonelabSpecularRoughnessFloor);
    float enabled = saturate(_BonelabSpecularOcclusionEnabled);
    return lerp(originalRoughness, max(originalRoughness, roughnessFloor), enabled);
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
    {
        // The caller passes screen-space AO with material AO factored out.
        // Restore the unmodified material-AO contribution when the master
        // toggle is off, so F8 is a true comparison against the original shader.
#if defined(_SCREEN_SPACE_OCCLUSION)
        return saturate(materialAO);
#else
        return 1.0;
#endif
    }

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
    float aoStrength = saturate(_BonelabSpecularOcclusionAOStrength);
#if defined(_SCREEN_SPACE_OCCLUSION)
    // With SSAO enabled, the caller separates material AO from the screen
    // factor, and surfData.occlusion is reset to 1 before final composition.
    // Preserve the old AO result when strength is zero.
    aoVisibility = lerp(ao, aoVisibility, aoStrength);
#else
    // Without SSAO, SLZ multiplies the final result by material AO after this
    // function. Apply only a correction so the final result becomes
    // lerp(materialAO, AOVisibility, strength), not materialAO * AOVisibility.
    float aoCorrection = min(1.0, aoVisibility / max(ao, 1e-4));
    aoVisibility = lerp(1.0, aoCorrection, aoStrength);
#endif

    return lerp(1.0, bakedVisibility * aoVisibility, enabled);
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
