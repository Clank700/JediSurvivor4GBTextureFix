# Self-contained tests. Uses a synthetic "stock" config (no game files needed), packs it into a fake game install,
# then runs the real build.ps1 and Switch-Preset.ps1 against it in child processes.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1 [-RepakPath C:\path\repak.exe]
#
# Without -RepakPath the pinned repak release is downloaded (and hash-verified) like a normal build.
[CmdletBinding()]
param([string]$RepakPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
. (Join-Path $repoRoot 'lib\JS4GB.ps1')
$psExe = (Get-Process -Id $PID).Path

$script:pass = 0; $script:fail = 0
function Assert-That {
    param([bool]$Condition, [string]$Name)
    if ($Condition) { $script:pass++; Write-Host "  ok   $Name" }
    else { $script:fail++; Write-Host "  FAIL $Name" -ForegroundColor Red }
}
function Invoke-Child {
    # Runs a script in a child PowerShell; returns exit code + combined output without throwing.
    param([string]$Script, [string[]]$Arguments)
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $out = & $psExe -NoProfile -ExecutionPolicy Bypass -File $Script @Arguments 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    [pscustomobject]@{ Code = $code; Output = $out }
}

# ---------------------------------------------------------------- synthetic stock config
$groups = @(
    'World,4096,2048', 'WorldNormalMap,4096,2048', 'WorldSpecular,4096,2048', 'Character,4096,2048', 'CharacterNormalMap,4096,2048',
    'CharacterSpecular,4096,2048', 'Weapon,2048,2048', 'WeaponNormalMap,2048,2048', 'WeaponSpecular,2048,2048', 'Vehicle,4096,2048',
    'VehicleNormalMap,4096,2048', 'VehicleSpecular,4096,2048', 'Cinematic,4096,2048', 'Effects,4096,2048', 'EffectsNotFiltered,4096,2048',
    'Skybox,8192,4096', 'UI,2048,', 'Lightmap,2048,', 'RenderTarget,2048,', 'MobileFlattened,4096,2048', 'ProcBuilding_Face,4096,2048',
    'ProcBuilding_LightMap,4096,', 'Shadowmap,2048,', 'ColorLookupTable,2048,', 'Terrain_Heightmap,4096,2048', 'Terrain_Weightmap,4096,2048',
    'Bokeh,256,', 'IESLightProfile,2048,', 'Pixels2D,2048,', 'HierarchicalLOD,4096,2048', 'Project04,1024,2048', 'Project06,512,2048',
    'Project19,4096,', 'Project21,2048,'
)
$lodLines = foreach ($g in $groups) {
    $p = $g -split ','
    $opt = if ($p[2]) { ",OptionalMaxLODSize=$($p[2])" } else { '' }
    "+TextureLODGroups=(Group=TEXTUREGROUP_$($p[0]),LODBias=0,NumStreamedMips=-1,MipGenSettings=TMGS_SimpleAverage,MinLODSize=1,MaxLODSize=$($p[1])$opt,MinMagFilter=`"aniso`",MipFilter=`"point`")"
}
$stockDevice = @"
[CPUPerfTesting DeviceProfile]
+CVars=respawn.RenderDecals=0

[Windows DeviceProfile]
DeviceType=Windows
BaseProfileName=
+TextureLODGroups=(Group=TEXTUREGROUP_World,LODBias=0,MaxLODSize=4096)

[WindowsNoEditor DeviceProfile]
DeviceType=Windows
BaseProfileName=Windows
+CVars=r.TemporalAA.Upsampling=1
+CVars=r.Streaming.PoolSize=3000
+CVars=D3D12.DynamicTexturePoolSize=1
+CVars=respawn.Streaming.MaxScreenSize=1920
+Cvars=r.UseParallelLightVisibilityUpdates=1
+CVars=r.Shadow.MaxCSMResolution=2048
+Cvars=r.Shadow.MaxResolution=4096
$($lodLines -join "`n")

[iPad DeviceProfile]
+CVars=r.Foo=1
"@ + "`n"
$stockScalability = @"

[ScalabilitySettings]
PerfIndexValues_ResolutionQuality="100 100 100 100 100"

[ShadowQuality@0]
r.VolumetricFog.GridPixelSize=32

[TextureQuality@1]
r.Streaming.MipBias=1

[TextureQuality@2]
r.Streaming.MipBias=1

[TextureQuality@3]
r.Streaming.MipBias=1

[EffectsQuality@3]
r.SSS.HalfRes=1
"@ + "`n"

