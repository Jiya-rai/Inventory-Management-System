$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $ProjectRoot

$CactusRevision = '4e822c9036be2eb0e47ef556df32a818bb1572ef'
$CactusDirectory = Join-Path $ProjectRoot 'android_overlay\app\src\main\cpp\cactus'
$ModelDirectory = Join-Path $ProjectRoot 'assets\models'
$CactusArchive = Join-Path $CactusDirectory 'libcactus.a'
$ModelPath = Join-Path $ModelDirectory 'shruti.cact'

New-Item -ItemType Directory -Force -Path $CactusDirectory, $ModelDirectory | Out-Null

function Get-VerifiedFile {
    param(
        [Parameter(Mandatory=$true)][string]$Url,
        [Parameter(Mandatory=$true)][string]$Destination,
        [Parameter(Mandatory=$true)][string]$Sha256
    )

    if (Test-Path $Destination) {
        $existing = (Get-FileHash -Algorithm SHA256 -Path $Destination).Hash.ToLowerInvariant()
        if ($existing -eq $Sha256.ToLowerInvariant()) {
            Write-Host "SHA-256 verified (already present): $Destination" -ForegroundColor Green
            return
        }
        Remove-Item -Force $Destination
    }

    Write-Host "Downloading $([IO.Path]::GetFileName($Destination)) ..."
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -MaximumRedirection 10

    $actual = (Get-FileHash -Algorithm SHA256 -Path $Destination).Hash.ToLowerInvariant()
    if ($actual -ne $Sha256.ToLowerInvariant()) {
        Remove-Item -Force $Destination
        throw "SHA-256 mismatch for $Destination. Expected $Sha256; got $actual"
    }
    Write-Host "SHA-256 verified: $Destination" -ForegroundColor Green
}

$CactusUrl = "https://huggingface.co/Cactus-Compute/cactus/resolve/$CactusRevision/releases/4.1.0/android-arm64/libcactus.a?download=true"
Get-VerifiedFile `
    -Url $CactusUrl `
    -Destination $CactusArchive `
    -Sha256 'ba543bb4305f7648120b97f7be57e230fc5432a6eb7bc416817d1f2f78a1f5fb'

$ShrutiUrl = 'https://huggingface.co/udgamlabs/Shruti/resolve/main/shruti.cact?download=true'
Get-VerifiedFile `
    -Url $ShrutiUrl `
    -Destination $ModelPath `
    -Sha256 'b189e954aaed4a9fd41acbad3ac05e486381e96325b22a4c695b9ea5153d7065'

# Remove assets from the earlier staged Sherpa-ONNX experiment. They are not
# used by the active Cactus provider and only add confusion/package size.
$LegacyPaths = @(
    (Join-Path $ProjectRoot 'android\app\libs\sherpa-onnx-2.0.1.aar'),
    (Join-Path $ProjectRoot 'android\app\src\main\assets\silero_vad.onnx'),
    (Join-Path $ProjectRoot 'android\app\src\main\assets\models\hi')
)
foreach ($LegacyPath in $LegacyPaths) {
    if (Test-Path $LegacyPath) { Remove-Item -LiteralPath $LegacyPath -Recurse -Force }
}

# If the Android scaffold already exists, sync the archive into the active app.
$ActiveCactusDirectory = Join-Path $ProjectRoot 'android\app\src\main\cpp\cactus'
if (Test-Path (Join-Path $ProjectRoot 'android\app\src\main\cpp\CMakeLists.txt')) {
    New-Item -ItemType Directory -Force -Path $ActiveCactusDirectory | Out-Null
    Copy-Item -Force $CactusArchive (Join-Path $ActiveCactusDirectory 'libcactus.a')
    Copy-Item -Force (Join-Path $CactusDirectory 'cactus.h') (Join-Path $ActiveCactusDirectory 'cactus.h')
    Write-Host "Synced Cactus runtime to $ActiveCactusDirectory" -ForegroundColor Green
}

Write-Host ''
Write-Host 'Shruti Hindi (Cactus 4.1.0) assets are ready.' -ForegroundColor Green
Write-Host "Cactus ARM64 static library: $CactusArchive"
Write-Host "Shruti model: $ModelPath"
Write-Host ''
Write-Host 'Next: run .\setup.ps1 if the Android platform folder is missing, then flutter pub get and rebuild.' -ForegroundColor Cyan
Write-Warning 'The Android native-engine route is not verified until an ARM64 APK builds and real-device transcription succeeds.'
