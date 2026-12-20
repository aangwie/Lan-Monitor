param(
  [string]$Version = "26.12.1",
  [string]$OutDir = ""
)

$ErrorActionPreference = "Stop"
$projectDir = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutDir)) {
  $OutDir = Join-Path (Split-Path -Parent $projectDir) "dist\android"
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Push-Location $projectDir
try {
  & flutter build apk --release --split-per-abi
  if ($LASTEXITCODE -ne 0) { throw "flutter build apk gagal ($LASTEXITCODE)" }

  $apkDir = Join-Path $projectDir "build\app\outputs\flutter-apk"
  $artifacts = @(
    @{ Src = "app-armeabi-v7a-release.apk"; Dst = "LANMonitor-$Version-armeabi-v7a.apk" },
    @{ Src = "app-arm64-v8a-release.apk";   Dst = "LANMonitor-$Version-arm64-v8a.apk" },
    @{ Src = "app-x86_64-release.apk";      Dst = "LANMonitor-$Version-x86_64.apk" }
  )

  $lines = New-Object System.Collections.Generic.List[string]
  foreach ($a in $artifacts) {
    $src = Join-Path $apkDir $a.Src
    if (-not (Test-Path $src)) { throw "APK tidak ditemukan: $src" }
    $dst = Join-Path $OutDir $a.Dst
    Copy-Item -Force $src $dst
    $hash = (Get-FileHash -Algorithm SHA256 $dst).Hash.ToLowerInvariant()
    $lines.Add("$hash  $($a.Dst)")
    Write-Host "OK  $($a.Dst)  ($([math]::Round((Get-Item $dst).Length / 1MB, 2)) MB)"
  }

  # Tulis checksum dengan akhir baris LF agar konsisten lintas platform.
  $sumsPath = Join-Path $OutDir "SHA256SUMS.txt"
  [System.IO.File]::WriteAllText(
    $sumsPath,
    (($lines -join "`n") + "`n"),
    (New-Object System.Text.UTF8Encoding($false))
  )
  Write-Host "Checksum: $sumsPath"
} finally {
  Pop-Location
}
