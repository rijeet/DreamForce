param(
    [string] $Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$mobile = Join-Path $root 'apps/mobile'
if (-not (Test-Path -LiteralPath (Join-Path $mobile 'android/key.properties'))) { throw 'Configure the release signing key first.' }
Push-Location $mobile
try {
    & $Flutter build appbundle --release --dart-define=DREAM_FORCE_PRO=true
    if ($LASTEXITCODE -ne 0) { throw 'Pro bundle build failed. Check the Android SDK tools with flutter doctor.' }
    $bundle = Join-Path $mobile 'build/app/outputs/bundle/release/app-release.aab'
    $output = Join-Path $mobile 'build/releases'
    [System.IO.Directory]::CreateDirectory($output) | Out-Null
    $destination = Join-Path $output 'app-paid-release.aab'
    Copy-Item -LiteralPath $bundle -Destination $destination -Force
    Write-Output $destination
} finally { Pop-Location }
