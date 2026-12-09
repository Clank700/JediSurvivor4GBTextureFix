# JediSurvivor_4GB_TextureFix_Builder_P9 v1.2.0

This is a builder release, not a prebuilt PAK release. It contains no original game files and no generated PAKs.

## New in 1.2.0: experimental ShadowLite

Optional variants of each preset (e.g. `Balanced + ShadowLite`) lower shadow-map sizes and use one fewer sun-shadow cascade to cut GPU load on 4 GB cards. It is **opt-in, experimental and not measured in-game**; the three base presets are unchanged. See the README for how to A/B test it.

## What changed in 1.1.0

The preset tuning is **unchanged** from v1.0.0; the generated config is identical. v1.1.0 makes the builder easier and safer to use:

- **Finds your game automatically** (Steam, Epic, EA paths). Extract it anywhere; inside the game folder still works.
- **`Start.bat` menu**: status, build, install Auto/Performance/Balanced/Quality, uninstall.
- **GPU detection** and `-Preset Auto`.
- **`-Status`** shows what is installed and whether it is up to date.
- **Game-update protection**: a build made from older game config is refused instead of silently reverting patch changes. Rebuild after each game update.
- **`dist\CHANGES.txt`** lists exactly what each preset changes.
- Safer install (atomic copy, checksum, refuses while the game runs), sanity checks on generated files, TLS 1.2 fix for the repak download.
- `presets.json` holds the numbers, so they can be tweaked without editing code.

## Verification

Checked with an automated test suite (81 checks) and by comparing generated output with v1.0.0. **Not re-tested in-game**; the Balanced preset was tested in-game on a 4 GB card for v1.0.0.

## Upgrading from v1.0.0

Replace the `TextureFix4GB` folder contents, run `Start.bat`, choose 2 (build) then 5 (Balanced).

## Known limitations

- Only 4 GB VRAM has been tested in-game; Auto's choice for other sizes is a suggestion.
- PAKs are not byte-identical between builds (content is).
- Presets are full copies of two game config files, hence the stale-build check.

## Uninstall

Menu option 7, `Switch-Preset.ps1 -Preset Off`, or delete `SwGame\Content\Paks\zz_JS4GB_*_P9.pak`. Never delete the original `pakchunk...` files.
