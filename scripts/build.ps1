param(
    [string]$BonelabDir = "C:\Program Files\Meta Horizon\Software\Software\stress-level-zero-inc-bonelab",

    [Parameter(Mandatory = $true)]
    [string]$UnityEditorPath,

    [switch]$SkipDeploy
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ProjectPath = Join-Path $RepoRoot "UnityProject"
$ModProject = Join-Path $RepoRoot "src\Mod\BonelabSpecularOcclusion.csproj"
$UnityLog = Join-Path $RepoRoot "Build\unity-build.log"

# Default to the BONELAB game directory reported for this installation.
# If the game is installed elsewhere, pass its folder (the one containing
# BONELAB_Oculus_Windows64.exe) or a Meta library root with -BonelabDir.
$BonelabExecutable = "BONELAB_Oculus_Windows64.exe"
if (-not (Test-Path (Join-Path $BonelabDir $BonelabExecutable))) {
    if (-not (Test-Path $BonelabDir)) {
        throw "Meta library location not found: $BonelabDir. Pass the library location configured in Meta Horizon Link > Settings > General > Library Locations."
    }

    Write-Host "Searching Meta library for BONELAB_Oculus_Windows64.exe: $BonelabDir"
    $gameExecutables = @(Get-ChildItem -Path $BonelabDir -Filter "BONELAB_Oculus_Windows64.exe" -File -Recurse -ErrorAction SilentlyContinue)
    if ($gameExecutables.Count -eq 0) {
        throw "BONELAB_Oculus_Windows64.exe was not found under '$BonelabDir'. Pass the exact BONELAB game folder (the folder containing BONELAB_Oculus_Windows64.exe) with -BonelabDir."
    }
    if ($gameExecutables.Count -gt 1) {
        $found = ($gameExecutables | ForEach-Object { $_.DirectoryName }) -join [Environment]::NewLine
        throw "Multiple BONELAB_Oculus_Windows64.exe files were found. Pass the exact game folder using -BonelabDir: " + [Environment]::NewLine + $found
    }
    $BonelabDir = $gameExecutables[0].DirectoryName
}

$BonelabDir = (Resolve-Path $BonelabDir).Path
Write-Host "Using Meta BONELAB installation: $BonelabDir"
if (-not (Test-Path $UnityEditorPath)) { throw "Unity Editor executable not found: $UnityEditorPath" }
if (-not (Get-Command python -ErrorAction SilentlyContinue)) { throw "Python 3 is required. Install Python and ensure 'python' is on PATH." }
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) { throw ".NET SDK 6 or later is required. Install the SDK and ensure 'dotnet' is on PATH." }

New-Item -ItemType Directory -Force -Path (Join-Path $RepoRoot "Build") | Out-Null

Write-Host "[1/4] Preparing pinned SLZ shader source and Unity project..."
python (Join-Path $RepoRoot "scripts\prepare_unity_project.py")
if ($LASTEXITCODE -ne 0) { throw "Unity project preparation failed." }

Write-Host "[2/4] Compiling the IL2CPP MelonLoader mod..."
dotnet build $ModProject --configuration Release "-p:BonelabDir=$BonelabDir"
if ($LASTEXITCODE -ne 0) { throw "MelonLoader mod compilation failed." }

Write-Host "[3/4] Compiling Windows shader AssetBundle in Unity 2021.3.16f1 (interactive license mode)..."
# Do not use -batchmode here. It requests the separate com.unity.editor.headless
# entitlement, which can fail even when the user's Hub Personal license is active.
# Normal Editor mode uses the Hub-activated editor entitlement and still supports
# -executeMethod and -quit; Unity opens its window while importing/building, then exits.
& $UnityEditorPath -quit -projectPath $ProjectPath -executeMethod BonelabSpecularOcclusion.Editor.BuildAssetBundle.BuildWindows -logFile $UnityLog
if ($LASTEXITCODE -ne 0) { throw "Unity AssetBundle build failed. Check $UnityLog" }

$BundlePath = Join-Path $RepoRoot "Build\AssetBundles\Windows\bonelab-specular-occlusion"
$ModDll = Join-Path $RepoRoot "Build\Mod\BonelabSpecularOcclusion.dll"
if (-not (Test-Path $BundlePath)) { throw "AssetBundle output missing: $BundlePath" }
if (-not (Test-Path $ModDll)) { throw "Mod DLL output missing: $ModDll" }

Write-Host "[4/4] Deploying build..."
if (-not $SkipDeploy) {
    $ModsDir = Join-Path $BonelabDir "Mods"
    $ModDataDir = Join-Path $ModsDir "BonelabSpecularOcclusion"
    New-Item -ItemType Directory -Force -Path $ModsDir, $ModDataDir | Out-Null
    Copy-Item -Force $ModDll (Join-Path $ModsDir "BonelabSpecularOcclusion.dll")
    Copy-Item -Force $BundlePath (Join-Path $ModDataDir "bonelab-specular-occlusion")
    Copy-Item -Force (Join-Path $RepoRoot "THIRD_PARTY_NOTICES.md") (Join-Path $ModDataDir "THIRD_PARTY_NOTICES.md")
    Write-Host "Deployed. Launch BONELAB and check MelonLoader/Logs for shader scan results."
} else {
    Write-Host "SkipDeploy was set; outputs are in Build/."
}

Write-Host "Done. Unity log: $UnityLog"
