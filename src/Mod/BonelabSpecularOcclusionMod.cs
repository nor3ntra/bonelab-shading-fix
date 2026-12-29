using System;
using System.Collections.Generic;
using System.IO;
using MelonLoader;
using MelonLoader.Utils;
using UnityEngine;

[assembly: MelonInfo(typeof(BonelabSpecularOcclusion.BonelabSpecularOcclusionMod),
    "BONELAB Specular Occlusion", "0.2.0", "nor3ntra")]
[assembly: MelonGame("Stress Level Zero", "BONELAB")]

namespace BonelabSpecularOcclusion
{
    public sealed class BonelabSpecularOcclusionMod : MelonMod
    {
        private const string SourcePrefix = "SLZ/LitMAS/";
        private const string ReplacementPrefix = "Bonelab/SpecularOcclusion/";
        private const string BundleFileName = "bonelab-specular-occlusion";

        private readonly Dictionary<string, Shader> _replacementShaders =
            new Dictionary<string, Shader>(StringComparer.Ordinal);
        private readonly HashSet<string> _observedRendererShaderPairs =
            new HashSet<string>(StringComparer.Ordinal);

        private AssetBundle _bundle;
        private ShaderVariantCollection _variantCollection;
        private MelonPreferences_Entry<bool> _enabled;
        private MelonPreferences_Entry<float> _strength;
        private MelonPreferences_Entry<float> _aoStrength;
        private MelonPreferences_Entry<float> _roughnessFloor;
        private MelonPreferences_Entry<float> _scanInterval;
        private MelonPreferences_Entry<string> _toggleKeyName;

        private KeyCode _toggleKey = KeyCode.F8;
        private float _nextScanTime;
        private float _nextNoMatchLogTime;
        private int _replacedMaterialCount;

