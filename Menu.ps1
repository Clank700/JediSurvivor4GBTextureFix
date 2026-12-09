[CmdletBinding()]
param([string]$GameRoot)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptArgs = @()
if ($GameRoot) { $scriptArgs += @('-GameRoot', $GameRoot) }

function Invoke-Step {
    param([string]$Script, [string[]]$Arguments)
    try { & (Join-Path $PSScriptRoot $Script) @Arguments @scriptArgs }
    catch { Write-Host ''; Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red }
}

while ($true) {
    Write-Host ''
    Write-Host '=== Jedi Survivor 4 GB Texture Fix ===' -ForegroundColor Cyan
    Write-Host ' 1) Status (game folder, GPU, what is installed, is it up to date)'
    Write-Host ' 2) Build presets from my game files (needed once, and after game updates)'
    Write-Host ' 3) Install Auto (preset chosen from my GPU VRAM)'
    Write-Host ' 4) Install Performance'
    Write-Host ' 5) Install Balanced   (recommended for 4 GB)'
    Write-Host ' 6) Install Quality'
    Write-Host ' 7) Uninstall (back to stock config)'
    Write-Host ' 8) Show what each preset changes (dist\CHANGES.txt)'
    Write-Host ' 9) Install Balanced + ShadowLite    (EXPERIMENTAL: smaller shadows, less GPU load)'
    Write-Host '10) Install Performance + ShadowLite (EXPERIMENTAL)'
    Write-Host ' 0) Exit'
    $choice = Read-Host 'Choose'
    switch ($choice) {
        '1' { Invoke-Step 'Switch-Preset.ps1' @('-Status') }
        '2' { Invoke-Step 'build.ps1' @() }
        '3' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Auto') }
        '4' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Performance') }
        '5' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Balanced') }
        '6' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Quality') }
        '7' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Off') }
        '8' {
            $report = Join-Path $PSScriptRoot 'dist\CHANGES.txt'
            if (Test-Path -LiteralPath $report) { Start-Process notepad.exe -ArgumentList "`"$report`"" }
            else { Write-Host 'Nothing built yet. Choose option 2 first.' -ForegroundColor Yellow }
        }
        '9' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Balanced', '-Extras', 'ShadowLite') }
        '10' { Invoke-Step 'Switch-Preset.ps1' @('-Preset', 'Performance', '-Extras', 'ShadowLite') }
        '0' { return }
        default { Write-Host 'Please enter a number from the menu.' -ForegroundColor Yellow }
    }
}
