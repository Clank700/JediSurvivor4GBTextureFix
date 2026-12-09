[CmdletBinding()]
param(
    # Folder containing SwGame. Auto-detected (Steam / Epic / EA / parent folder) when omitted.
    [string]$GameRoot,

    # Which presets to build. Default: all of them.
    [string[]]$Preset,

    # Experimental extras packs to also build as variants (e.g. Balanced+ShadowLite). Default: all defined in presets.json.
    # Use -Extras @() to build only the base presets.
    [string[]]$Extras,

    # Optional path to your own repak.exe (must match the pinned SHA-256). Default: download and verify v0.2.3.
    [string]$RepakPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'lib\JS4GB.ps1')

$projectRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$config = Read-Presets -ProjectRoot $projectRoot
$gameRootPath = Find-GameRoot -GameRoot $GameRoot -ToolRoot $projectRoot
$stockPak = Join-Path $gameRootPath ('SwGame\Content\Paks\' + $script:JS4GB_StockPakName)
$sourceRoot = Join-Path $projectRoot 'source\stock-patch9'
$buildRoot = Join-Path $projectRoot 'build'
$distRoot = Join-Path $projectRoot 'dist'

$presetNames = @($config.presets.PSObject.Properties.Name)
if (-not $Preset) { $Preset = $presetNames }
foreach ($p in $Preset) {
    if ($presetNames -notcontains $p) { throw "Unknown preset '$p'. Available: $($presetNames -join ', ')" }
}

$extraNames = if ($config.PSObject.Properties['extras']) { @($config.extras.PSObject.Properties.Name) } else { @() }
if ($null -eq $Extras) { $Extras = $extraNames }
foreach ($e in $Extras) {
    if ($extraNames -notcontains $e) { throw "Unknown extras pack '$e'. Available: $($extraNames -join ', ')" }
}

Write-Host "Game install : $gameRootPath"
$repak = Ensure-Repak -ProjectRoot $projectRoot -RepakPath $RepakPath

# Use the same PAK version as the game's own PAK so the engine can always mount ours.
$validVersions = 'V8A', 'V8B', 'V9', 'V10', 'V11'
$stockInfo = Get-PakInfo -Repak $repak -Pak $stockPak
$pakVersion = 'V11'
if ($stockInfo.Version -and $validVersions -contains $stockInfo.Version) { $pakVersion = $stockInfo.Version }
elseif ($stockInfo.Version) { Write-Warning "Stock PAK uses version '$($stockInfo.Version)', which this builder has not been tested with; using V11." }
if ($stockInfo.Version -and $stockInfo.Version -ne 'V11') { Write-Host "Stock PAK version is $($stockInfo.Version); building matching PAKs." }

Reset-Directory -Root $projectRoot -Path $sourceRoot
Reset-Directory -Root $projectRoot -Path $buildRoot
Reset-Directory -Root $projectRoot -Path $distRoot

$deviceEntry = $script:JS4GB_ConfigEntries[0]
$scalabilityEntry = $script:JS4GB_ConfigEntries[1]
$stockDeviceProfiles = Get-PakEntryText -Repak $repak -Pak $stockPak -Entry $deviceEntry
$stockScalability = Get-PakEntryText -Repak $repak -Pak $stockPak -Entry $scalabilityEntry
Write-Utf8File -Path (Join-Path $sourceRoot 'DefaultDeviceProfiles.ini') -Content $stockDeviceProfiles
Write-Utf8File -Path (Join-Path $sourceRoot 'DefaultScalability.ini') -Content $stockScalability

# Fingerprint of the stock config this build is based on. Switch-Preset uses it to detect game updates later.
$stockHashes = Get-PakEntryHashes -Repak $repak -Pak $stockPak
$stockConfigHashes = [ordered]@{}
foreach ($entry in $script:JS4GB_ConfigEntries) {
    if (-not $stockHashes.Contains($entry)) { throw "Stock PAK does not contain $entry" }
    $stockConfigHashes[$entry] = $stockHashes[$entry]
}

$manifestPresets = [ordered]@{}
$reportText = New-Object Text.StringBuilder
$variants = New-Object Collections.Generic.List[object]
foreach ($p in $Preset) {
    $variants.Add([pscustomobject]@{ Key = $p; Preset = $p; Extra = $null; PakName = "zz_JS4GB_${p}_P9.pak" })
    foreach ($e in $Extras) { $variants.Add([pscustomobject]@{ Key = "$p+$e"; Preset = $p; Extra = $e; PakName = "zz_JS4GB_${p}_${e}_P9.pak" }) }
}

foreach ($variant in $variants) {
    $name = $variant.Key
    $presetDef = $config.presets.($variant.Preset)
    $extraDef = if ($variant.Extra) { $config.extras.($variant.Extra) } else { $null }
    $extraNamesInUse = @((Get-ExtraCvars -Extra $extraDef).Keys)
    $presetRoot = Join-Path $buildRoot $name
    $configRoot = Join-Path $presetRoot 'SwGame\Config'
    New-Item -ItemType Directory -Path $configRoot -Force | Out-Null

    $deviceProfiles = New-DeviceProfiles -StockText $stockDeviceProfiles -Config $config -Preset $presetDef -Extra $extraDef
    $scalability = New-Scalability -StockText $stockScalability -Preset $presetDef

    $problems = @(Test-PresetOutput -StockDevice $stockDeviceProfiles -NewDevice $deviceProfiles -StockScalability $stockScalability -NewScalability $scalability -ExtraCvars $extraNamesInUse)
    if ($problems.Count -gt 0) {
        throw "Generated $name config failed sanity checks (the game's config layout may have changed):`n  - $($problems -join "`n  - ")"
    }

    Write-Utf8File -Path (Join-Path $configRoot 'DefaultDeviceProfiles.ini') -Content $deviceProfiles
    Write-Utf8File -Path (Join-Path $configRoot 'DefaultScalability.ini') -Content $scalability
    [void]$reportText.Append((Get-ChangeReport -PresetName $name -StockDevice $stockDeviceProfiles -NewDevice $deviceProfiles -ExtraCvars $extraNamesInUse))

    $pakName = $variant.PakName
    $pakPath = Join-Path $distRoot $pakName
    Invoke-Repak -Repak $repak -Arguments @('pack', '--version', $pakVersion, $presetRoot, $pakPath) | Out-Null

    $entries = @(Invoke-Repak -Repak $repak -Arguments @('list', $pakPath))
    if (@(Compare-Object $script:JS4GB_ConfigEntries $entries).Count -ne 0) {
        throw "$pakName contains unexpected files: $($entries -join ', ')"
    }
    $packedDevice = Get-PakEntryText -Repak $repak -Pak $pakPath -Entry $deviceEntry
    $packedScalability = Get-PakEntryText -Repak $repak -Pak $pakPath -Entry $scalabilityEntry
    if ($packedDevice -ne $deviceProfiles -or $packedScalability -ne $scalability) {
        throw "Round-trip verification failed for $pakName"
    }

    $manifestPresets[$name] = [ordered]@{
        file = $pakName
        sha256 = Get-FileSha256 -Path $pakPath
        settings = $presetDef.settings
        extras = $variant.Extra
    }
    Write-Host "Built and verified $pakName"
}

$stockItem = Get-Item -LiteralPath $stockPak
$manifest = [ordered]@{
    name = 'Jedi Survivor 4 GB Texture Fix'
    toolVersion = $config.toolVersion
    target = $config.target
    stockPak = $script:JS4GB_StockPakName
    stockPakVersion = $stockInfo.Version
    stockPakLength = $stockItem.Length
    stockPakLastWriteUtc = $stockItem.LastWriteTimeUtc.ToString('o')
    stockConfigSha256 = $stockConfigHashes
    repakVersion = $script:JS4GB_RepakVersion
    repakArchiveSha256 = $script:JS4GB_RepakArchiveSha256
    repakExeSha256 = $script:JS4GB_RepakExeSha256
    presets = $manifestPresets
}
Write-Utf8File -Path (Join-Path $distRoot 'manifest.json') -Content (($manifest | ConvertTo-Json -Depth 8) + "`n")
Write-Utf8File -Path (Join-Path $distRoot 'CHANGES.txt') -Content ("What each preset changes compared with your stock game config.`n`n" + $reportText.ToString())

$checksumLines = foreach ($entry in $manifestPresets.GetEnumerator()) { "$($entry.Value.sha256)  $($entry.Value.file)" }
Write-Utf8File -Path (Join-Path $distRoot 'checksums.sha256') -Content (($checksumLines -join "`n") + "`n")

Write-Host ''
Write-Host 'Built and verified:'
Get-ChildItem -LiteralPath $distRoot -Filter '*.pak' | Select-Object Name, Length,
    @{ Name = 'SHA256'; Expression = { Get-FileSha256 -Path $_.FullName } } | Format-Table -AutoSize

$gpus = @(Get-GpuInfo)
if ($gpus.Count -gt 0) {
    $top = $gpus[0]
    Write-Host ("Detected GPU : {0} ({1} MB VRAM) -> suggested preset: {2}" -f $top.Name, $top.VramMb, (Get-RecommendedPreset -Config $config -VramMb $top.VramMb))
}
Write-Host "Details of every change are in $(Join-Path $distRoot 'CHANGES.txt')"
