param(
    [string]$ApiBaseUrl = "https://p01--smart-inventory--y84zd8ypcccq.code.run",
    [string]$Notes = "",
    [int]$MinVersionCode = 0,
    [switch]$SkipBuild,
    [switch]$DryRun,
    [string]$InternalApiKey = ""
)

# Usage (from the flutter project root):
#   .\scripts\publish_release.ps1 -Notes "Yangi imkoniyatlar: ..." -MinVersionCode 2
# Builds split-ABI release APKs, creates a GitHub Release with version_code + sha256
# metadata (picked up automatically by the backend OTA updater), and optionally
# notifies the backend with an X-Internal-Api-Key.
#
# Version code convention: `version: X.Y.Z+YYYYMMDDNN` (e.g. 1.2.2+2026121301).
# `NN` is the publish sequence for that day (01, 02, 03...), so several releases
# can ship in one day. The updater compares version_code numerically, therefore
# every new release MUST use a strictly greater code than all published releases;
# this script refuses to publish otherwise.

$ErrorActionPreference = "Stop"
Set-Location (Split-Path -Parent $PSScriptRoot)

$pubspec = Get-Content pubspec.yaml -Raw
if ($pubspec -notmatch "(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$") {
    throw "pubspec.yaml version must look like 1.2.2+2026121301"
}
$versionName = $Matches[1]
$versionCode = [long]$Matches[2]
if ($versionCode -gt 2100000000) {
    throw "version code $versionCode exceeds the Android maximum of 2100000000"
}
if ($MinVersionCode -le 0) { $MinVersionCode = 1 }

# The OTA updater only compares version codes. Publishing a code that is not
# higher than an existing release strands devices on the older build, so always
# publish monotonically increasing codes (YYYYMMDDNN keeps this true).
$publishedCodes = @()
$releaseBodies = gh api "repos/{owner}/{repo}/releases?per_page=100" --paginate --jq ".[].body" 2>$null
foreach ($releaseBody in $releaseBodies) {
    if ($releaseBody -match "(?m)^\s*version_code\s*:\s*(\d+)\s*$") {
        $publishedCodes += [long]$Matches[1]
    }
}
$highestPublishedCode = ($publishedCodes | Measure-Object -Maximum).Maximum
if ($null -eq $highestPublishedCode) { $highestPublishedCode = 0 }
if ($versionCode -le $highestPublishedCode) {
    throw "version code $versionCode must be greater than the highest published code $highestPublishedCode. Bump the YYYYMMDDNN suffix (e.g. 2026121302) before publishing."
}

# Reuse the plain `vX.Y.Z` tag when free; add the build code when the same
# version ships again on the same day.
$tag = "v$versionName"
$existingTags = gh release list --limit 100 --json tagName --jq ".[].tagName" 2>$null
if ($existingTags -contains $tag) {
    $tag = "v$versionName+$versionCode"
}

if ($DryRun) {
    Write-Host "Dry run: would publish $tag (version_code $versionCode, min_version_code $MinVersionCode). Highest published code: $highestPublishedCode."
    exit 0
}

if (-not $SkipBuild) {
    # `--split-per-abi` normally adds an ABI offset to each APK's versionCode
    # (armeabi-v7a +1000, arm64-v8a +2000, x86_64 +4000). The OTA updater
    # compares the installed APK's code with the single version_code published
    # in the release notes, so the offsets must be disabled. This app is not
    # distributed through Google Play, so a shared code is safe.
    flutter build apk --release --split-per-abi --android-project-arg "force-version-code-ignoring-abi=true" "--dart-define=API_BASE_URL=$ApiBaseUrl"
    if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }
}

# Never publish a release whose APK codes differ from the advertised code:
# devices carrying an ABI-offset code would never see later updates.
$metadataPath = "build\app\outputs\apk\release\output-metadata.json"
if (-not (Test-Path $metadataPath)) { throw "Missing $metadataPath" }
$metadata = Get-Content $metadataPath -Raw | ConvertFrom-Json
foreach ($element in $metadata.elements) {
    $apkCode = [long]$element.versionCode
    if ($apkCode -ne $versionCode) {
        throw "APK $($element.outputFile) has versionCode $apkCode, expected $versionCode. Keep force-version-code-ignoring-abi=true so OTA version codes match."
    }
}

$apkDir = "build\app\outputs\flutter-apk"
$abis = @("arm64-v8a", "armeabi-v7a", "x86_64")
$assets = @()
$shaLines = @()
foreach ($abi in $abis) {
    $file = Join-Path $apkDir "app-$abi-release.apk"
    if (-not (Test-Path $file)) { throw "Missing $file" }
    $hash = (Get-FileHash -Algorithm SHA256 $file).Hash.ToLower()
    $shaLines += "sha256:$abi=$hash"
    $assets += $file
}

$body = @(
    $Notes,
    "",
    "version_code: $versionCode",
    "min_version_code: $MinVersionCode"
) + $shaLines
$notesFile = New-TemporaryFile
# Write UTF-8 without BOM: GitHub keeps the BOM in the release body otherwise,
# and it shows up as a stray character at the start of the in-app notes.
[System.IO.File]::WriteAllText(
    $notesFile,
    ($body -join "`n"),
    (New-Object System.Text.UTF8Encoding($false))
)

gh release create $tag @assets --title "Smart Ombor $versionName" --notes-file $notesFile
if ($LASTEXITCODE -ne 0) { throw "gh release create failed" }
Remove-Item $notesFile -Force

Write-Host "Released $tag (version_code $versionCode). Backend picks it up within ~3 minutes."
