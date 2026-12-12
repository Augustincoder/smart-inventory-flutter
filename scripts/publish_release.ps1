param(
    [string]$ApiBaseUrl = "https://p01--smart-inventory--y84zd8ypcccq.code.run",
    [string]$Notes = "",
    [int]$MinVersionCode = 0,
    [switch]$SkipBuild,
    [string]$InternalApiKey = ""
)

# Usage (from the flutter project root):
#   .\scripts\publish_release.ps1 -Notes "Yangi imkoniyatlar: ..." -MinVersionCode 2
# Builds split-ABI release APKs, creates a GitHub Release with version_code + sha256
# metadata (picked up automatically by the backend OTA updater), and optionally
# notifies the backend with an X-Internal-Api-Key.

$ErrorActionPreference = "Stop"
Set-Location (Split-Path -Parent $PSScriptRoot)

$pubspec = Get-Content pubspec.yaml -Raw
if ($pubspec -notmatch "(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$") {
    throw "pubspec.yaml version must look like 1.2.0+3"
}
$versionName = $Matches[1]
$versionCode = [int]$Matches[2]
if ($MinVersionCode -le 0) { $MinVersionCode = 1 }
$tag = "v$versionName"

if (-not $SkipBuild) {
    flutter build apk --release --split-per-abi "--dart-define=API_BASE_URL=$ApiBaseUrl"
    if ($LASTEXITCODE -ne 0) { throw "flutter build failed" }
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
