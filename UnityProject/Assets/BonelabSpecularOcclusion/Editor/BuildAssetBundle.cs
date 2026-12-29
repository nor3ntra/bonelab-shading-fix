using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.Rendering;

// Keep the command-line entry point in the global namespace. Unity 2021.3's
// -executeMethod discovery can fail to resolve namespaced Editor types in some
// project/assembly layouts even when the source file is under an Editor folder.
public class BonelabSpecularOcclusionBuild
{
        private const string ShaderRoot = "Assets/BonelabSpecularOcclusion/SLZShaders";
        private const string BundleName = "bonelab-specular-occlusion";
        private const string ReplacementPrefix = "Bonelab/SpecularOcclusion/";

        [MenuItem("BONELAB Specular Occlusion/Build Windows AssetBundle")]
        public static void BuildWindows()
        {
            Debug.Log("BONELAB Specular Occlusion: AssetBundle build entry point invoked.");
            string[] shaderGuids = AssetDatabase.FindAssets("t:Shader", new[] { ShaderRoot });
            var shaderPaths = new List<string>();
            var shaders = new List<Shader>();

            foreach (string guid in shaderGuids)
            {
                string path = AssetDatabase.GUIDToAssetPath(guid);
                Shader shader = AssetDatabase.LoadAssetAtPath<Shader>(path);
                if (shader == null || !shader.name.StartsWith(ReplacementPrefix, StringComparison.Ordinal))
                    continue;

                shaderPaths.Add(path);
                shaders.Add(shader);
            }

            if (shaderPaths.Count == 0)
                throw new InvalidOperationException("No patched LitMAS shaders imported. Run scripts/prepare_unity_project.py first.");

            string variantCollectionPath =
                "Assets/BonelabSpecularOcclusion/Generated/BonelabSpecularOcclusion.shadervariants";
            string variantDirectory = Path.Combine(
                Application.dataPath, "BonelabSpecularOcclusion/Generated");
            Directory.CreateDirectory(variantDirectory);
            var variants = new ShaderVariantCollection();
            string[][] keywordSets =
            {
                Array.Empty<string>(),
                new[] { "_SCREEN_SPACE_OCCLUSION" },
                new[] { "LIGHTMAP_ON" },
                new[] { "LIGHTMAP_ON", "DIRLIGHTMAP_COMBINED" },
                new[] { "DYNAMICLIGHTMAP_ON" },
                new[] { "_DETAILS_ON" },
                new[] { "_SLZ_SSR_ENABLED" },
                new[] { "_SLZ_SSR_ENABLED", "LIGHTMAP_ON" },
                new[] { "_SCREEN_SPACE_OCCLUSION", "LIGHTMAP_ON" },
                new[] { "_SLZ_SSR_ENABLED", "_SCREEN_SPACE_OCCLUSION" },
                new[] { "_NO_SSR" }
            };

            foreach (Shader shader in shaders)
            {
                foreach (string[] keywords in keywordSets)
                {
                    try
                    {
                        variants.Add(new ShaderVariantCollection.ShaderVariant(
                            shader, PassType.ScriptableRenderPipeline, keywords));
                    }
                    catch (Exception exception)
                    {
                        Debug.LogWarning("Could not retain one variant for " + shader.name + ": " + exception.Message);
                    }
                }
            }

            var existing = AssetDatabase.LoadAssetAtPath<ShaderVariantCollection>(variantCollectionPath);
            if (existing != null)
                AssetDatabase.DeleteAsset(variantCollectionPath);
            AssetDatabase.CreateAsset(variants, variantCollectionPath);
            AssetDatabase.SaveAssets();

            string audioLinkLicensePath = ShaderRoot + "/AudioLink/LICENSE.txt";
            var licenseAssets = new List<string>();
            if (AssetDatabase.LoadAssetAtPath<TextAsset>(audioLinkLicensePath) != null)
                licenseAssets.Add(audioLinkLicensePath);

            string[] assetNames = shaderPaths
                .Concat(new[] { variantCollectionPath })
                .Concat(licenseAssets)
                .Distinct()
                .ToArray();

            string outputDirectory = Path.GetFullPath(
                Path.Combine(Application.dataPath, "../../Build/AssetBundles/Windows"));
            Directory.CreateDirectory(outputDirectory);

            var bundle = new AssetBundleBuild
            {
                assetBundleName = BundleName,
                assetNames = assetNames
            };

            AssetBundleManifest manifest = BuildPipeline.BuildAssetBundles(
                outputDirectory,
                new[] { bundle },
                BuildAssetBundleOptions.ChunkBasedCompression |
                BuildAssetBundleOptions.ForceRebuildAssetBundle,
                BuildTarget.StandaloneWindows64);

            if (manifest == null)
                throw new InvalidOperationException("BuildPipeline.BuildAssetBundles returned no manifest.");

            string bundlePath = Path.Combine(outputDirectory, BundleName);
            if (!File.Exists(bundlePath))
                throw new FileNotFoundException("Unity did not write the expected AssetBundle.", bundlePath);

            File.WriteAllLines(
                Path.Combine(outputDirectory, "shader-build-info.txt"),
                shaders.Select(shader => shader.name).OrderBy(name => name));

            Debug.Log("BONELAB Specular Occlusion: built " + shaders.Count +
                " shader(s) into " + bundlePath);
        }
}
