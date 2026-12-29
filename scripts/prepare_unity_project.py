#!/usr/bin/env python3
"""Prepare a local Unity 2021.3 project from the pinned SLZ BONELAB URP source.

Third-party SLZ source is fetched at build time and is not vendored into this
repository. The patcher fails closed if the upstream source shape has changed.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

if sys.version_info < (3, 10):
    raise RuntimeError("Python 3.10 or newer is required.")

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM_URL = "https://github.com/StressLevelZero/Custom-URP.git"
UPSTREAM_COMMIT = "f57d7bd6b76259150c1074f45bf0356ceae1a413"
EXTERNAL = ROOT / "External" / "Custom-URP"
PROJECT = ROOT / "UnityProject"
ASSETS = PROJECT / "Assets" / "BonelabSpecularOcclusion"
SHADER_ASSETS = ASSETS / "SLZShaders"
SOURCE_SHADER_DIR = EXTERNAL / "ModResources" / "SLZShaders~"


def run(args: list[str], cwd: Path | None = None) -> str:
    result = subprocess.run(args, cwd=cwd, check=True, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return result.stdout.strip()


def ensure_upstream() -> None:
    EXTERNAL.parent.mkdir(parents=True, exist_ok=True)
    if not (EXTERNAL / ".git").exists():
        run(["git", "clone", "--filter=blob:none", "--no-checkout",
             UPSTREAM_URL, str(EXTERNAL)])
    run(["git", "fetch", "--depth", "1", "origin", UPSTREAM_COMMIT], cwd=EXTERNAL)
    run(["git", "checkout", "--detach", UPSTREAM_COMMIT], cwd=EXTERNAL)
    actual = run(["git", "rev-parse", "HEAD"], cwd=EXTERNAL).lower()
    if actual != UPSTREAM_COMMIT:
        raise RuntimeError(f"Wrong upstream revision: expected {UPSTREAM_COMMIT}, got {actual}")


def replace_once(path: Path, old: str, new: str, label: str) -> None:
    text = path.read_text(encoding="utf-8")
    if new in text:
        return
    count = text.count(old)
    if count != 1:
        raise RuntimeError(f"{label}: expected exactly one patch site in {path}, found {count}")
    path.write_text(text.replace(old, new, 1), encoding="utf-8", newline="\n")


def patch_lighting() -> None:
    lighting = EXTERNAL / "ShaderLibrary" / "SLZLighting.hlsl"
    ssr = EXTERNAL / "ShaderLibrary" / "SLZLightingSSR.hlsl"
    helper_source = ROOT / "src" / "Shaders" / "SpecularOcclusion.hlsl"
    helper_dest = EXTERNAL / "ShaderLibrary" / "BonelabSpecularOcclusion.hlsl"
    shutil.copy2(helper_source, helper_dest)

    # In non-VR Editor compilation, the pinned SLZ URP selects an internal
    # XRPass fallback, but CameraData exposes XRPass through a public field.
    # C# rejects that inconsistent accessibility (CS0052). The fallback's
    # members remain internal; only its containing type needs public visibility.
    xr_pass = EXTERNAL / "Runtime" / "XR" / "XRPass.cs"
    replace_once(
        xr_pass,
        "#else\nnamespace UnityEngine.Rendering.Universal\n{\n    internal class XRPass",
        "#else\nnamespace UnityEngine.Rendering.Universal\n{\n    public class XRPass",
        "make non-VR XRPass fallback accessibility match CameraData.xr",
    )

    replace_once(
        lighting,
        "struct SLZDirectSpecLightInfo",
        '#include "BonelabSpecularOcclusion.hlsl"\n\nstruct SLZDirectSpecLightInfo',
        "include specular-occlusion helper",
    )

    replace_once(
        lighting,
        "data.perceptualRoughness = real(1.0) - smoothness;",
        "data.perceptualRoughness = SLZBonelabAdjustPerceptualRoughness(smoothness);",
        "apply LitMAS perceptual roughness floor to direct and indirect specular",
    )
    replace_once(
        lighting,
        "void SLZImageBasedSpecular(inout real3 specular, half3 reflectionDir, const SLZFragData fragData, const SLZSurfData surfData, half indSSAO)",
        "void SLZImageBasedSpecular(inout real3 specular, half3 reflectionDir, const SLZFragData fragData, const SLZSurfData surfData, half indSSAO, real3 bakedDiffuse, real materialAO)",
        "standard probe function signature",
    )
    replace_once(
        lighting,
        "real3 reflectionProbe = GlossyEnvironmentReflection(reflectionDir, fragData.position, surfData.perceptualRoughness, 1.0h);",
        "real3 reflectionProbe = GlossyEnvironmentReflection(reflectionDir, fragData.position, surfData.perceptualRoughness, 1.0h);\n    reflectionProbe *= SLZBonelabSpecularOcclusion(fragData.NoV, materialAO, surfData.perceptualRoughness, bakedDiffuse);",
        "standard probe occlusion",
    )
    replace_once(
        lighting,
        "    diffuse += fragData.vertexLighting; //contains both vertex lights and L2 coefficient of SH on mobile",
        "    diffuse += fragData.vertexLighting; //contains both vertex lights and L2 coefficient of SH on mobile\n    real3 specularOcclusionDiffuse = max(diffuse, real(0.0));",
        "capture pre-direct baked diffuse",
    )
    replace_once(
        lighting,
        "SLZImageBasedSpecular(specular, reflectionDir, fragData, surfData, ao.indirectAmbientOcclusion);",
        "SLZImageBasedSpecular(specular, reflectionDir, fragData, surfData, indirectSpecularAO, specularOcclusionDiffuse, materialAOForSpecular);",
        "standard probe call",
    )

    replace_once(
        lighting,
        "real3 SLZPBRFragment(SLZFragData fragData, SLZSurfData surfData)\n{\n    real3 diffuse",
        "real3 SLZPBRFragment(SLZFragData fragData, SLZSurfData surfData)\n{\n    real materialAOForSpecular = surfData.occlusion;\n    real3 diffuse",
        "capture material AO before SSAO setup",
    )
    replace_once(
        lighting,
        "        ao.directAmbientOcclusion = 1.0h;\n    #endif\n    \n       \n    #if defined(LIGHTMAP_ON)",
        "        ao.directAmbientOcclusion = 1.0h;\n    #endif\n\n    real indirectSpecularAO = ao.indirectAmbientOcclusion;\n    #if defined(_SCREEN_SPACE_OCCLUSION)\n        indirectSpecularAO = min(indirectSpecularAO / max(materialAOForSpecular, 1e-4), 1.0);\n    #endif\n    \n    #if defined(LIGHTMAP_ON)",
        "separate screen AO from material AO for standard specular",
    )

    replace_once(
        ssr,
        "void SLZImageBasedSpecularSSR(inout real3 specular, inout real3 SSRColor, inout real SSRLerp, half3 reflectionDir, const SLZFragData fragData, const SLZSurfData surfData, SSRExtraData ssrExtra, half indSSAO)",
        "void SLZImageBasedSpecularSSR(inout real3 specular, inout real3 SSRColor, inout real SSRLerp, half3 reflectionDir, const SLZFragData fragData, const SLZSurfData surfData, SSRExtraData ssrExtra, half indSSAO, real3 bakedDiffuse, real materialAO)",
        "SSR probe function signature",
    )
    replace_once(
        ssr,
        "#endif\n\n    real surfaceReduction = 1.0h / (surfData.roughness * surfData.roughness + 1.0h);",
        "#endif\n\n    real specularOcclusion = SLZBonelabSpecularOcclusion(fragData.NoV, materialAO, surfData.perceptualRoughness, bakedDiffuse);\n    reflectionProbe *= specularOcclusion;\n    SSRColor.rgb *= specularOcclusion;\n\n    real surfaceReduction = 1.0h / (surfData.roughness * surfData.roughness + 1.0h);",
        "SSR probe and screen-space reflection occlusion",
    )
    replace_once(
        ssr,
        "    diffuse += fragData.vertexLighting; //contains both vertex lights and L2 coefficient of SH on mobile",
        "    diffuse += fragData.vertexLighting; //contains both vertex lights and L2 coefficient of SH on mobile\n    real3 specularOcclusionDiffuse = max(diffuse, real(0.0));",
        "capture pre-direct baked diffuse for SSR",
    )
    replace_once(
        ssr,
        "SLZImageBasedSpecularSSR(specular, SSR, SSRLerp, reflectionDir, fragData, surfData, ssrExtra, ao.indirectAmbientOcclusion);",
        "SLZImageBasedSpecularSSR(specular, SSR, SSRLerp, reflectionDir, fragData, surfData, ssrExtra, indirectSpecularAO, specularOcclusionDiffuse, materialAOForSpecular);",
        "SSR probe call",
    )

    replace_once(
        ssr,
        "real3 SLZPBRFragmentSSR(SLZFragData fragData, SLZSurfData surfData, SSRExtraData ssrExtra)\n{\n    real3 diffuse",
        "real3 SLZPBRFragmentSSR(SLZFragData fragData, SLZSurfData surfData, SSRExtraData ssrExtra)\n{\n    real materialAOForSpecular = surfData.occlusion;\n    real3 diffuse",
        "capture material AO before SSR AO setup",
    )
    replace_once(
        ssr,
        "    ao.directAmbientOcclusion = 1.0h;\n#endif\n\n#if defined(LIGHTMAP_ON)",
        "    ao.directAmbientOcclusion = 1.0h;\n#endif\n\nreal indirectSpecularAO = ao.indirectAmbientOcclusion;\n#if defined(_SCREEN_SPACE_OCCLUSION)\n    indirectSpecularAO = min(indirectSpecularAO / max(materialAOForSpecular, 1e-4), 1.0);\n#endif\n\n#if defined(LIGHTMAP_ON)",
        "separate screen AO from material AO for SSR specular",
    )


def copy_shader_assets() -> list[dict[str, str]]:
    if not SOURCE_SHADER_DIR.exists():
        raise RuntimeError(f"Expected SLZ shader resources not found: {SOURCE_SHADER_DIR}")
    if SHADER_ASSETS.exists():
        shutil.rmtree(SHADER_ASSETS)
    SHADER_ASSETS.mkdir(parents=True)

    for folder in ("LitMASInclude", "Include", "AudioLink"):
        src = SOURCE_SHADER_DIR / folder
        if src.exists():
            shutil.copytree(src, SHADER_ASSETS / folder)

    mapping: list[dict[str, str]] = []
    for source in sorted(SOURCE_SHADER_DIR.glob("LitMAS*.shader")):
        shader_text = source.read_text(encoding="utf-8-sig")
        match = re.search(r'(?m)^\s*Shader\s+"(SLZ/LitMAS/[^"]+)"', shader_text)
        if not match:
            raise RuntimeError(f"Could not find SLZ LitMAS shader name in {source.name}")
        original_name = match.group(1)
        replacement_name = "Bonelab/SpecularOcclusion/" + original_name[len("SLZ/LitMAS/"):]
        shader_text = shader_text[:match.start(1)] + replacement_name + shader_text[match.end(1):]
        destination = SHADER_ASSETS / source.name
        destination.write_text(shader_text, encoding="utf-8", newline="\n")
        source_meta = source.with_suffix(source.suffix + ".meta")
        if source_meta.exists():
            shutil.copy2(source_meta, destination.with_suffix(destination.suffix + ".meta"))
        mapping.append({"source": original_name, "replacement": replacement_name,
                        "asset": "Assets/BonelabSpecularOcclusion/SLZShaders/" + source.name})

    if not mapping:
        raise RuntimeError("No LitMAS shader files were found in the pinned SLZ source.")
    (ASSETS / "shader-map.json").write_text(json.dumps(mapping, indent=2) + "\n", encoding="utf-8")
    return mapping


def write_project_files() -> None:
    (PROJECT / "Packages").mkdir(parents=True, exist_ok=True)
    (PROJECT / "ProjectSettings").mkdir(parents=True, exist_ok=True)
    (ASSETS / "Editor").mkdir(parents=True, exist_ok=True)
    package_json_path = EXTERNAL / "package.json"
    if not package_json_path.is_file():
        raise RuntimeError(f"SLZ URP package.json is missing: {package_json_path}")
    package_metadata = json.loads(package_json_path.read_text(encoding="utf-8"))
    expected_package_name = "com.unity.render-pipelines.universal"
    if package_metadata.get("name") != expected_package_name:
        raise RuntimeError(
            f"Unexpected local URP package name in {package_json_path}: "
            f"{package_metadata.get('name')!r}"
        )

    # Unity resolves file: dependencies relative to the project's Packages folder.
    # External/Custom-URP is a sibling of UnityProject, so the path must go up
    # from UnityProject/Packages to the repository root before entering External.
    package_relative_path = Path(os.path.relpath(EXTERNAL, PROJECT / "Packages")).as_posix()
    package_dependency = "file:" + package_relative_path
    resolved_package_path = (PROJECT / "Packages" / package_relative_path).resolve()
    if resolved_package_path != EXTERNAL.resolve():
        raise RuntimeError(
            "Generated URP package path does not resolve to the checked-out source: "
            f"{resolved_package_path} != {EXTERNAL.resolve()}"
        )

    # SLZ's modified SRP Core package is distributed through its scoped
    # registry, not Unity's public registry. The local Custom-URP package
    # depends on com.unity.render-pipelines.core (8148.x), so register the
    # official SLZ scopes or Unity reports that URP's dependency is missing.
    manifest = {
        "scopedRegistries": [
            {
                "name": "SLZ",
                "url": "https://registry.stresslevelzero.com",
                # SLZ publishes modified packages under Unity's core package
                # names. Force UPM to prefer those registry packages over the
                # built-in SRP versions bundled with Unity 2021.3.
                "overrideBuiltIns": True,
                "scopes": [
                    "com.stresslevelzero",
                    "com.unity.render-pipelines",
                    "com.unity.shadergraph",
                ],
            }
        ],
        "dependencies": {
            expected_package_name: package_dependency,
            # Pin SLZ's SRP dependencies directly. Otherwise Unity prefers its
            # built-in 12.1.8 packages over the 12.1.6 versions required by
            # this local SLZ URP checkout, leading to missing SLZ shader APIs.
            "com.unity.render-pipelines.core":
                package_metadata["dependencies"]["com.unity.render-pipelines.core"],
            "com.unity.shadergraph":
                package_metadata["dependencies"]["com.unity.shadergraph"],
            # Custom-URP's asmdef uses these packages to define
            # ENABLE_VR and ENABLE_XR_MODULE. Without them, XRPass.cs is
            # compiled out while CameraData still declares its XRPass field.
            "com.unity.modules.vr": "1.0.0",
            "com.unity.modules.xr": "1.0.0",
            # AssetBundle APIs are an optional built-in module in Unity 2021.3.
            # Without this package Unity emits "AssetBundle is not supported
            # because the module AssetBundle is disabled in the build" and
            # produces an unusable bundle.
            "com.unity.modules.assetbundle": "1.0.0",
            # SLZ's volumetric texture helpers call Texture2D.EncodeToPNG/JPG/
            # EXR/TGA, which are provided by UnityEngine.ImageConversionModule.
            "com.unity.modules.imageconversion": "1.0.0",
        }
    }
    manifest_path = PROJECT / "Packages" / "manifest.json"
    manifest_text = json.dumps(manifest, indent=2) + "\n"
    manifest_changed = not manifest_path.exists() or manifest_path.read_text(encoding="utf-8") != manifest_text
    manifest_path.write_text(manifest_text, encoding="utf-8")
    if manifest_changed:
        # The old lock can retain the previous, invalid local package location.
        lock_path = PROJECT / "Packages" / "packages-lock.json"
        if lock_path.exists():
            lock_path.unlink()
    (PROJECT / "ProjectSettings" / "ProjectVersion.txt").write_text(
        "m_EditorVersion: 2021.3.16f1\n", encoding="utf-8")
    ignore = ROOT / ".gitignore"
    existing = ignore.read_text(encoding="utf-8") if ignore.exists() else ""
    required = "\n# Generated Unity inputs and outputs\nExternal/\nUnityProject/Library/\nUnityProject/Temp/\nUnityProject/Logs/\nUnityProject/obj/\nBuild/\n"
    if "External/" not in existing:
        ignore.write_text(existing.rstrip() + required, encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--skip-clone", action="store_true",
                        help="Use an already checked-out External/Custom-URP at the pinned commit.")
    args = parser.parse_args()
    if not args.skip_clone:
        ensure_upstream()
    else:
        if not (EXTERNAL / ".git").exists():
            raise RuntimeError("--skip-clone requested but External/Custom-URP is missing.")
        current = run(["git", "rev-parse", "HEAD"], cwd=EXTERNAL).lower()
        if current != UPSTREAM_COMMIT:
            raise RuntimeError(f"External/Custom-URP must be at {UPSTREAM_COMMIT}, found {current}")
    patch_lighting()
    mapping = copy_shader_assets()
    write_project_files()
    print(f"Prepared Unity 2021.3.16f1 project with {len(mapping)} patched LitMAS shader(s).")
    print(f"SLZ source revision: {UPSTREAM_COMMIT}")
    print(f"Unity project: {PROJECT}")
    print(f"SLZ URP package dependency: file:{Path(os.path.relpath(EXTERNAL, PROJECT / 'Packages')).as_posix()}")
    print(f"SLZ URP package resolved path: {(PROJECT / 'Packages' / Path(os.path.relpath(EXTERNAL, PROJECT / 'Packages'))).resolve()}")
    for entry in mapping:
        print(f"  {entry['source']} -> {entry['replacement']}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (RuntimeError, OSError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
