param(
    [Parameter(Mandatory = $true)]
    [string]$BonelabDir,

    [Parameter(Mandatory = $true)]
    [string]$UnityEditorPath,

    [switch]$SkipDeploy
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ProjectPath = Join-Path $RepoRoot "UnityProject"
$ModProject = Join-Path $RepoRoot "src\Mod\BonelabSpecularOcclusion.csproj"
$UnityLog = Join-Path $RepoRoot "Build\unity-build.log"

if (-not (Test-Path $BonelabDir)) { throw "BONELAB directory not found: $BonelabDir" }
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

Write-Host "[3/4] Compiling Windows shader AssetBundle in Unity 2021.3.16f1..."
& $UnityEditorPath -batchmode -quit -projectPath $ProjectPath -executeMethod BonelabSpecularOcclusion.Editor.BuildAssetBundle.BuildWindows -logFile $UnityLog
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
