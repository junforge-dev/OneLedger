param(
    [ValidateSet('Build', 'Run', 'Test', 'Package', 'Smoke')][string]$Action = 'Build',
    [ValidateSet('win-x64', 'win-arm64')][string]$Runtime = 'win-x64',
    [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$appProject = Join-Path $projectRoot 'OneLedger.Windows/OneLedger.Windows.csproj'
$testProject = Join-Path $projectRoot 'OneLedger.Core.Tests/OneLedger.Core.Tests.csproj'
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw 'Install the .NET 10 SDK from https://dotnet.microsoft.com/download/dotnet/10.0 and run again.'
}
function Invoke-DotNet {
    & dotnet @args
    if ($LASTEXITCODE -ne 0) { throw "dotnet failed with exit code $LASTEXITCODE" }
}
switch ($Action) {
    'Build' { Invoke-DotNet build $appProject -c Release --nologo }
    'Run' { Invoke-DotNet run --project $appProject -c Release }
    'Test' { Invoke-DotNet run --project $testProject -c Release }
    'Smoke' {
        $smokeRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('OneLedger-Smoke-' + [guid]::NewGuid())
        New-Item -ItemType Directory -Path $smokeRoot | Out-Null
        $previousDataDirectory = $env:ONELEDGER_DATA_DIR
        try {
            $env:ONELEDGER_DATA_DIR = $smokeRoot
            $fixture = Join-Path $projectRoot 'OneLedger.Core.Tests/Fixtures/mac.oneledger'
            Invoke-DotNet run --project $appProject -c Release -- --smoke-test --smoke-fixture $fixture
            if ($env:GITHUB_ACTIONS -eq 'true') {
                $screens = Join-Path $projectRoot 'artifacts/screens'
                New-Item -ItemType Directory -Force -Path $screens | Out-Null
                Copy-Item (Join-Path $smokeRoot 'smoke-populated-*.png') $screens
            }
            Write-Host "Windows UI smoke test passed. Captures: $smokeRoot"
        } finally {
            if ($null -eq $previousDataDirectory) { Remove-Item Env:ONELEDGER_DATA_DIR -ErrorAction SilentlyContinue }
            else { $env:ONELEDGER_DATA_DIR = $previousDataDirectory }
        }
    }
    'Package' {
        if (-not $SkipTests) { Invoke-DotNet run --project $testProject -c Release }
        $packageName = "OneLedger-1.2.0-$Runtime"
        $artifacts = Join-Path $projectRoot 'artifacts'
        $output = Join-Path $artifacts $packageName
        # Unique staging avoids stale files from an earlier runtime or SDK.
        $staging = Join-Path $artifacts ($packageName + '-' + [guid]::NewGuid())
        Invoke-DotNet publish $appProject -c Release -r $Runtime --self-contained true -o $staging --nologo
        foreach ($file in 'OneLedger.exe','OneLedger.dll','OneLedger.Core.dll','e_sqlite3.dll','coreclr.dll') {
            if (-not (Test-Path -LiteralPath (Join-Path $staging $file))) { throw "Missing $file in $Runtime package" }
        }
        if (Get-ChildItem -LiteralPath $staging -Recurse -Filter 'OneLedger*.pdb') { throw 'Release contains debug symbols' }
        Copy-Item (Join-Path $projectRoot '使用说明.txt') $staging
        Copy-Item (Join-Path $projectRoot 'ThirdPartyNotices') $staging -Recurse
        Copy-Item (Join-Path $PSScriptRoot 'install.ps1') $staging
        Copy-Item (Join-Path $projectRoot '安装到当前用户.cmd') $staging
        if (Test-Path $output) { Remove-Item $output -Recurse -Force }
        Move-Item $staging $output
        $zip = Join-Path $artifacts ($packageName + '.zip')
        Compress-Archive -Path $output -DestinationPath $zip -Force
        Get-FileHash $zip -Algorithm SHA256 | Format-List
        Write-Host "Package created: $zip"
    }
}