        public override void OnInitializeMelon()
        {
            try
            {
                CreatePreferences();
                LoadShaderBundle();
                ApplyGlobalSettings();

                LoggerInstance.Msg("Unity: " + Application.unityVersion);
                LoggerInstance.Msg("Graphics API: " + SystemInfo.graphicsDeviceType);
                var pipeline = UnityEngine.Rendering.GraphicsSettings.currentRenderPipeline;
                LoggerInstance.Msg("Render pipeline: " +
                    (pipeline == null ? "Built-in / not exposed as an SRP asset" : pipeline.GetType().FullName));

                if (!string.Equals(Application.unityVersion, "2021.3.16f1", StringComparison.Ordinal))
                {
                    LoggerInstance.Warning("This source project targets Unity 2021.3.16f1, but the running game reports " +
                        Application.unityVersion + ". Build the AssetBundle with the game's matching Unity version.");
                }

                if (pipeline == null)
                {
                    LoggerInstance.Error("No Scriptable Render Pipeline asset is active. This mod replaces URP LitMAS shaders, " +
                        "so it will not attempt material replacement on a Built-in Render Pipeline game.");
                    return;
                }

                bool looksLikeUrp = false;
                for (Type type = pipeline.GetType(); type != null; type = type.BaseType)
                {
                    string typeName = type.FullName ?? type.Name;
                    if (typeName.IndexOf("UniversalRenderPipeline", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        looksLikeUrp = true;
                        break;
                    }
                }

                if (!looksLikeUrp)
                {
                    LoggerInstance.Warning("The active SRP type does not identify itself as Universal Render Pipeline. " +
                        "This mod targets SLZ Custom-URP; shader replacement may not render correctly. Verify this pipeline type: " +
                        pipeline.GetType().FullName);
                }

                if (_replacementShaders.Count == 0)
                    LoggerInstance.Warning("The shader bundle loaded but contained no replacement shaders.");

                _nextScanTime = Time.unscaledTime + 1.0f;
                LoggerInstance.Msg("Initialised. " + _toggleKey + " toggles the effect; preferences are in MelonPreferences.cfg.");
            }
            catch (Exception ex)
            {
                LoggerInstance.Error("Initialisation failed: " + ex);
            }
        }

        public override void OnDeinitializeMelon()
        {
            Shader.SetGlobalFloat("_BonelabSpecularOcclusionEnabled", 0.0f);
            if (_bundle != null)
            {
                _bundle.Unload(false);
                _bundle = null;
            }
        }

        public override void OnUpdate()
        {
            if (_toggleKey != KeyCode.None && Input.GetKeyDown(_toggleKey))
            {
                _enabled.Value = !_enabled.Value;
                ApplyGlobalSettings();
                LoggerInstance.Msg("Specular occlusion " + (_enabled.Value ? "enabled" : "disabled") + ".");
            }

            if (_bundle == null || _replacementShaders.Count == 0)
                return;

            if (Time.unscaledTime >= _nextScanTime)
            {
                ScanLoadedRenderers();
                _nextScanTime = Time.unscaledTime + Mathf.Clamp(_scanInterval.Value, 0.5f, 15.0f);
            }
        }

        private void CreatePreferences()
        {
            var category = MelonPreferences.CreateCategory("BonelabSpecularOcclusion");
            _enabled = category.CreateEntry("Enabled", true);
            _strength = category.CreateEntry("BakedLightStrength", 1.0f);
            _aoStrength = category.CreateEntry("MaterialAOStrength", 1.0f);
            _roughnessFloor = category.CreateEntry("MinimumPerceptualRoughness", 0.35f);
            _scanInterval = category.CreateEntry("RendererScanIntervalSeconds", 2.0f);
            _toggleKeyName = category.CreateEntry("ToggleKey", "F8");

            if (!Enum.TryParse(_toggleKeyName.Value, true, out _toggleKey))
            {
                _toggleKey = KeyCode.F8;
                LoggerInstance.Warning("Invalid ToggleKey preference; using F8.");
            }

            _strength.Value = Mathf.Clamp01(_strength.Value);
            _aoStrength.Value = Mathf.Clamp01(_aoStrength.Value);
            _roughnessFloor.Value = Mathf.Clamp(_roughnessFloor.Value, 0.0f, 0.75f);
            _scanInterval.Value = Mathf.Clamp(_scanInterval.Value, 0.5f, 15.0f);
        }

        private void LoadShaderBundle()
        {
            string modDirectory = Path.Combine(MelonEnvironment.ModsDirectory, "BonelabSpecularOcclusion");
            string bundlePath = Path.Combine(modDirectory, BundleFileName);
            if (!File.Exists(bundlePath))
            {
                LoggerInstance.Error("Shader AssetBundle not found: " + bundlePath);
                LoggerInstance.Error("Run scripts/build.ps1 to build and deploy the shader bundle.");
                return;
            }

            _bundle = AssetBundle.LoadFromFile(bundlePath);
            if (_bundle == null)
            {
                LoggerInstance.Error("Unity failed to load the shader AssetBundle: " + bundlePath);
                return;
            }

            var shaders = _bundle.LoadAllAssets<Shader>();
            for (int i = 0; i < shaders.Length; i++)
            {
                Shader shader = shaders[i];
                if (shader == null)
                    continue;

                if (shader.name.StartsWith(ReplacementPrefix, StringComparison.Ordinal))
                    _replacementShaders[shader.name] = shader;
            }

            try
            {
                var collections = _bundle.LoadAllAssets<ShaderVariantCollection>();
                if (collections != null && collections.Length > 0 && collections[0] != null)
                {
                    _variantCollection = collections[0];
                    _variantCollection.WarmUp();
                    LoggerInstance.Msg("Warmed the retained LitMAS shader variants.");
                }
                else
                {
                    LoggerInstance.Warning("No ShaderVariantCollection was found in the bundle; Unity will compile variants on demand.");
                }
            }
            catch (Exception exception)
            {
                LoggerInstance.Warning("Shader variant prewarm failed; Unity will compile variants on demand: " + exception.Message);
            }

            LoggerInstance.Msg("Loaded " + _replacementShaders.Count + " patched LitMAS shader(s) from the AssetBundle.");
            foreach (string shaderName in _replacementShaders.Keys)
                LoggerInstance.Msg("Bundle shader: " + shaderName);
        }

        private void ApplyGlobalSettings()
        {
            Shader.SetGlobalFloat("_BonelabSpecularOcclusionEnabled", _enabled != null && _enabled.Value ? 1.0f : 0.0f);
            Shader.SetGlobalFloat("_BonelabSpecularOcclusionStrength", _strength == null ? 1.0f : Mathf.Clamp01(_strength.Value));
            Shader.SetGlobalFloat("_BonelabSpecularOcclusionAOStrength", _aoStrength == null ? 1.0f : Mathf.Clamp01(_aoStrength.Value));
            Shader.SetGlobalFloat("_BonelabSpecularRoughnessFloor", _roughnessFloor == null ? 0.0f : Mathf.Clamp(_roughnessFloor.Value, 0.0f, 0.75f));
        }

        private void ScanLoadedRenderers()
        {
            var renderers = UnityEngine.Object.FindObjectsOfType<Renderer>();
            int scanned = 0;
            int replacementsThisPass = 0;

            for (int rendererIndex = 0; rendererIndex < renderers.Length; rendererIndex++)
            {
                Renderer renderer = renderers[rendererIndex];
                if (renderer == null)
                    continue;

                scanned++;
                var materials = renderer.sharedMaterials;
                bool rendererChanged = false;

                for (int materialIndex = 0; materialIndex < materials.Length; materialIndex++)
                {
                    Material material = materials[materialIndex];
                    if (material == null || material.shader == null)
                        continue;

                    string currentName = material.shader.name;
                    string rendererShaderPair = renderer.name + " -> " + currentName;
                    if (_observedRendererShaderPairs.Add(rendererShaderPair))
                    {
                        bool isM4Named = renderer.name.IndexOf("M4", StringComparison.OrdinalIgnoreCase) >= 0;
                        bool isWeaponNamed = renderer.name.IndexOf("rifle", StringComparison.OrdinalIgnoreCase) >= 0;
                        bool isLitMas = currentName.StartsWith(SourcePrefix, StringComparison.Ordinal);
                        if (isM4Named || isWeaponNamed || isLitMas || _observedRendererShaderPairs.Count <= 120)
                            LoggerInstance.Msg("Observed renderer shader: " + rendererShaderPair);
                        else if (_observedRendererShaderPairs.Count == 121)
                            LoggerInstance.Warning("Further renderer/shader diagnostics omitted after 120 unique pairs.");
                    }

                    if (!currentName.StartsWith(SourcePrefix, StringComparison.Ordinal))
                        continue;

                    string replacementName = ReplacementPrefix + currentName.Substring(SourcePrefix.Length);
                    if (!_replacementShaders.TryGetValue(replacementName, out Shader replacement))
                        continue;

                    material.shader = replacement;
                    rendererChanged = true;
                    replacementsThisPass++;
                    _replacedMaterialCount++;
                }

                if (rendererChanged)
                    renderer.sharedMaterials = materials;
            }

            if (replacementsThisPass > 0)
            {
                LoggerInstance.Msg("Patched " + replacementsThisPass + " material(s) this scan; total replacements: " +
                    _replacedMaterialCount + "; renderers scanned: " + scanned + ".");
            }
            else if (_replacedMaterialCount == 0 && Time.unscaledTime >= _nextNoMatchLogTime)
            {
                _nextNoMatchLogTime = Time.unscaledTime + 30.0f;
                LoggerInstance.Warning("No SLZ/LitMAS materials have been found yet. Check the observed renderer/shader pairs above; " +
                    "the M4 may use a different shader family than the pinned LitMAS source.");
            }
        }
    }
}
