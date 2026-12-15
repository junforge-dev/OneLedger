$ErrorActionPreference = 'Stop'
$sourceDirectory = $PSScriptRoot
$executable = Join-Path $sourceDirectory 'OneLedger.exe'
if (-not (Test-Path $executable)) { throw 'Run this installer from the extracted Windows release package.' }
$destination = Join-Path $env:LOCALAPPDATA 'Programs/OneLedger'
if ([System.IO.Path]::GetFullPath($sourceDirectory).TrimEnd('\') -ne [System.IO.Path]::GetFullPath($destination).TrimEnd('\')) {
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    Copy-Item (Join-Path $sourceDirectory '*') $destination -Recurse -Force
}
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'OneLedger.lnk'))
$shortcut.TargetPath = Join-Path $destination 'OneLedger.exe'
$shortcut.WorkingDirectory = $destination
$shortcut.IconLocation = $shortcut.TargetPath
$shortcut.Save()
Start-Process (Join-Path $destination 'OneLedger.exe')
Write-Host "Installed for this user: $destination"
