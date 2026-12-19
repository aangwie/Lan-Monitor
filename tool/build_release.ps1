# Bangun rilis lengkap LAN Monitor (Windows):
#   1. flutter build windows --release
#   2. tanda tangani lanmonitor.exe (self-signed, lihat tool\sign_windows.ps1)
#   3. susun paket portable  -> dist\LANMonitor-Portable\  + dist\LANMonitor-Portable.zip
#   4. kompilasi installer EXE (Inno Setup 7) -> dist\installer\LANMonitor-Setup-<versi>.exe
#   5. kompilasi installer MSI (WiX Toolset v5) -> dist\installer\LANMonitor-<versi>-x64.msi
#   6. tanda tangani installer EXE + MSI, lalu tulis dist\SHA256SUMS.txt
#
# Prasyarat (tidak perlu admin untuk memasang tool):
#   - Flutter Windows desktop toolchain (Visual Studio C++ workload)
#   - Inno Setup 7  : https://jrsoftware.org/isdl.php  (ISCC.exe)
#       contoh pasang per-pengguna tanpa admin:
#       innosetup-7.x-x64.exe /VERYSILENT /CURRENTUSER /DIR="%LOCALAPPDATA%\Programs\InnoSetup"
#   - WiX Toolset v5: dotnet tool install --tool-path <folder> wix --version 5.0.2
#
# Contoh pemakaian:
#   powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 `
#     -Iscc "C:\Users\me\AppData\Local\Programs\InnoSetup\ISCC.exe" `
#     -Wix  "C:\tools\wix5\wix.exe"
#
# Opsi:
#   -AppVersion 26.12.1    (default: dibaca dari pubspec.yaml)
#   -SkipFlutterBuild      (pakai hasil build\windows\x64\runner\Release yang sudah ada)
#   -SkipSign              (lewati penandatanganan; installer tidak ditandatangani)

param(
  [string]$AppVersion = '',
  [string]$Iscc = 'ISCC.exe',
  [string]$Wix = 'wix.exe',
  [string]$WixUiExtension = 'WixToolset.UI.wixext/5.0.2',
  [string]$TimestampUrl = 'http://timestamp.digicert.com',
  [switch]$SkipFlutterBuild,
  [switch]$SkipSign
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $root) { $root = (Get-Location).Path }

function Resolve-ToolPath {
  param([string]$Name, [string]$Label)
  if (Test-Path -LiteralPath $Name) {
    return (Resolve-Path -LiteralPath $Name).Path
  }
  $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $cmd) {
    throw "$Label tidak ditemukan: '$Name'. Pasang dulu atau berikan path lengkap lewat parameter."
  }
  return $cmd.Source
}

function Get-CodeSignCertificate {
  $subject = 'CN=LAN Monitor (Self-Signed), O=LAN Monitor, C=ID'
  $cert = Get-ChildItem Cert:\CurrentUser\My |
    Where-Object { $_.Subject -eq $subject -and $_.HasPrivateKey } |
    Sort-Object NotAfter -Descending |
    Select-Object -First 1
  if (-not $cert) {
    throw "Sertifikat code signing belum ada. Jalankan tool\sign_windows.ps1 dulu."
  }
  return $cert
}

function Find-SignTool {
  $cmd = Get-Command 'signtool.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  $sdkBin = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
  $found = Get-ChildItem $sdkBin -Recurse -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -like '*\x64\signtool.exe' } |
    Sort-Object FullName -Descending |
    Select-Object -First 1
  if (-not $found) { throw 'signtool.exe tidak ditemukan (perlu Windows SDK).' }
  return $found.FullName
}

function Sign-Artifact {
  param([string]$Path, [string]$SignTool, [System.Security.Cryptography.X509Certificates.X509Certificate2]$Cert)
  Write-Output ("Menandatangani: " + (Split-Path $Path -Leaf))
  & $SignTool sign /sha1 $Cert.Thumbprint /fd SHA256 /tr $TimestampUrl /td SHA256 /v $Path
  if ($LASTEXITCODE -ne 0) { throw "signtool gagal ($LASTEXITCODE) untuk $Path" }
  $sig = Get-AuthenticodeSignature -FilePath $Path
  if ($sig.Status -ne 'Valid') {
    throw "Tanda tangan tidak valid untuk $Path : $($sig.Status) $($sig.StatusMessage)"
  }
  Write-Output ("  Status tanda tangan: " + $sig.Status)
}

