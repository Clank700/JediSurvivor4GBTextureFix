# Shared helpers for the Jedi Survivor 4 GB Texture Fix scripts. Dot-source this file; it only defines functions.
# Compatible with Windows PowerShell 5.1 and PowerShell 7.

$script:JS4GB_RepakVersion = '0.2.3'
$script:JS4GB_RepakUrl = 'https://github.com/trumank/repak/releases/download/v0.2.3/repak_cli-x86_64-pc-windows-msvc.zip'
$script:JS4GB_RepakArchiveSha256 = '6720d602144d75df477a99d5bedb6ea780997546afc335901d4937cafeaa73fa'
$script:JS4GB_RepakExeSha256 = 'fcd538e5994b9bb833622d425ae346f4e0692f02d4b0025114a559f9b6286022'
$script:JS4GB_StockPakName = 'pakchunk0-WindowsNoEditor.pak'
$script:JS4GB_ConfigEntries = @('SwGame/Config/DefaultDeviceProfiles.ini', 'SwGame/Config/DefaultScalability.ini')
$script:JS4GB_SteamAppId = '1774580'
$script:JS4GB_Utf8NoBom = New-Object Text.UTF8Encoding($false)

# CVars this tool owns inside [WindowsNoEditor DeviceProfile]. Stock lines for them are removed and re-added.
$script:JS4GB_ManagedCvars = @(
    'r.Streaming.PoolSize', 'D3D12.DynamicTexturePoolSize', 'D3D12.AdjustTexturePoolSizeBasedOnBudget',
    'r.Streaming.MemoryTargetHeadroomMb', 'r.Streaming.RetentionTargetHeadroomMb', 'r.Streaming.MinimumPoolSize',
    'r.Streaming.PoolSizeForMeshes', 'r.Streaming.UsePerTextureBias', 'respawn.Streaming.MipBiasOnlyTextures',
    'r.Streaming.LimitPoolSizeToVRAM', 'r.Streaming.MaxEffectiveScreenSize', 'respawn.Streaming.MaxScreenSize',
    'r.Streaming.AmortizeCPUToGPUCopy', 'r.Streaming.MaxNumTexturesToStreamPerFrame', 'r.Streaming.MinMipForSplitRequest'
)

# ---------------------------------------------------------------- generic helpers

