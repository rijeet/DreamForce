param(
    [string] $ReleaseVersion,
    [switch] $UseCurrentVersion,
    [string] $Flutter = 'flutter'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$mobile = Join-Path $root 'apps/mobile'
$pubspec = Join-Path $mobile 'pubspec.yaml'
$contents = [System.IO.File]::ReadAllText($pubspec)
$match = [regex]::Match($contents, '(?m)^version: (\d+)\.(\d+)\.(\d+)\+(\d+)\s*$')
if (-not $match.Success) { throw 'Expected a version in pubspec.yaml.' }
$major = [int]$match.Groups[1].Value
$minor = [int]$match.Groups[2].Value
$patch = [int]$match.Groups[3].Value
$build = [int]$match.Groups[4].Value
if ($UseCurrentVersion -and $ReleaseVersion) { throw 'Choose either UseCurrentVersion or ReleaseVersion.' }
if ($UseCurrentVersion) { $ReleaseVersion = "$major.$minor.$patch+$build" }
elseif (-not $ReleaseVersion) { $ReleaseVersion = "$major.$minor.$($patch + 1)+$($build + 1)" }
if ($ReleaseVersion -notmatch '^(\d+)\.(\d+)\.(\d+)\+(\d+)$') { throw 'Use a version such as 1.0.2+3.' }
$versionName = "$($Matches[1]).$($Matches[2]).$($Matches[3])"
$buildNumber = [int]$Matches[4]
if (-not $UseCurrentVersion -and $buildNumber -le $build) { throw 'Build number must increase for each release.' }
if (-not (Test-Path -LiteralPath (Join-Path $mobile 'android/key.properties'))) { throw 'Configure the Android release signing key before building.' }
$contents = [regex]::Replace($contents, '(?m)^version: [^\r\n]+', "version: $ReleaseVersion")
[System.IO.File]::WriteAllText($pubspec, $contents)
Push-Location $mobile
try {
    & $Flutter build apk --release --dart-define=DREAM_FORCE_PRO=true
    if ($LASTEXITCODE -ne 0) { throw 'Flutter release build failed.' }
    $output = Join-Path $mobile 'build/releases'
    [System.IO.Directory]::CreateDirectory($output) | Out-Null
    $apk = Join-Path $mobile 'build/app/outputs/flutter-apk/app-release.apk'
    $destination = Join-Path $output "dream-force-v$versionName-build$buildNumber.apk"
    Copy-Item -LiteralPath $apk -Destination $destination -Force
    Write-Output $destination
} finally { Pop-Location }
