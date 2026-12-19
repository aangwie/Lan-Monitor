# Tanda tangani lanmonitor.exe dengan sertifikat code signing self-signed.
# Pemakaian (dari root proyek):
#   powershell -ExecutionPolicy Bypass -File tool\sign_windows.ps1
#
# Sertifikat dibuat sekali di CurrentUser\My lalu dipakai ulang. Sertifikat
# publik (.cer) diekspor ke windows\certs agar bisa dipercaya di PC lain.

param(
  [string]$Exe = "build\windows\x64\runner\Release\lanmonitor.exe",
  [string]$CerOut = "windows\certs\lanmonitor-codesign.cer",
  [string]$Subject = "CN=LAN Monitor (Self-Signed), O=LAN Monitor, C=ID",
  [string]$TimestampUrl = "http://timestamp.digicert.com"
)

$ErrorActionPreference = "Stop"
$projectRoot = Split-Path -Parent $PSScriptRoot

function Resolve-ProjectPath([string]$Path) {
  if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
  return (Join-Path $projectRoot $Path)
}

$exePath = Resolve-ProjectPath $Exe
$cerPath = Resolve-ProjectPath $CerOut

if (-not (Test-Path $exePath)) {
  throw "Exe tidak ditemukan: $exePath. Jalankan 'flutter build windows --release' dulu."
}

# 1. Cari atau buat sertifikat code signing di penyimpanan pengguna.
$codeSigningEku = "1.3.6.1.5.5.7.3.3"
$cert = Get-ChildItem Cert:\CurrentUser\My |
  Where-Object {
    $_.Subject -eq $Subject -and
    $_.HasPrivateKey -and
    ($_.EnhancedKeyUsageList | Where-Object { $_.ObjectId -eq $codeSigningEku })
  } |
  Sort-Object NotAfter -Descending |
  Select-Object -First 1

if (-not $cert) {
  Write-Output "Membuat sertifikat code signing self-signed baru..."
  $cert = New-SelfSignedCertificate `
    -Type CodeSigningCert `
    -Subject $Subject `
    -FriendlyName "LAN Monitor Code Signing" `
    -KeyUsage DigitalSignature `
    -KeyExportPolicy Exportable `
    -KeyAlgorithm RSA `
    -KeyLength 3072 `
    -HashAlgorithm SHA256 `
    -NotAfter (Get-Date).AddYears(5) `
    -CertStoreLocation Cert:\CurrentUser\My
} else {
  Write-Output "Memakai sertifikat yang sudah ada (berlaku sampai $($cert.NotAfter.ToString('yyyy-MM-dd')))."
}

# 2. Ekspor sertifikat publik (.cer) untuk didistribusikan.
$cerDir = Split-Path -Parent $cerPath
if (-not (Test-Path $cerDir)) { New-Item -ItemType Directory -Path $cerDir -Force | Out-Null }
Export-Certificate -Cert $cert -FilePath $cerPath -Type CERT | Out-Null

# 3. Cari signtool.exe dari Windows SDK.
$sdkBin = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin"
$signtool = Get-ChildItem $sdkBin -Recurse -Filter "signtool.exe" -ErrorAction SilentlyContinue |
  Where-Object { $_.FullName -like "*\x64\signtool.exe" } |
  Sort-Object FullName -Descending |
  Select-Object -First 1
if (-not $signtool) {
  throw "signtool.exe tidak ditemukan. Pasang Windows SDK lewat Visual Studio Installer."
}

# 4. Tanda tangani dengan SHA-256 + timestamp RFC 3161.
Write-Output "Menandatangani: $exePath"
& $signtool.FullName sign /sha1 $cert.Thumbprint /fd SHA256 /tr $TimestampUrl /td SHA256 /v $exePath
if ($LASTEXITCODE -ne 0) {
  throw "signtool gagal dengan kode keluar $LASTEXITCODE"
}

# 5. Verifikasi.
$sig = Get-AuthenticodeSignature -FilePath $exePath
Write-Output ("Subject    : " + $cert.Subject)
Write-Output ("Thumbprint : " + $cert.Thumbprint)
Write-Output ("Sertifikat : " + $cerPath)
Write-Output ("Status     : " + $sig.Status)
if ($sig.SignerCertificate) {
  Write-Output ("Signer     : " + $sig.SignerCertificate.Subject)
}
if ($sig.TimeStamperCertificate) {
  Write-Output ("Timestamp  : " + $sig.TimeStamperCertificate.Subject)
}
if ($sig.Status -ne "Valid" -and $sig.Status -ne "UnknownError") {
  throw "Tanda tangan tidak valid: $($sig.StatusMessage)"
}
