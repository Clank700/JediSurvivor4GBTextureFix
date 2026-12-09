[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Install')]
param(
    # Preset to install. 'Auto' picks one from your GPU's VRAM; 'Off' removes this tool's PAK.
    [Parameter(Mandatory, Position = 0, ParameterSetName = 'Install')]
    [ValidateSet('Performance', 'Balanced', 'Quality', 'Auto', 'Off')]
    [string]$Preset,

    # Optional experimental extras pack to install on top of the preset (e.g. ShadowLite). Must have been built.
    [Parameter(ParameterSetName = 'Install')]
    [string]$Extras,

    # Show what is installed, whether it is current, and what your GPU looks like. Changes nothing.
    [Parameter(Mandatory, ParameterSetName = 'Status')]
    [switch]$Status,

    # Folder containing SwGame. Auto-detected when omitted.
    [string]$GameRoot,

    # Rename older conflicting texture-fix PAKs (z_targetheadroom*, z_improved_meshes, z_increasedpool*) instead of stopping.
    [Parameter(ParameterSetName = 'Install')]
    [switch]$DisableConflictingFixes,

    # Install even if the game is running or the game's config changed since the build.
    [Parameter(ParameterSetName = 'Install')]
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
# -WhatIf must only gate this script's own changes (via ShouldProcess), not read-only helpers like Get-FileHash.
$WhatIfPreference = $false

. (Join-Path $PSScriptRoot 'lib\JS4GB.ps1')

$toolRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$config = Read-Presets -ProjectRoot $toolRoot
$gameRootPath = Find-GameRoot -GameRoot $GameRoot -ToolRoot $toolRoot
$paksDirectory = Join-Path $gameRootPath 'SwGame\Content\Paks'
$stockPak = Join-Path $paksDirectory $script:JS4GB_StockPakName
$distDirectory = Join-Path $toolRoot 'dist'
$manifestPath = Join-Path $distDirectory 'manifest.json'
$ownPattern = 'zz_JS4GB_*_P9.pak'
$conflictPatterns = @('z_targetheadroom*.pak', 'z_improved_meshes.pak', 'z_increasedpool*.pak')

function Get-Conflicts {
    @(
        @(foreach ($pattern in $conflictPatterns) {
            Get-ChildItem -LiteralPath $paksDirectory -Filter $pattern -File -ErrorAction SilentlyContinue
        }) | Sort-Object FullName -Unique
    )
}

function Get-Manifest {
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { return $null }
    Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
}

function Get-StaleState {
    # Compares the stock config the dist PAKs were built from with the game's current stock config.
    param($Manifest)
    if (-not $Manifest -or -not $Manifest.PSObject.Properties['stockConfigSha256']) {
        return @{ State = 'Unknown'; Detail = 'The build predates stale-config detection. Rebuild once to enable it.' }
    }
    $repak = Join-Path $toolRoot 'tools\repak\repak.exe'
    if (-not (Test-Path -LiteralPath $repak -PathType Leaf)) {
        # No repak next to the scripts (e.g. built with -RepakPath): fall back to a cheap file-level comparison.
        $item = Get-Item -LiteralPath $stockPak
        if ($Manifest.PSObject.Properties['stockPakLength'] -and
            $item.Length -eq $Manifest.stockPakLength -and $item.LastWriteTimeUtc.ToString('o') -eq $Manifest.stockPakLastWriteUtc) {
            return @{ State = 'Current'; Detail = 'The game PAK is unchanged since the build (file size and date match).' }
        }
        return @{ State = 'Unknown'; Detail = 'The game PAK changed since the build, or could not be compared. Rebuild with build.ps1 to be safe.' }
    }
    try {
        Assert-FileHash -Path $repak -Expected $script:JS4GB_RepakExeSha256
        $current = Get-PakEntryHashes -Repak $repak -Pak $stockPak
        $changed = @()
        foreach ($entry in $Manifest.stockConfigSha256.PSObject.Properties) {
            if (-not $current.Contains($entry.Name) -or $current[$entry.Name] -ne $entry.Value) { $changed += $entry.Name }
        }
        if ($changed.Count -gt 0) {
            return @{ State = 'Stale'; Detail = "The game's own config changed since the build ($($changed -join ', ')). Run build.ps1 again." }
        }
        return @{ State = 'Current'; Detail = 'Built from the same config the game currently ships.' }
    }
    catch {
        return @{ State = 'Unknown'; Detail = "Could not verify: $($_.Exception.Message)" }
    }
}

$manifest = Get-Manifest
$gpus = @(Get-GpuInfo)
$recommended = 'Balanced'
if ($gpus.Count -gt 0) { $recommended = Get-RecommendedPreset -Config $config -VramMb $gpus[0].VramMb }

if ($PSCmdlet.ParameterSetName -eq 'Status') {
    Write-Host "Game install   : $gameRootPath"
    if ($gpus.Count -gt 0) { Write-Host ("GPU            : {0} ({1} MB VRAM) -> suggested preset: {2}" -f $gpus[0].Name, $gpus[0].VramMb, $recommended) }
    else { Write-Host 'GPU            : could not be detected' }
    Write-Host ("Game running   : {0}" -f $(if (@(Get-RunningGameProcess).Count -gt 0) { 'YES (close it before installing)' } else { 'no' }))

    $installed = @(Get-ChildItem -LiteralPath $paksDirectory -Filter $ownPattern -File -ErrorAction SilentlyContinue)
    if ($installed.Count -eq 0) { Write-Host 'Installed      : none (stock game config is in use)' }
    foreach ($file in $installed) {
        $line = "Installed      : $($file.Name)"
        if ($manifest) {
            $known = $manifest.presets.PSObject.Properties | Where-Object { $_.Value.file -eq $file.Name } | Select-Object -First 1
            if ($known) {
                $line += $(if ((Get-FileSha256 -Path $file.FullName) -eq $known.Value.sha256) { ' (matches the build in dist)' } else { ' (DIFFERS from the build in dist)' })
            }
        }
        Write-Host $line
    }
    if ($installed.Count -gt 1) { Write-Warning 'More than one preset is installed. Run Switch-Preset.ps1 with one preset to clean up.' }

    if ($manifest) {
        $state = Get-StaleState -Manifest $manifest
        Write-Host ("Build in dist  : {0} - {1}" -f $state.State, $state.Detail)
    }
    else { Write-Host 'Build in dist  : none. Run build.ps1 first.' }

    $conflicts = @(Get-Conflicts)
    if ($conflicts.Count -gt 0) { Write-Warning "Conflicting older fixes installed: $($conflicts.Name -join ', ')" }
    exit 0
}

# ----------------------------------------------------------------------------- install / remove

if (@(Get-RunningGameProcess).Count -gt 0 -and -not $Force) {
    throw 'Jedi Survivor is running. Close it first (or use -Force); the game only reads PAK files at startup.'
}

if ($Preset -eq 'Auto') {
    $Preset = $recommended
    Write-Host "Auto-selected preset '$Preset' for your GPU."
}

$conflicts = @(Get-Conflicts)
if ($Preset -ne 'Off' -and $conflicts.Count -gt 0) {
    if (-not $DisableConflictingFixes) {
        throw "Conflicting texture fix PAKs are installed: $($conflicts.Name -join ', '). Remove them or rerun with -DisableConflictingFixes."
    }
    foreach ($conflict in $conflicts) {
        $disabledPath = $conflict.FullName + '.disabled-by-js4gb'
        if ($PSCmdlet.ShouldProcess($conflict.FullName, "Rename to $disabledPath")) {
            Move-Item -LiteralPath $conflict.FullName -Destination $disabledPath
        }
    }
}

if ($Preset -ne 'Off') {
    if (-not $manifest) { throw "Build manifest is missing: $manifestPath. Run build.ps1 first." }
    $key = if ($Extras) { "$Preset+$Extras" } else { $Preset }
    $entry = $manifest.presets.PSObject.Properties[$key]
    if (-not $entry) { throw "'$key' is not in the build manifest. Run build.ps1 first (extras variants are built by default)." }
    $expectedHash = $entry.Value.sha256
    $pakName = $entry.Value.file
    $sourcePak = Join-Path $distDirectory $pakName
    if (-not (Test-Path -LiteralPath $sourcePak -PathType Leaf)) { throw "Preset has not been built: $sourcePak" }
    if ((Get-FileSha256 -Path $sourcePak) -ne $expectedHash) { throw 'Preset checksum mismatch in dist. Rebuild with build.ps1.' }

    $state = Get-StaleState -Manifest $manifest
    if ($state.State -eq 'Stale') {
        if (-not $Force) { throw "$($state.Detail) (Installing an out-of-date PAK would revert game-update changes to those files; use -Force to override.)" }
        Write-Warning $state.Detail
    }
    elseif ($state.State -eq 'Unknown') { Write-Warning $state.Detail }
}

foreach ($installed in @(Get-ChildItem -LiteralPath $paksDirectory -Filter $ownPattern -File -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess($installed.FullName, 'Remove installed Jedi Survivor 4 GB preset')) {
        Remove-Item -LiteralPath $installed.FullName -Force
    }
}

if ($Preset -eq 'Off') {
    Write-Host 'Jedi Survivor 4 GB Texture Fix is disabled.'
    exit 0
}

$destinationPak = Join-Path $paksDirectory $pakName
if ($PSCmdlet.ShouldProcess($destinationPak, "Install $key preset")) {
    # Copy under a temporary name first so an interrupted copy can never leave a truncated .pak the game would try to mount.
    $tempPath = $destinationPak + '.tmp'
    try {
        Copy-Item -LiteralPath $sourcePak -Destination $tempPath -Force
        if ((Get-FileSha256 -Path $tempPath) -ne $expectedHash) { throw 'Installed preset failed checksum verification.' }
        Move-Item -LiteralPath $tempPath -Destination $destinationPak -Force
    }
    finally {
        if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
    }
    Write-Host "$key preset installed and verified."
    Write-Host 'Use 1920x1080, ray tracing off, and FSR Quality initially.'
    if ($Extras) { Write-Host "Extras '$Extras' is experimental and unmeasured. If you see no benefit or dislike the shadows, switch back to plain $Preset." }
    if ($Preset -eq 'Balanced') { Write-Host 'Change FSR to Balanced if demanding Koboh areas remain below 30 FPS.' }
}
