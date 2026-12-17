param([Parameter(Mandatory)][ValidateSet('win-arm64','win-x64')][string] $Runtime)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$machine = if ($Runtime -eq 'win-arm64') { 0xaa64 } else { 0x8664 }
$arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
if ($Runtime -ne "win-$arch") { throw "Expected a native $Runtime runner, got $arch" }

$zip = @(Get-ChildItem (Join-Path $root 'artifacts') -Filter "OneLedger-*-$Runtime.zip")
if ($zip.Count -ne 1) { throw "Expected exactly one release package for $Runtime" }
$stage = Join-Path ([IO.Path]::GetTempPath()) ("账本 验证-" + [guid]::NewGuid())
$previous = $env:ONELEDGER_DATA_DIR
try {
    Expand-Archive -LiteralPath $zip[0].FullName -DestinationPath $stage
    $app = Join-Path $stage $zip[0].BaseName
    foreach ($item in 'OneLedger.exe','coreclr.dll','e_sqlite3.dll') {
        $stream = [IO.BinaryReader]::new([IO.File]::OpenRead((Join-Path $app $item)))
        try {
            $stream.BaseStream.Position = 0x3c
            $stream.BaseStream.Position = $stream.ReadUInt32() + 4
            if ($stream.ReadUInt16() -ne $machine) { throw "Wrong architecture in $item" }
        } finally { $stream.Dispose() }
    }
    $env:ONELEDGER_DATA_DIR = Join-Path $stage '合成数据'
    New-Item -ItemType Directory -Path $env:ONELEDGER_DATA_DIR | Out-Null
    $sample = Join-Path $root 'OneLedger.Core.Tests/Fixtures/mac.oneledger'
    $process = Start-Process -FilePath (Join-Path $app 'OneLedger.exe') -ArgumentList @('--smoke-test','--smoke-fixture',('"' + $sample + '"')) -PassThru
    if (-not $process.WaitForExit(120000)) { $process.Kill(); throw 'App smoke test timed out' }
    if ($process.ExitCode) {
        Get-Content (Join-Path $env:ONELEDGER_DATA_DIR 'smoke-error.txt') -ErrorAction SilentlyContinue
        throw "App exited with code $($process.ExitCode)"
    }
    foreach ($state in 'empty','populated') {
        foreach ($view in 'overview','family','overview-review','overview-changes','family-review','family-changes','funds','accounts','pension','lent','borrowed','monthly','settings') {
            $png = Get-Item (Join-Path $env:ONELEDGER_DATA_DIR "smoke-$state-$view.png")
            if ($png.Length -lt 1500) { throw "Empty capture $($png.Name)" }
        }
    }
    Write-Host "Native $Runtime ZIP opened and rendered 26 screens including balance review and net changes"
    Add-Type -Path (Join-Path $PSScriptRoot 'WindowChecks.cs')
    $exercise = Start-Process -FilePath (Join-Path $app 'OneLedger.exe') -PassThru
    try {
        [WindowChecks]::Run($exercise)
    } finally {
        if (-not $exercise.HasExited) {
            $null = $exercise.CloseMainWindow()
            if (-not $exercise.WaitForExit(10000)) { $exercise.Kill($true); throw 'Test window did not close' }
        }
    }
    if ($exercise.ExitCode -ne 0) { throw "Window test failed on exit: $($exercise.ExitCode)" }
    Get-FileHash $zip[0].FullName -Algorithm SHA256 | Format-List
} finally {
    $env:ONELEDGER_DATA_DIR = $previous
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
