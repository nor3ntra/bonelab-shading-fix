#ifndef BONELAB_SPECULAR_OCCLUSION_INCLUDED
#define BONELAB_SPECULAR_OCCLUSION_INCLUDED

// Standalone prototype. This file intentionally does not copy SLZ shader code.
// Inputs must be supplied by the LitMAS integration point:
//   noV             - saturated dot(normal, view)
//   materialAO      - material/ambient visibility, where 1 means unoccluded
//   roughness       - perceptual roughness in [0, 1]
//   localDiffuse    - local baked/SH diffuse irradiance, in linear space
//   probeDiffuse    - same-space estimate of the reflection probe's broad ambient level
//   strength        - user control; 0 disables the baked-light normalisation
//
// Important: localDiffuse and probeDiffuse must use compatible exposure and
// units. Until verified in BONELAB, the caller should be able to disable this
// term independently of the material-AO term.

float BonelabLuminance(float3 rgb)
{
    return dot(max(rgb, 0.0), float3(0.2126, 0.7152, 0.0722));
}

// Frostbite/Gotanda-style AO specular visibility approximation.
// Kept local to this file so this prototype has no dependency on a particular
// URP version's CommonLighting.hlsl implementation.
float BonelabSpecularOcclusionFromAO(
    float noV,
    float ambientOcclusion,
    float roughness)
{
    noV = saturate(noV);
    ambientOcclusion = saturate(ambientOcclusion);
    roughness = saturate(roughness);

    float exponent = exp2(-16.0 * roughness - 1.0);
    return saturate(pow(max(noV + ambientOcclusion, 1e-4), exponent)
                    - 1.0 + ambientOcclusion);
}

// Estimates how much of the broad probe response is plausible at this
// surface, based on local baked diffuse illumination. This is deliberately
// exposed as a separate term: it can be tuned or disabled without changing AO.
float BonelabBakedLightSpecularVisibility(
    float3 localDiffuse,
    float3 probeDiffuse,
    float strength)
{
    float localLevel = BonelabLuminance(localDiffuse);
    float probeLevel = BonelabLuminance(probeDiffuse);

    // Avoid unstable ratios when the probe estimate is effectively black.
    float ratio = localLevel / max(probeLevel, 1e-4);
    float visibility = saturate(ratio);

    // Strength 0 -> no change; strength 1 -> full ratio; higher values
    // produce a progressively stronger response in dimly lit areas.
    return lerp(1.0, pow(max(visibility, 1e-4), max(strength, 0.0)), saturate(strength));
}

// Multiply the reflection-probe/SSR specular contribution by this value.
// Do not multiply the entire lit result: diffuse and emission must remain
// unaffected. Keep existing horizon occlusion in the caller.
float BonelabGetSpecularOcclusion(
    float noV,
    float materialAO,
    float roughness,
    float3 localDiffuse,
    float3 probeDiffuse,
    float bakedLightStrength,
    float aoStrength)
{
    float aoVisibility = BonelabSpecularOcclusionFromAO(
        noV, materialAO, roughness);
    aoVisibility = lerp(1.0, aoVisibility, saturate(aoStrength));

    float bakedVisibility = BonelabBakedLightSpecularVisibility(
        localDiffuse, probeDiffuse, bakedLightStrength);

    return saturate(aoVisibility * bakedVisibility);
}

#endif // BONELAB_SPECULAR_OCCLUSION_INCLUDED
