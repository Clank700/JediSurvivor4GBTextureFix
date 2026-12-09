# Packs the distributable builder zip from an explicit allow-list, so game-derived files (source\, build\, dist\,
# tools\ or generated PAKs) can never end up in a release by accident.
[CmdletBinding()]
param([string]$OutputDirectory)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
# ($PSScriptRoot is empty inside a param default on some Windows PowerShell 5.1 hosts, so the default is applied here.)
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $PSScriptRoot 'release' }

. (Join-Path $PSScriptRoot 'lib\JS4GB.ps1')
$config = Read-Presets -ProjectRoot $PSScriptRoot

$files = @(
    'Start.bat', 'Menu.ps1', 'build.ps1', 'Switch-Preset.ps1', 'Build-Presets.bat', 'Build-And-Install-Balanced.bat',
    'presets.json', 'lib\JS4GB.ps1', 'README.md', 'RELEASE_NOTES.md', 'CHANGELOG.md', 'SECURITY.md', 'NOTICE.md', 'LICENSE'
)
foreach ($f in $files) {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f) -PathType Leaf)) { throw "Release file is missing: $f" }
}

New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$zipPath = Join-Path $OutputDirectory 'JediSurvivor_4GB_TextureFix_Builder_P9.zip'
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }

$zip = [IO.Compression.ZipFile]::Open($zipPath, 'Create')
try {
    foreach ($f in $files) {
        # Forward slashes: Compress-Archive in Windows PowerShell 5.1 writes backslashes, which is not valid zip.
        $entryName = 'TextureFix4GB/' + ($f -replace '\\', '/')
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $PSScriptRoot $f), $entryName, 'Optimal')
    }
}
finally { $zip.Dispose() }

$hash = Get-FileSha256 -Path $zipPath
Write-Utf8File -Path (Join-Path $OutputDirectory 'JediSurvivor_4GB_TextureFix_Builder_P9.sha256.txt') -Content "$hash  JediSurvivor_4GB_TextureFix_Builder_P9.zip`n"
Write-Host "Release $($config.toolVersion): $zipPath"
Write-Host "SHA-256: $hash"