# ---------------------------------------------------------------------------
# Versi aplikasi
# ---------------------------------------------------------------------------
$pubspecPath = Join-Path $root 'pubspec.yaml'
$pubspec = Get-Content -Raw -Encoding UTF8 $pubspecPath
if (-not $AppVersion) {
  if ($pubspec -match '(?m)^version:\s*([^\s+]+)') {
    $AppVersion = $Matches[1]
  } else {
    throw 'Tidak bisa membaca versi dari pubspec.yaml; isi parameter -AppVersion.'
  }
}
Write-Output "=== LAN Monitor v$AppVersion ==="

$isccPath = Resolve-ToolPath -Name $Iscc -Label 'Inno Setup Compiler (ISCC.exe)'
$wixPath = Resolve-ToolPath -Name $Wix -Label 'WiX Toolset (wix.exe)'
$issPath = Join-Path $root 'installer\windows\LANMonitor.iss'
$wxsPath = Join-Path $root 'installer\windows\LANMonitor.wxs'
$distDir = Join-Path $root 'dist'
$portableDir = Join-Path $distDir 'LANMonitor-Portable'
$portableZip = Join-Path $distDir 'LANMonitor-Portable.zip'
$installerDir = Join-Path $distDir 'installer'
$setupExe = Join-Path $installerDir "LANMonitor-Setup-$AppVersion.exe"
$msiPath = Join-Path $installerDir "LANMonitor-$AppVersion-x64.msi"

# ---------------------------------------------------------------------------
# 1. Build Flutter rilis + tanda tangan aplikasi
# ---------------------------------------------------------------------------
if (-not $SkipFlutterBuild) {
  Write-Output '--- flutter build windows --release'
  $flutterCmd = Get-Command 'flutter' -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $flutterCmd) { throw 'Perintah flutter tidak ditemukan di PATH.' }
  & $flutterCmd.Source build windows --release
  if ($LASTEXITCODE -ne 0) { throw "flutter build gagal ($LASTEXITCODE)" }
}
$releaseDir = Join-Path $root 'build\windows\x64\runner\Release'
$appExe = Join-Path $releaseDir 'lanmonitor.exe'
if (-not (Test-Path -LiteralPath $appExe)) {
  throw "Hasil build tidak ditemukan: $appExe"
}

$signTool = $null
$cert = $null
if (-not $SkipSign) {
  Write-Output '--- tanda tangan lanmonitor.exe'
  & (Join-Path $root 'tool\sign_windows.ps1')
  $cert = Get-CodeSignCertificate
  $signTool = Find-SignTool
}