function Get-FileSha256 {
    param([Parameter(Mandatory)][string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-FileHash {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Expected)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Required file is missing: $Path" }
    $actual = Get-FileSha256 -Path $Path
    if ($actual -ne $Expected) { throw "SHA-256 mismatch for $Path. Expected $Expected, got $actual." }
}

function Assert-ChildPath {
    param([Parameter(Mandatory)][string]$Parent, [Parameter(Mandatory)][string]$Child)
    $parentPath = [IO.Path]::GetFullPath($Parent).TrimEnd('\') + '\'
    $childPath = [IO.Path]::GetFullPath($Child)
    if (-not $childPath.StartsWith($parentPath, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to modify a path outside $Parent`: $Child"
    }
}

function Reset-Directory {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Path)
    Assert-ChildPath -Parent $Root -Child $Path
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
    New-Item -ItemType Directory -Path $Path -Force | Out-Null
}

function Write-Utf8File {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Content)
    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    [IO.File]::WriteAllText($Path, $Content, $script:JS4GB_Utf8NoBom)
}

function Read-Presets {
    param([Parameter(Mandatory)][string]$ProjectRoot)
    $path = Join-Path $ProjectRoot 'presets.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "presets.json is missing: $path" }
    Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

# ---------------------------------------------------------------- repak

function Ensure-Repak {
    # Returns the path of a hash-verified repak.exe. -RepakPath lets you supply your own copy (still hash-checked).
    param([Parameter(Mandatory)][string]$ProjectRoot, [string]$RepakPath)

    if ($RepakPath) {
        Assert-FileHash -Path $RepakPath -Expected $script:JS4GB_RepakExeSha256
        return [IO.Path]::GetFullPath($RepakPath)
    }

    $repak = Join-Path $ProjectRoot 'tools\repak\repak.exe'
    $archive = Join-Path $ProjectRoot 'tools\repak_cli-v0.2.3-windows-x64.zip'
    $repakDir = Split-Path -Parent $repak
    New-Item -ItemType Directory -Path (Split-Path -Parent $archive) -Force | Out-Null

    if (-not (Test-Path -LiteralPath $repak -PathType Leaf)) {
        if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) {
            Write-Host "Downloading repak v$script:JS4GB_RepakVersion from $script:JS4GB_RepakUrl"
            # Older Windows 10 builds default to TLS 1.0/1.1, which GitHub rejects.
            try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
            $oldProgress = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
            try { Invoke-WebRequest -UseBasicParsing $script:JS4GB_RepakUrl -OutFile $archive }
            finally { $ProgressPreference = $oldProgress }
        }
        Assert-FileHash -Path $archive -Expected $script:JS4GB_RepakArchiveSha256
        if (Test-Path -LiteralPath $repakDir) {
            Assert-ChildPath -Parent $ProjectRoot -Child $repakDir
            Remove-Item -LiteralPath $repakDir -Recurse -Force
        }
        Expand-Archive -LiteralPath $archive -DestinationPath $repakDir -Force
    }
    Assert-FileHash -Path $repak -Expected $script:JS4GB_RepakExeSha256
    return $repak
}

function Invoke-Repak {
    param([Parameter(Mandatory)][string]$Repak, [Parameter(Mandatory)][string[]]$Arguments)
    $out = & $Repak @Arguments
    if ($LASTEXITCODE -ne 0) { throw "repak $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
    return $out
}

function Get-PakEntryText {
    # Byte-exact extraction (repak unpack) so non-ASCII text can never be mangled by console code pages.
    param([Parameter(Mandatory)][string]$Repak, [Parameter(Mandatory)][string]$Pak, [Parameter(Mandatory)][string]$Entry)
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('js4gb-' + [Guid]::NewGuid().ToString('N'))
    try {
        Invoke-Repak -Repak $Repak -Arguments @('unpack', '-q', '-o', $tmp, '-i', $Entry, $Pak) | Out-Null
        $file = Join-Path $tmp ($Entry -replace '/', '\')
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Entry $Entry was not found in $Pak" }
        $text = $script:JS4GB_Utf8NoBom.GetString([IO.File]::ReadAllBytes($file))
        if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        return (($text -replace "`r`n", "`n").TrimEnd("`r", "`n") + "`n")
    }
    finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-PakEntryHashes {
    # entry path -> SHA-256 of that entry's contents (repak hash-list)
    param([Parameter(Mandatory)][string]$Repak, [Parameter(Mandatory)][string]$Pak)
    $map = [ordered]@{}
    foreach ($line in (Invoke-Repak -Repak $Repak -Arguments @('hash-list', $Pak))) {
        if ($line -match '^([0-9a-fA-F]{64})\s+(.+?)\s*$') { $map[$Matches[2]] = $Matches[1].ToLowerInvariant() }
    }
    return $map
}

function Get-PakInfo {
    param([Parameter(Mandatory)][string]$Repak, [Parameter(Mandatory)][string]$Pak)
    $info = @{ Version = $null; MountPoint = $null }
    foreach ($line in (Invoke-Repak -Repak $Repak -Arguments @('info', $Pak))) {
        if ($line -match '^version:\s*(\S+)') { $info.Version = $Matches[1] }
        if ($line -match '^mount point:\s*(\S+)') { $info.MountPoint = $Matches[1] }
    }
    return $info
}

# ---------------------------------------------------------------- environment detection

function Test-GameRoot {
    param([string]$Path)
    -not [string]::IsNullOrWhiteSpace($Path) -and
        (Test-Path -LiteralPath (Join-Path $Path ('SwGame\Content\Paks\' + $script:JS4GB_StockPakName)) -PathType Leaf)
}

function Get-SteamLibraryPaths {
    $steamRoots = New-Object Collections.Generic.List[string]
    foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam', 'HKCU:\Software\Valve\Steam') {
        try {
            $props = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach ($name in 'InstallPath', 'SteamPath') {
                if ($props.PSObject.Properties[$name] -and $props.$name) { $steamRoots.Add(($props.$name -replace '/', '\')) }
            }
        } catch { }
    }
    $libraries = New-Object Collections.Generic.List[string]
    foreach ($root in ($steamRoots | Select-Object -Unique)) {
        $libraries.Add($root)
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libraries.Add(($m.Groups[1].Value -replace '\\\\', '\'))
            }
        }
    }
    return @($libraries | Select-Object -Unique)
}

function Get-GameRootCandidates {
    # Ordered list of places the game may live: Steam libraries (via appmanifest), Epic manifests, common EA paths.
    $candidates = New-Object Collections.Generic.List[string]

    foreach ($library in (Get-SteamLibraryPaths)) {
        $steamapps = Join-Path $library 'steamapps'
        $manifest = Join-Path $steamapps "appmanifest_$script:JS4GB_SteamAppId.acf"
        if (Test-Path -LiteralPath $manifest -PathType Leaf) {
            $m = [regex]::Match((Get-Content -LiteralPath $manifest -Raw), '"installdir"\s+"([^"]+)"')
            if ($m.Success) { $candidates.Add((Join-Path $steamapps ('common\' + $m.Groups[1].Value))) }
        }
        $common = Join-Path $steamapps 'common'
        if (Test-Path -LiteralPath $common -PathType Container) {
            foreach ($dir in (Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Jedi.*Survivor' })) {
                $candidates.Add($dir.FullName)
            }
        }
    }

    $epic = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    if ($env:ProgramData -and (Test-Path -LiteralPath $epic -PathType Container)) {
        foreach ($item in (Get-ChildItem -LiteralPath $epic -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
            try {
                $json = Get-Content -LiteralPath $item.FullName -Raw | ConvertFrom-Json
                if ($json.DisplayName -match 'Jedi.*Survivor' -and $json.InstallLocation) { $candidates.Add($json.InstallLocation) }
            } catch { }
        }
    }

    foreach ($base in $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
        if (-not $base) { continue }
        foreach ($rel in 'EA Games\STAR WARS Jedi Survivor', 'EA Games\Star Wars Jedi Survivor', 'Origin Games\STAR WARS Jedi Survivor', 'EA Games\STAR WARS Jedi- Survivor') {
            $candidates.Add((Join-Path $base $rel))
        }
    }
    return @($candidates | Select-Object -Unique)
}

function Find-GameRoot {
    # Priority: explicit -GameRoot, the folder containing the tool folder (legacy layout), then auto-detection.
    param([string]$GameRoot, [string]$ToolRoot)

    if (-not [string]::IsNullOrWhiteSpace($GameRoot)) {
        $full = [IO.Path]::GetFullPath($GameRoot)
        if (-not (Test-GameRoot $full)) { throw "No Jedi Survivor install found at -GameRoot '$full' (expected SwGame\Content\Paks\$script:JS4GB_StockPakName)." }
        return $full
    }
    if ($ToolRoot) {
        $parent = Split-Path -Parent ([IO.Path]::GetFullPath($ToolRoot))
        if (Test-GameRoot $parent) { return $parent }
    }
    foreach ($candidate in (Get-GameRootCandidates)) {
        if (Test-GameRoot $candidate) { return [IO.Path]::GetFullPath($candidate) }
    }
    throw ('Could not find your Jedi Survivor install automatically. Re-run with -GameRoot "C:\Path\To\STAR WARS Jedi Survivor" ' +
        '(the folder that contains SwGame).')
}

function Get-GpuInfo {
    # Real VRAM per adapter. Win32_VideoController.AdapterRAM is capped at 4 GB, so read the driver's 64-bit value first.
    $gpus = New-Object Collections.Generic.List[object]
    $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    try {
        foreach ($sub in (Get-ChildItem -LiteralPath $classKey -ErrorAction Stop | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
            try {
                $p = Get-ItemProperty -LiteralPath $sub.PSPath -ErrorAction Stop
                $raw = $null
                foreach ($prop in 'HardwareInformation.qwMemorySize', 'HardwareInformation.MemorySize') {
                    if ($p.PSObject.Properties[$prop]) { $raw = $p.PSObject.Properties[$prop].Value; break }
                }
                if ($null -eq $raw) { continue }
                $desc = if ($p.PSObject.Properties['DriverDesc']) { [string]$p.DriverDesc } else { 'Unknown GPU' }
                if ($raw -is [byte[]]) {
                    $padded = New-Object byte[] 8; [Array]::Copy($raw, $padded, [Math]::Min(8, $raw.Length))
                    $bytes = [BitConverter]::ToUInt64($padded, 0)
                } else { $bytes = [uint64]$raw }
                if ($bytes -gt 0) { $gpus.Add([pscustomobject]@{ Name = $desc; VramMb = [int]($bytes / 1MB) }) }
            } catch { }
        }
    } catch { }

    if ($gpus.Count -eq 0) {
        try {
            foreach ($v in (Get-CimInstance Win32_VideoController -ErrorAction Stop)) {
                if ($v.AdapterRAM) { $gpus.Add([pscustomobject]@{ Name = [string]$v.Name; VramMb = [int]([uint64]$v.AdapterRAM / 1MB) }) }
            }
        } catch { }
    }
    return @($gpus | Sort-Object VramMb -Descending)
}

function Get-RecommendedPreset {
    # Maps VRAM to a preset by the ranges in presets.json. Presets were only tuned/tested on 4 GB cards.
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][int]$VramMb)
    foreach ($p in $Config.presets.PSObject.Properties) {
        if ($VramMb -ge $p.Value.vramMbFrom -and $VramMb -lt $p.Value.vramMbBelow) { return $p.Name }
    }
    return 'Balanced'
}

function Get-RunningGameProcess {
    @(Get-Process -Name 'SwGame-Win64-Shipping', 'JediSurvivor' -ErrorAction SilentlyContinue)
}

# ---------------------------------------------------------------- config transforms

function Get-TextureLimit {
    param([Parameter(Mandatory)][string]$Group, [Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Preset)
    if (@($Config.preserveGroups) -contains $Group) { return $null }
    foreach ($cap in $Preset.caps) {
        if ($Group -match $cap.match) { return [int]$cap.max }
    }
    return $null
}

function Set-LodLimit {
    param([Parameter(Mandatory)][string]$Line, [Parameter(Mandatory)][int]$Limit)
    $maxMatch = [regex]::Match($Line, '(?<!Optional)MaxLODSize=(\d+)')
    if ($maxMatch.Success -and [int]$maxMatch.Groups[1].Value -gt $Limit) {
        $Line = [regex]::Replace($Line, '(?<!Optional)MaxLODSize=\d+', "MaxLODSize=$Limit", 1)
    }
    $optionalMatch = [regex]::Match($Line, 'OptionalMaxLODSize=(\d+)')
    if ($optionalMatch.Success -and [int]$optionalMatch.Groups[1].Value -gt $Limit) {
        $Line = [regex]::Replace($Line, 'OptionalMaxLODSize=\d+', "OptionalMaxLODSize=$Limit", 1)
    }
    return $Line
}

$script:JS4GB_SectionPattern = '(?ms)^\[WindowsNoEditor DeviceProfile\]\r?\n.*?(?=^\[|\z)'

function Get-ExtraCvars {
    # Ordered name -> value map for an extras pack (empty when $Extra is null).
    param($Extra)
    $map = [ordered]@{}
    if ($Extra) { foreach ($p in $Extra.cvars.PSObject.Properties) { $map[$p.Name] = [string]$p.Value } }
    return $map
}

function New-DeviceProfiles {
    param([Parameter(Mandatory)][string]$StockText, [Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Preset, $Extra)

    $s = $Preset.settings
    $extraCvars = Get-ExtraCvars -Extra $Extra
    $match = [regex]::Match($StockText, $script:JS4GB_SectionPattern)
    if (-not $match.Success) { throw 'The stock WindowsNoEditor DeviceProfile section was not found. A game update may have changed the file layout.' }

    $sectionLines = $match.Value.TrimEnd("`r", "`n") -split '\r?\n'
    $result = New-Object Collections.Generic.List[string]
    $inserted = $false

    foreach ($line in $sectionLines) {
        $cvarMatch = [regex]::Match($line, '^\+CVars=([^=]+)=')
        if ($cvarMatch.Success -and ($script:JS4GB_ManagedCvars -contains $cvarMatch.Groups[1].Value -or $extraCvars.Contains($cvarMatch.Groups[1].Value))) { continue }
        if (-not $cvarMatch.Success) {
            # Stock files also contain '+Cvars=' (different case); treat those the same way for extras.
            $ci = [regex]::Match($line, '^\+CVars=([^=]+)=', 'IgnoreCase')
            if ($ci.Success -and $extraCvars.Contains($ci.Groups[1].Value)) { continue }
        }

        if (-not $inserted -and $line.StartsWith('+TextureLODGroups=', [StringComparison]::Ordinal)) {
            $result.Add("+CVars=r.Streaming.PoolSize=3000")
            $result.Add("+CVars=D3D12.DynamicTexturePoolSize=1")
            $result.Add("+CVars=D3D12.AdjustTexturePoolSizeBasedOnBudget=1")
            $result.Add("+CVars=r.Streaming.MemoryTargetHeadroomMb=$($s.MemoryHeadroom)")
            $result.Add("+CVars=r.Streaming.RetentionTargetHeadroomMb=$($s.RetentionHeadroom)")
            $result.Add("+CVars=r.Streaming.MinimumPoolSize=$($s.MinimumPool)")
            $result.Add("+CVars=r.Streaming.PoolSizeForMeshes=$($s.MeshPool)")
            $result.Add("+CVars=r.Streaming.UsePerTextureBias=1")
            $result.Add("+CVars=respawn.Streaming.MipBiasOnlyTextures=1")
            $result.Add("+CVars=r.Streaming.LimitPoolSizeToVRAM=1")
            $result.Add("+CVars=r.Streaming.MaxEffectiveScreenSize=$($s.MaxScreenSize)")
            $result.Add("+CVars=respawn.Streaming.MaxScreenSize=$($s.MaxScreenSize)")
            $result.Add("+CVars=r.Streaming.AmortizeCPUToGPUCopy=1")
            $result.Add("+CVars=r.Streaming.MaxNumTexturesToStreamPerFrame=$($s.TexturesPerFrame)")
            $result.Add("+CVars=r.Streaming.MinMipForSplitRequest=1")
            foreach ($name in $extraCvars.Keys) { $result.Add("+CVars=$name=$($extraCvars[$name])") }
            $inserted = $true
        }

        $groupMatch = [regex]::Match($line, '^\+TextureLODGroups=\(Group=([^,\s]+)')
        if ($groupMatch.Success) {
            $limit = Get-TextureLimit -Group $groupMatch.Groups[1].Value -Config $Config -Preset $Preset
            if ($null -ne $limit) { $line = Set-LodLimit -Line $line -Limit $limit }
        }
        $result.Add($line)
    }

    if (-not $inserted) { throw 'The stock Windows profile did not contain TextureLODGroups.' }

    $newSection = ($result -join "`n") + "`n"
    return [regex]::Replace(
        $StockText, $script:JS4GB_SectionPattern,
        [Text.RegularExpressions.MatchEvaluator]{ param($unused) $newSection }, 1
    ).Replace("`r`n", "`n")
}

function New-Scalability {
    param([Parameter(Mandatory)][string]$StockText, [Parameter(Mandatory)]$Preset)

    $s = $Preset.settings
    $withoutTextureTiers = [regex]::Replace(
        $StockText.Replace("`r`n", "`n"), '(?ms)^\[TextureQuality@[0-3]\]\n.*?(?=^\[|\z)', ''
    ).TrimEnd()

    $tiers = New-Object Collections.Generic.List[string]
    foreach ($tier in 0..3) {
        $tiers.Add(@"
[TextureQuality@$tier]
r.Streaming.MipBias=$($s.MipBias)
r.Streaming.UsePerTextureBias=1
r.Streaming.AmortizeCPUToGPUCopy=1
r.Streaming.MaxNumTexturesToStreamPerFrame=$($s.TexturesPerFrame)
r.Streaming.Boost=1
r.MaxAnisotropy=$($s.Anisotropy)
r.VT.MaxAnisotropy=$($s.Anisotropy)
r.Streaming.LimitPoolSizeToVRAM=1
r.Streaming.MaxEffectiveScreenSize=$($s.MaxScreenSize)
"@.Trim())
    }
    return ($withoutTextureTiers + "`n`n" + ($tiers -join "`n`n") + "`n").Replace("`r`n", "`n").Replace("`r", "`n")
}

# ---------------------------------------------------------------- verification and reporting

function Get-LodMap {
    # group -> 'Max/OptionalMax' for every TextureLODGroups line in the WindowsNoEditor section
    param([Parameter(Mandatory)][string]$Text)
    $map = [ordered]@{}
    $section = [regex]::Match($Text, $script:JS4GB_SectionPattern)
    if (-not $section.Success) { return $map }
    foreach ($line in ($section.Value -split '\r?\n')) {
        $g = [regex]::Match($line, '^\+TextureLODGroups=\(Group=([^,\s]+)')
        if (-not $g.Success) { continue }
        $max = [regex]::Match($line, '(?<!Optional)MaxLODSize=(\d+)')
        $opt = [regex]::Match($line, 'OptionalMaxLODSize=(\d+)')
        $map[$g.Groups[1].Value] = [pscustomobject]@{
            Max = if ($max.Success) { [int]$max.Groups[1].Value } else { $null }
            Optional = if ($opt.Success) { [int]$opt.Groups[1].Value } else { $null }
        }
    }
    return $map
}

function Get-SectionCvars {
    param([Parameter(Mandatory)][string]$Text)
    $map = @{}
    $section = [regex]::Match($Text, $script:JS4GB_SectionPattern)
    if (-not $section.Success) { return $map }
    foreach ($line in ($section.Value -split '\r?\n')) {
        $m = [regex]::Match($line, '^\+CVars=([^=]+)=(.*)$', 'IgnoreCase')
        if ($m.Success) { $map[$m.Groups[1].Value] = $m.Groups[2].Value }
    }
    return $map
}

function Test-PresetOutput {
    # Invariants the generated files must satisfy relative to the stock files. Returns a list of problems (empty = OK).
    param(
        [Parameter(Mandatory)][string]$StockDevice, [Parameter(Mandatory)][string]$NewDevice,
        [Parameter(Mandatory)][string]$StockScalability, [Parameter(Mandatory)][string]$NewScalability,
        [string[]]$ExtraCvars = @()
    )
    $problems = New-Object Collections.Generic.List[string]
    $stockNorm = $StockDevice.Replace("`r`n", "`n")

    $a = [regex]::Match($stockNorm, $script:JS4GB_SectionPattern)
    $b = [regex]::Match($NewDevice, $script:JS4GB_SectionPattern)
    if (-not $a.Success -or -not $b.Success) { $problems.Add('WindowsNoEditor section missing'); return $problems }

    if ($stockNorm.Substring(0, $a.Index) -ne $NewDevice.Substring(0, $b.Index) -or
        $stockNorm.Substring($a.Index + $a.Length) -ne $NewDevice.Substring($b.Index + $b.Length)) {
        $problems.Add('Content outside [WindowsNoEditor DeviceProfile] differs from stock')
    }

    $stockLods = Get-LodMap -Text $stockNorm
    $newLods = Get-LodMap -Text $NewDevice
    if ($stockLods.Count -ne $newLods.Count) { $problems.Add("TextureLODGroups count changed: $($stockLods.Count) -> $($newLods.Count)") }
    foreach ($g in $stockLods.Keys) {
        if (-not $newLods.Contains($g)) { $problems.Add("Group removed: $g"); continue }
        $o = $stockLods[$g]; $n = $newLods[$g]
        if ($null -ne $o.Max -and $n.Max -gt $o.Max) { $problems.Add("$g MaxLODSize raised: $($o.Max) -> $($n.Max)") }
        if ($null -ne $o.Optional -and $n.Optional -gt $o.Optional) { $problems.Add("$g OptionalMaxLODSize raised: $($o.Optional) -> $($n.Optional)") }
    }

    $sectionText = $b.Value
    foreach ($cvar in (@($script:JS4GB_ManagedCvars) + @($ExtraCvars))) {
        $count = ([regex]::Matches($sectionText, '(?m)^\+CVars=' + [regex]::Escape($cvar) + '=')).Count
        if ($count -ne 1) { $problems.Add("CVar $cvar appears $count times (expected 1)") }
    }

    foreach ($tier in 0..3) {
        $count = ([regex]::Matches($NewScalability, "(?m)^\[TextureQuality@$tier\]\s*$")).Count
        if ($count -ne 1) { $problems.Add("[TextureQuality@$tier] appears $count times (expected 1)") }
    }
    $stockOther = [regex]::Replace($StockScalability.Replace("`r`n", "`n"), '(?ms)^\[TextureQuality@[0-3]\]\n.*?(?=^\[|\z)', '').TrimEnd()
    if (-not $NewScalability.StartsWith($stockOther, [StringComparison]::Ordinal)) {
        $problems.Add('Non-texture scalability sections differ from stock')
    }
    return $problems
}

function Get-ChangeReport {
    param(
        [Parameter(Mandatory)][string]$PresetName, [Parameter(Mandatory)][string]$StockDevice, [Parameter(Mandatory)][string]$NewDevice,
        [string[]]$ExtraCvars = @()
    )
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("=== $PresetName ===")
    $oldCv = Get-SectionCvars -Text $StockDevice; $newCv = Get-SectionCvars -Text $NewDevice
    [void]$sb.AppendLine('Streaming CVars (stock -> preset):')
    foreach ($cvar in (@($script:JS4GB_ManagedCvars) + @($ExtraCvars))) {
        $o = if ($oldCv.ContainsKey($cvar)) { $oldCv[$cvar] } else { '(not set)' }
        $n = if ($newCv.ContainsKey($cvar)) { $newCv[$cvar] } else { '(not set)' }
        $flag = if ($o -ne $n) { '*' } else { ' ' }
        [void]$sb.AppendLine(("  {0} {1,-48} {2,10} -> {3}" -f $flag, $cvar, $o, $n))
    }
    $oldL = Get-LodMap -Text $StockDevice; $newL = Get-LodMap -Text $NewDevice
    [void]$sb.AppendLine('Texture groups capped (MaxLODSize / OptionalMaxLODSize):')
    $changed = 0
    foreach ($g in $oldL.Keys) {
        $o = $oldL[$g]; $n = $newL[$g]
        if ($o.Max -ne $n.Max -or $o.Optional -ne $n.Optional) {
            $changed++
            [void]$sb.AppendLine(("    {0,-40} {1}/{2} -> {3}/{4}" -f $g, $o.Max, $o.Optional, $n.Max, $n.Optional))
        }
    }
    [void]$sb.AppendLine("  $changed of $($oldL.Count) groups changed; all others are unchanged.")
    [void]$sb.AppendLine()
    return $sb.ToString()
}
