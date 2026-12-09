# Changelog

## 1.2.0 - 2026-12-09

### Added
- Experimental, opt-in **ShadowLite** extras pack (`r.Shadow.MaxCSMResolution=1024`, `r.Shadow.MaxResolution=1024`, `r.Shadow.CSM.MaxCascades=3`), built as variants such as `zz_JS4GB_Balanced_ShadowLite_P9.pak`. Install with `Switch-Preset.ps1 -Preset Balanced -Extras ShadowLite` or menu options 9/10. Not measured in-game. Base presets are unchanged.
- `build.ps1 -Extras`; `extras` section in `presets.json`; extras are covered by the sanity checks, `CHANGES.txt` and 18 new tests (81 total).

## 1.1.0 - 2026-12-09

Preset tuning is unchanged: generated PAK contents are identical to 1.0.0 (verified by building both versions from the same stock config and comparing).

### Added
- Game install auto-detection (Steam registry, `libraryfolders.vdf`, appmanifest 1774580, Epic manifests, common EA paths, legacy "next to SwGame" layout). `-GameRoot` still overrides.
- `Start.bat` / `Menu.ps1`: interactive menu for status, build, install, uninstall.
- GPU VRAM detection from the driver's 64-bit value, `-Preset Auto`, and a suggested preset in build/status output.
- `Switch-Preset.ps1 -Status`.
- Stale-config protection: builds record fingerprints of the game's own config files; installing a build made from older config is refused unless `-Force`.
- `dist\CHANGES.txt`: every cvar and texture-group cap each preset changes versus stock.
- Post-build sanity checks (no stock cap raised, no duplicated managed cvar, nothing outside the WindowsNoEditor section changed, one `[TextureQuality@N]` per tier).
- `presets.json`: preset values and texture caps as data.
- `build.ps1 -Preset` (subset) and `-RepakPath` (own repak, still hash-verified).
- `tests\Run-Tests.ps1` (63 checks, synthetic config), GitHub Actions workflow, `Make-Release.ps1` (allow-list zip).

### Changed
- Config entries are extracted byte-exactly (`repak unpack`) instead of through console output.
- PAKs are built with the same PAK version as the game's own PAK (V11 for Patch 9).
- Install is atomic (temp file + checksum, then rename); refuses while the game is running unless `-Force`.

### Fixed
- Repak download forces TLS 1.2 (older Windows 10 defaults to protocols GitHub rejects).
- `-WhatIf` is a true dry run.

## 1.0.0

Initial public builder release: Performance / Balanced / Quality presets built locally from the user's own game files.