# ---------------------------------------------------------------------------
# 2. Paket portable
# ---------------------------------------------------------------------------
Write-Output '--- menyusun paket portable'
if (Test-Path -LiteralPath $portableDir) { Remove-Item -LiteralPath $portableDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $portableDir | Out-Null
Copy-Item -LiteralPath $appExe -Destination $portableDir
Copy-Item -LiteralPath (Join-Path $releaseDir 'flutter_windows.dll') -Destination $portableDir
Copy-Item -LiteralPath (Join-Path $releaseDir 'data') -Destination $portableDir -Recurse
foreach ($dll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
  $runtimeDll = Join-Path $env:WINDIR "System32\$dll"
  if (-not (Test-Path -LiteralPath $runtimeDll)) {
    throw "Runtime Visual C++ tidak ditemukan: $runtimeDll"
  }
  Copy-Item -LiteralPath $runtimeDll -Destination $portableDir
}
Copy-Item -LiteralPath (Join-Path $root 'windows\certs\lanmonitor-codesign.cer') -Destination $portableDir
Copy-Item -LiteralPath (Join-Path $root 'installer\BACA SAYA.txt') -Destination (Join-Path $portableDir 'BACA SAYA.txt')

if (Test-Path -LiteralPath $portableZip) { Remove-Item -LiteralPath $portableZip -Force }
Compress-Archive -Path $portableDir -DestinationPath $portableZip -CompressionLevel Optimal
Write-Output ("  ZIP: " + $portableZip)

# ---------------------------------------------------------------------------
# 3. Installer EXE (Inno Setup 7)
# ---------------------------------------------------------------------------
Write-Output '--- installer EXE (Inno Setup)'
if (Test-Path -LiteralPath $installerDir) { Remove-Item -LiteralPath $installerDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $installerDir | Out-Null
& $isccPath '--quiet' "--define=AppVersion=$AppVersion" "--output-dir=$installerDir" $issPath
if ($LASTEXITCODE -ne 0) { throw "ISCC gagal ($LASTEXITCODE)" }
if (-not (Test-Path -LiteralPath $setupExe)) {
  throw "Installer EXE tidak terbentuk: $setupExe"
}

# ---------------------------------------------------------------------------
# 4. Installer MSI (WiX Toolset v5)
# ---------------------------------------------------------------------------
Write-Output '--- installer MSI (WiX Toolset)'
$wixVerOut = (& $wixPath --version 2>&1 | Out-String)
if ($wixVerOut -match '^\s*[67]\.') {
  throw "WiX Toolset v$($wixVerOut.Trim()) memerlukan persetujuan OSMF EULA. Gunakan WiX v5: dotnet tool install wix --version 5.0.2 --tool-path <folder>."
}
$uiVer = ($WixUiExtension -split '/')[1]
$extList = (& $wixPath extension list 2>&1 | Out-String)
if ($extList -notmatch ('WixToolset\.UI\.wixext\s+' + [regex]::Escape($uiVer))) {
  Write-Output "  menambahkan ekstensi $WixUiExtension"
  & $wixPath extension add $WixUiExtension
  if ($LASTEXITCODE -ne 0) { throw "Gagal menambahkan ekstensi WiX $WixUiExtension" }
}
& $wixPath build -arch x64 -ext 'WixToolset.UI.wixext' `
  "-d" "Version=$AppVersion" `
  "-d" "SourceDir=$portableDir" `
  "-d" "IconFile=$(Join-Path $root 'windows\runner\resources\app_icon.ico')" `
  "-o" $msiPath $wxsPath
if ($LASTEXITCODE -ne 0) { throw "wix build gagal ($LASTEXITCODE)" }
if (-not (Test-Path -LiteralPath $msiPath)) {
  throw "Installer MSI tidak terbentuk: $msiPath"
}
Get-ChildItem -LiteralPath $installerDir -Filter '*.wixpdb' -ErrorAction SilentlyContinue |
  Remove-Item -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------------------
# 5. Tanda tangan installer + checksum
# ---------------------------------------------------------------------------
if (-not $SkipSign) {
  Write-Output '--- tanda tangan installer'
  Sign-Artifact -Path $setupExe -SignTool $signTool -Cert $cert
  Sign-Artifact -Path $msiPath -SignTool $signTool -Cert $cert
}

$sumsPath = Join-Path $distDir 'SHA256SUMS.txt'
$lines = New-Object System.Collections.Generic.List[string]
foreach ($artifact in @($setupExe, $msiPath, $portableZip)) {
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $artifact).Hash.ToLowerInvariant()
  $name = Split-Path $artifact -Leaf
  $sizeMb = (Get-Item -LiteralPath $artifact).Length / 1MB
  $lines.Add("$hash  $name")
  Write-Output ("  {0}  {1}  ({2:N1} MB)" -f $hash, $name, $sizeMb)
}
$sumsText = ($lines -join "`n") + "`n"
[System.IO.File]::WriteAllText($sumsPath, $sumsText, [System.Text.Encoding]::ASCII)
Write-Output ("Checksum: " + $sumsPath)
Write-Output ('Selesai.')