# ---------------------------------------------------------------- sandbox: <tmp>\Game\TextureFix4GB next to <tmp>\Game\SwGame
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('js4gb-test-' + [Guid]::NewGuid().ToString('N'))
$game = Join-Path $tmp 'Game'
$tool = Join-Path $game 'TextureFix4GB'
$paks = Join-Path $game 'SwGame\Content\Paks'
$stockPak = Join-Path $paks 'pakchunk0-WindowsNoEditor.pak'
try {
    New-Item -ItemType Directory -Path $tool, $paks -Force | Out-Null
    Copy-Item (Join-Path $repoRoot 'presets.json') $tool
    Copy-Item (Join-Path $repoRoot '*.ps1') $tool
    Copy-Item (Join-Path $repoRoot 'lib') $tool -Recurse
    $repak = Ensure-Repak -ProjectRoot $tool -RepakPath $RepakPath
    $buildArgs = @(); if ($RepakPath) { $buildArgs = @('-RepakPath', $RepakPath) }

    $stage = Join-Path $tmp 'stage'
    Write-Utf8File -Path (Join-Path $stage 'SwGame\Config\DefaultDeviceProfiles.ini') -Content $stockDevice
    Write-Utf8File -Path (Join-Path $stage 'SwGame\Config\DefaultScalability.ini') -Content $stockScalability
    Invoke-Repak -Repak $repak -Arguments @('pack', '-q', '--version', 'V11', $stage, $stockPak) | Out-Null

    $config = Read-Presets -ProjectRoot $repoRoot

    Write-Host 'Build'
    $r = Invoke-Child (Join-Path $tool 'build.ps1') $buildArgs   # no -GameRoot: exercises "tool folder next to SwGame" detection
    Assert-That ($r.Code -eq 0) 'build.ps1 exits 0'
    if ($r.Code -ne 0) { Write-Host $r.Output }
    $dist = Join-Path $tool 'dist'
    foreach ($n in 'Performance', 'Balanced', 'Quality') {
        Assert-That (Test-Path (Join-Path $dist "zz_JS4GB_${n}_P9.pak")) "$n PAK exists"
    }
    foreach ($f in 'manifest.json', 'checksums.sha256', 'CHANGES.txt') { Assert-That (Test-Path (Join-Path $dist $f)) "$f written" }
    $manifest = Get-Content (Join-Path $dist 'manifest.json') -Raw | ConvertFrom-Json
    Assert-That (@($manifest.stockConfigSha256.PSObject.Properties).Count -eq 2) 'manifest records stock config hashes'
    Assert-That ($manifest.presets.Balanced.sha256 -eq (Get-FileSha256 (Join-Path $dist 'zz_JS4GB_Balanced_P9.pak'))) 'manifest hash matches Balanced PAK'

    Write-Host 'Preset contents'
    $stockLods = Get-LodMap -Text $stockDevice
    foreach ($n in 'Performance', 'Balanced', 'Quality') {
        $pak = Join-Path $dist "zz_JS4GB_${n}_P9.pak"
        $entries = @(Invoke-Repak -Repak $repak -Arguments @('list', $pak))
        Assert-That ($entries.Count -eq 2) "$n PAK contains only the two config files"
        $dev = Get-PakEntryText -Repak $repak -Pak $pak -Entry $script:JS4GB_ConfigEntries[0]
        $scal = Get-PakEntryText -Repak $repak -Pak $pak -Entry $script:JS4GB_ConfigEntries[1]
        $problems = @(Test-PresetOutput -StockDevice $stockDevice -NewDevice $dev -StockScalability $stockScalability -NewScalability $scal)
        Assert-That ($problems.Count -eq 0) "$n passes invariants"
        $lods = Get-LodMap -Text $dev
        $cv = Get-SectionCvars -Text $dev
        Assert-That ($cv['r.Streaming.MemoryTargetHeadroomMb'] -eq [string]$config.presets.$n.settings.MemoryHeadroom) "$n headroom cvar"
        Assert-That ($cv['r.TemporalAA.Upsampling'] -eq '1') "$n keeps unrelated stock cvars"
        Assert-That ($lods['TEXTUREGROUP_UI'].Max -eq 2048 -and $lods['TEXTUREGROUP_Bokeh'].Max -eq 256) "$n leaves preserved groups alone"
        Assert-That ($lods['TEXTUREGROUP_Skybox'].Max -eq 2048) "$n caps Skybox at 2048"
        Assert-That ($lods['TEXTUREGROUP_Project04'].Max -eq 1024 -and $lods['TEXTUREGROUP_Project06'].Max -eq 512) "$n never raises a stock cap"
        Assert-That ($scal -match '(?m)^r\.Streaming\.MipBias=' + $config.presets.$n.settings.MipBias + '$') "$n MipBias in scalability"
    }
    $bal = Get-LodMap -Text (Get-PakEntryText -Repak $repak -Pak (Join-Path $dist 'zz_JS4GB_Balanced_P9.pak') -Entry $script:JS4GB_ConfigEntries[0])
    Assert-That ($bal['TEXTUREGROUP_World'].Max -eq 2048 -and $bal['TEXTUREGROUP_WorldNormalMap'].Max -eq 1024) 'Balanced: color 2K, normals 1K'
    $perf = Get-LodMap -Text (Get-PakEntryText -Repak $repak -Pak (Join-Path $dist 'zz_JS4GB_Performance_P9.pak') -Entry $script:JS4GB_ConfigEntries[0])
    Assert-That ($perf['TEXTUREGROUP_World'].Max -eq 1024 -and $perf['TEXTUREGROUP_WorldSpecular'].Max -eq 512 -and $perf['TEXTUREGROUP_Project19'].Max -eq 1024) 'Performance: 1K color, 512 specular, 1K project groups'
    $qual = Get-LodMap -Text (Get-PakEntryText -Repak $repak -Pak (Join-Path $dist 'zz_JS4GB_Quality_P9.pak') -Entry $script:JS4GB_ConfigEntries[0])
    Assert-That ($qual['TEXTUREGROUP_WorldNormalMap'].Max -eq 2048 -and $qual['TEXTUREGROUP_WorldSpecular'].Max -eq 1024) 'Quality: normals 2K, specular 1K'

    Write-Host 'Extras (ShadowLite)'
    foreach ($n in 'Performance', 'Balanced', 'Quality') {
        $xpak = Join-Path $dist "zz_JS4GB_${n}_ShadowLite_P9.pak"
        Assert-That (Test-Path $xpak) "$n+ShadowLite PAK exists"
        $xdev = Get-PakEntryText -Repak $repak -Pak $xpak -Entry $script:JS4GB_ConfigEntries[0]
        $xscal = Get-PakEntryText -Repak $repak -Pak $xpak -Entry $script:JS4GB_ConfigEntries[1]
        $xcv = Get-SectionCvars -Text $xdev
        Assert-That ($xcv['r.Shadow.MaxCSMResolution'] -eq '1024' -and $xcv['r.Shadow.CSM.MaxCascades'] -eq '3') "$n+ShadowLite sets the shadow cvars"
        $xnames = @((Get-ExtraCvars -Extra $config.extras.ShadowLite).Keys)
        Assert-That (@(Test-PresetOutput -StockDevice $stockDevice -NewDevice $xdev -StockScalability $stockScalability -NewScalability $xscal -ExtraCvars $xnames).Count -eq 0) "$n+ShadowLite passes invariants (stock duplicates replaced)"
        Assert-That ((@([regex]::Matches($xdev, '(?mi)^\+CVars=r\.Shadow\.MaxResolution=')).Count) -eq 1) "$n+ShadowLite leaves exactly one MaxResolution line"
        $basePak = Join-Path $dist "zz_JS4GB_${n}_P9.pak"
        $baseCv = Get-SectionCvars -Text (Get-PakEntryText -Repak $repak -Pak $basePak -Entry $script:JS4GB_ConfigEntries[0])
        Assert-That ($baseCv['r.Shadow.MaxCSMResolution'] -eq '2048') "base $n preset keeps the stock shadow cvar"
    }
    Assert-That ($manifest.presets.PSObject.Properties['Balanced+ShadowLite'].Value.extras -eq 'ShadowLite') 'manifest records the extras variant'

    Write-Host 'Reproducibility'
    # repak's multithreaded packer may order index entries differently between runs, so compare entry contents, not file bytes.
    $before = (Get-PakEntryHashes -Repak $repak -Pak (Join-Path $dist 'zz_JS4GB_Balanced_P9.pak')).GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" } | Sort-Object
    $r = Invoke-Child (Join-Path $tool 'build.ps1') $buildArgs
    Assert-That ($r.Code -eq 0) 'second build exits 0'
    if ($r.Code -ne 0) { Write-Host $r.Output }
    $after = (Get-PakEntryHashes -Repak $repak -Pak (Join-Path $dist 'zz_JS4GB_Balanced_P9.pak')).GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" } | Sort-Object
    Assert-That (($before -join '|') -eq ($after -join '|')) 'rebuilding gives identical PAK contents'

    Write-Host 'Invariant checker catches problems'
    $good = New-DeviceProfiles -StockText $stockDevice -Config $config -Preset $config.presets.Balanced
    $goodScal = New-Scalability -StockText $stockScalability -Preset $config.presets.Balanced
    $raised = $good -replace '(Group=TEXTUREGROUP_Project04,.*?MaxLODSize=)1024', '${1}4096'
    Assert-That (@(Test-PresetOutput -StockDevice $stockDevice -NewDevice $raised -StockScalability $stockScalability -NewScalability $goodScal).Count -gt 0) 'detects a raised cap'
    $dup = $good -replace '(?m)^\+CVars=r\.Streaming\.PoolSize=3000$', "+CVars=r.Streaming.PoolSize=3000`n+CVars=r.Streaming.PoolSize=3000"
    Assert-That (@(Test-PresetOutput -StockDevice $stockDevice -NewDevice $dup -StockScalability $stockScalability -NewScalability $goodScal).Count -gt 0) 'detects a duplicated managed cvar'
    $threw = $false; try { New-DeviceProfiles -StockText '[Other]' -Config $config -Preset $config.presets.Balanced | Out-Null } catch { $threw = $true }
    Assert-That $threw 'fails loudly when the stock section is missing'

    Write-Host 'Helpers'
    Assert-That ((Get-RecommendedPreset -Config $config -VramMb 2048) -eq 'Performance') 'VRAM 2 GB -> Performance'
    Assert-That ((Get-RecommendedPreset -Config $config -VramMb 4095) -eq 'Balanced') 'VRAM 4 GB (4095 MB as drivers report) -> Balanced'
    Assert-That ((Get-RecommendedPreset -Config $config -VramMb 6144) -eq 'Quality') 'VRAM 6 GB -> Quality'
    Assert-That ((Find-GameRoot -GameRoot $game) -eq $game) 'Find-GameRoot accepts an explicit root'
    $threw = $false; try { Find-GameRoot -GameRoot $tmp | Out-Null } catch { $threw = $true }
    Assert-That $threw 'Find-GameRoot rejects a folder without the game'

    Write-Host 'Switch-Preset'
    $sw = Join-Path $tool 'Switch-Preset.ps1'
    $r = Invoke-Child $sw @('-Status')
    Assert-That ($r.Code -eq 0 -and $r.Output -match 'Installed\s+: none') 'status: nothing installed'
    Assert-That ($r.Output -match 'Current') 'status: build is current'
    $r = Invoke-Child $sw @('-Preset', 'Balanced', '-WhatIf')
    Assert-That (-not (Test-Path (Join-Path $paks 'zz_JS4GB_Balanced_P9.pak'))) '-WhatIf installs nothing'
    $r = Invoke-Child $sw @('-Preset', 'Balanced')
    Assert-That ($r.Code -eq 0 -and (Test-Path (Join-Path $paks 'zz_JS4GB_Balanced_P9.pak'))) 'installs Balanced'
    Assert-That (-not (Test-Path (Join-Path $paks 'zz_JS4GB_Balanced_P9.pak.tmp'))) 'no temp file left behind'
    $r = Invoke-Child $sw @('-Preset', 'Performance')
    Assert-That ((@(Get-ChildItem $paks -Filter 'zz_JS4GB_*_P9.pak')).Count -eq 1 -and (Test-Path (Join-Path $paks 'zz_JS4GB_Performance_P9.pak'))) 'switching leaves exactly one preset'
    $r = Invoke-Child $sw @('-Status')
    Assert-That ($r.Output -match 'matches the build in dist') 'status: installed PAK matches dist'
    $r = Invoke-Child $sw @('-Preset', 'Balanced', '-Extras', 'ShadowLite')
    Assert-That ($r.Code -eq 0 -and (Test-Path (Join-Path $paks 'zz_JS4GB_Balanced_ShadowLite_P9.pak')) -and @(Get-ChildItem $paks -Filter 'zz_JS4GB_*_P9.pak').Count -eq 1) 'installs Balanced+ShadowLite (replacing the previous preset)'
    $r = Invoke-Child $sw @('-Preset', 'Balanced', '-Extras', 'Nope')
    Assert-That ($r.Code -ne 0) 'unknown extras pack is rejected'
    $r = Invoke-Child $sw @('-Preset', 'Balanced')

    New-Item (Join-Path $paks 'z_targetheadroom_old.pak') -ItemType File | Out-Null
    $r = Invoke-Child $sw @('-Preset', 'Balanced')
    Assert-That ($r.Code -ne 0 -and $r.Output -match 'Conflicting') 'refuses with conflicting fixes installed'
    $r = Invoke-Child $sw @('-Preset', 'Balanced', '-DisableConflictingFixes')
    Assert-That ($r.Code -eq 0 -and (Test-Path (Join-Path $paks 'z_targetheadroom_old.pak.disabled-by-js4gb'))) '-DisableConflictingFixes renames them'

    # Simulate a game update that changes a stock config file.
    $updatedStage = Join-Path $tmp 'stage2'
    Write-Utf8File -Path (Join-Path $updatedStage 'SwGame\Config\DefaultDeviceProfiles.ini') -Content $stockDevice
    Write-Utf8File -Path (Join-Path $updatedStage 'SwGame\Config\DefaultScalability.ini') -Content ($stockScalability + "`n[NewSection]`nfoo=1`n")
    Invoke-Repak -Repak $repak -Arguments @('pack', '-q', '--version', 'V11', $updatedStage, $stockPak) | Out-Null
    # The tool folder must have no repak here (when the suite downloaded repak, it sits in tools\repak and would defeat the fallback test).
    $localRepak = Join-Path $tool 'tools\repak\repak.exe'
    $repakKeep = Join-Path $tmp 'repak-keep.exe'
    Copy-Item $repak $repakKeep -Force
    if (Test-Path -LiteralPath $localRepak) { Remove-Item -LiteralPath $localRepak -Force }
    $r = Invoke-Child $sw @('-Status')
    Assert-That ($r.Output -match 'Unknown.*changed since the build') 'status without repak: file-level fallback notices the change'
    New-Item -ItemType Directory -Path (Join-Path $tool 'tools\repak') -Force | Out-Null
    Copy-Item $repakKeep $localRepak -Force
    $r = Invoke-Child $sw @('-Status')
    Assert-That ($r.Output -match 'Stale') 'status: detects a game update'
    $r = Invoke-Child $sw @('-Preset', 'Quality')
    Assert-That ($r.Code -ne 0 -and $r.Output -match 'changed since the build') 'refuses to install a stale build'
    $r = Invoke-Child $sw @('-Preset', 'Quality', '-Force')
    Assert-That ($r.Code -eq 0) '-Force overrides the stale check'
    $r = Invoke-Child (Join-Path $tool 'build.ps1') $buildArgs
    Assert-That ($r.Code -eq 0) 'rebuild after the update succeeds'
    $r = Invoke-Child $sw @('-Status')
    Assert-That ($r.Output -match 'Current') 'status: current again after rebuild'

    $r = Invoke-Child $sw @('-Preset', 'Off')
    Assert-That ($r.Code -eq 0 -and (@(Get-ChildItem $paks -Filter 'zz_JS4GB_*_P9.pak')).Count -eq 0) 'Off removes the PAK'
    Assert-That ((Get-Item $stockPak).Length -gt 0 -and (Test-Path $stockPak)) 'stock game PAK is untouched'
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed"
if ($script:fail -gt 0) { exit 1 }
