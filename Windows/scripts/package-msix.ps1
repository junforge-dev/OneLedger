param(
    [ValidateSet('win-x64', 'win-arm64')][string]$Runtime = 'win-x64',
    [string]$Publisher = 'CN=OneLedger',
    [string]$CertificateThumbprint,
    [string]$TimestampUrl,
    [switch]$SkipPublish
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
if (-not $SkipPublish) { & (Join-Path $PSScriptRoot 'build.ps1') -Action Package -Runtime $Runtime }
$kitRoot = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
$makeAppx = Get-ChildItem $kitRoot -Filter makeappx.exe -Recurse | Where-Object { $_.FullName -match '\\x64\\makeappx.exe$' } | Sort-Object FullName -Descending | Select-Object -First 1
if (-not $makeAppx) { throw 'Install the Windows 10/11 SDK (MSIX Packaging Tools) first.' }
$packageName = "OneLedger-1.3.0-$Runtime"
$artifacts = Join-Path $projectRoot 'artifacts'
$staging = Join-Path $artifacts ($packageName + '-msix-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $staging | Out-Null
try {
    Copy-Item (Join-Path $artifacts "$packageName/*") $staging -Recurse
    Get-ChildItem $staging -Filter '*.cmd' | Remove-Item
    Remove-Item (Join-Path $staging 'install.ps1') -ErrorAction SilentlyContinue
    [xml]$manifest = Get-Content (Join-Path $projectRoot 'Packaging/AppxManifest.xml') -Raw
    $manifest.Package.Identity.ProcessorArchitecture = $Runtime.Replace('win-', '')
    $manifest.Package.Identity.Publisher = $Publisher
    $manifest.Save((Join-Path $staging 'AppxManifest.xml'))
    Copy-Item (Join-Path $projectRoot 'Packaging/Assets') $staging -Recurse
    $package = Join-Path $artifacts ($packageName + '.msix')
    & $makeAppx.FullName pack /d $staging /p $package /o
    if ($LASTEXITCODE -ne 0) { throw 'MSIX packaging failed.' }
    if ($CertificateThumbprint) {
        $certificate = Get-Item "Cert:\CurrentUser\My\$CertificateThumbprint"
        if ($certificate.Subject -ne $Publisher) { throw 'Certificate subject must exactly match -Publisher.' }
        $signTool = Join-Path $makeAppx.DirectoryName 'signtool.exe'
        $signArgs = @('sign', '/fd', 'SHA256', '/sha1', $certificate.Thumbprint)
        if ($TimestampUrl) { $signArgs += @('/tr', $TimestampUrl, '/td', 'SHA256') }
        $signArgs += $package
        & $signTool @signArgs
        if ($LASTEXITCODE -ne 0) { throw 'MSIX signing failed.' }
        Write-Host "Signed MSIX: $package"
    } else {
        Write-Host "Unsigned MSIX: $package. Sign with your own trusted certificate before installation. Publisher: $Publisher"
    }
} finally { Remove-Item $staging -Recurse -Force }
