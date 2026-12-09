# Star Wars Jedi: Survivor 4 GB VRAM Texture Fix

A legally safer builder for texture-streaming presets for **Star Wars Jedi: Survivor PC Patch 9** on very low VRAM GPUs, especially 4 GB cards.

This is meant for players whose textures or meshes look extremely low quality after Patch 9. Four gigabytes of VRAM is below the game's official PC minimum, so the goal is damage control:

- stop the constant "PS2 texture" collapse
- keep terrain, clothing, faces, and props readable
- reduce VRAM paging stalls
- make 1080p with FSR feel playable on a 4 GB card

In my own testing on a 4 GB VRAM card, the **Balanced** preset fixed the broken texture behavior and was the best starting point.

## Why Is This A Builder Instead Of Just 3 PAK Files?

Because I do not want to redistribute EA/Respawn game files.

The working presets are PAK files that contain edited copies of Jedi Survivor configuration files. Even though those files are "just config," they still come from the game. Uploading prebuilt PAKs would be easier for users, but it could also mean redistributing copyrighted game content.

So this release does it the safer way:

1. You download this builder.
2. It finds your own legally installed copy of the game.
3. It extracts the required config files from that copy.
4. It applies the 4 GB VRAM preset changes.
5. It builds the three PAK files locally on your PC.

That means the public GitHub release contains no original game files. The final PAKs are created on your machine from your own game install.

## Download

Go to the **Releases** page and download:

```text
JediSurvivor_4GB_TextureFix_Builder_P9.zip
```

Extract it anywhere. The builder finds the game automatically (see [Game Detection](#game-detection)). It is also fine to extract it inside the game folder, next to `SwGame`, as in older versions:

```text
STAR WARS Jedi Survivor\TextureFix4GB\Start.bat
STAR WARS Jedi Survivor\SwGame\Content\Paks\pakchunk0-WindowsNoEditor.pak
```

## Quick Start: The Menu (Easiest)

1. Close the game.
2. Double-click `TextureFix4GB\Start.bat`.
3. Choose **2** to build the presets from your game files. This is needed once, and again after every game update.
4. Choose **3** to install the preset picked for your GPU, or **5** to install Balanced directly (recommended for 4 GB cards).

The menu also offers status (option 1), Performance (4), Quality (6), uninstall (7, which returns the game to its stock config), and a view of what each preset changes (8).

## Manual Install (Transparent Option)

Manual copying is the most transparent method: you can see exactly which `.pak` file goes into the game folder, and uninstalling is just deleting that one file.

1. Close the game.
2. Open the `TextureFix4GB` folder and double-click `Build-Presets.bat`. This builds the three presets only; it installs nothing.
3. Open `TextureFix4GB\dist`.
4. Copy one file, for example `zz_JS4GB_Balanced_P9.pak`, into `SwGame\Content\Paks`.

No original `pakchunk...` files are modified.

To test another preset, close the game, delete the current `zz_JS4GB_*_P9.pak` from `SwGame\Content\Paks`, and copy in a different one. Only one preset should be installed at once.

There is also `Build-And-Install-Balanced.bat`, which builds the presets and installs Balanced in one step. It is a convenience; manual copying is still the easiest to verify.

## Command Line (Switch-Preset.ps1 and build.ps1)

Run these from the `TextureFix4GB` folder, or pass the full path to the script. Windows PowerShell 5.1 (built into Windows 10/11) is enough.

```powershell
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Status
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Preset Auto
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Preset Balanced
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Preset Performance
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Preset Quality
powershell -ExecutionPolicy Bypass -File .\Switch-Preset.ps1 -Preset Off
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

| Option | What it does |
|---|---|
| `-Status` | Shows the game folder, detected GPU and suggested preset, whether the game is running, which preset is installed, whether it matches the build in `dist`, and whether the build is stale. Changes nothing. |
| `-Preset Auto` | Installs the preset suggested for your GPU's VRAM (see [Which Preset Should I Use?](#which-preset-should-i-use)). |
| `-Preset Balanced` / `Performance` / `Quality` | Installs that preset. |
| `-Extras ShadowLite` | With `-Preset`, installs the experimental ShadowLite variant (see above). |
| `-Preset Off` | Removes this tool's PAK, returning the game to its stock config. |
| `-GameRoot "C:\Path\To\STAR WARS Jedi Survivor"` | Uses this folder (the one containing `SwGame`) instead of auto-detection. Works with any script that accepts it, including `build.ps1`. |
| `-Force` | Installs even if the game is running, or if the build is stale. Use only if you understand the risk; see [Troubleshooting](#troubleshooting). |
| `-DisableConflictingFixes` | Renames older conflicting texture-fix PAKs (`z_targetheadroom*.pak`, `z_improved_meshes.pak`, `z_increasedpool*.pak`) to `*.disabled-by-js4gb` instead of stopping. |
| `-WhatIf` | Dry run. Shows what would change without changing anything. |
| `build.ps1 -Preset Balanced` | Builds only the named preset(s). Default is all three. |
| `build.ps1 -Extras @()` | Builds only the base presets, no extras variants. |
| `build.ps1 -RepakPath "C:\Tools\repak.exe"` | Uses your own `repak.exe` instead of downloading one. It must match the pinned SHA-256. |

Switch-Preset also writes nothing into the game folder except the `zz_JS4GB_*_P9.pak` file it installs (and any conflicting PAK renamed by `-DisableConflictingFixes`).

## Game Detection

When `-GameRoot` is not given, the builder looks in this order:

1. The folder that contains the `TextureFix4GB` folder, if it holds `SwGame` (the legacy layout).
2. Steam: the install registered for app 1774580 (from `libraryfolders.vdf` and `appmanifest_1774580.acf`), plus any `Jedi Survivor` folder in a Steam library's `common` directory.
3. Epic Games: installed-game manifests in `ProgramData\Epic\...`.
4. Common EA/Origin install paths under Program Files.

If none match, the builder stops and asks you to re-run with `-GameRoot`.

## What Gets Created

After building, `TextureFix4GB\dist` contains:

```text
zz_JS4GB_Performance_P9.pak
zz_JS4GB_Balanced_P9.pak
zz_JS4GB_Quality_P9.pak
CHANGES.txt               what each preset changes versus your stock config
manifest.json             build record used for status and stale-config checks
checksums.sha256
```

Open `CHANGES.txt` (or menu option 8) to see every changed cvar and every texture group cap for each preset.

## Which Preset Should I Use?

Start with:

```text
zz_JS4GB_Balanced_P9.pak
```

| Preset | Use this if... | Auto picks it when GPU VRAM is |
|---|---|---|
| Performance | Balanced is still too slow or textures take too long to recover. | Under 3.5 GB |
| Balanced | Recommended first test for 4 GB VRAM. | 3.5 GB to under 5 GB |
| Quality | Balanced runs comfortably and you want to risk more texture detail. | 5 GB or more |

`Auto` and the GPU line in `-Status` read the driver's 64-bit VRAM value, so a 4 GB card is reported as 4 GB. Important: the presets were tuned and tested by the original author on a **4 GB card only**. The Auto choice for 5 GB and larger cards is a suggestion, not a tested result.

## Experimental Extras: ShadowLite

On a 4 GB card the GPU, not only VRAM, is often the bottleneck, and shadows are one of the biggest costs. The build also creates optional variants of every preset with a **ShadowLite** pack on top, for example `zz_JS4GB_Balanced_ShadowLite_P9.pak`:

| cvar | ShadowLite value |
|---|---|
| `r.Shadow.MaxCSMResolution` | 1024 |
| `r.Shadow.MaxResolution` | 1024 |
| `r.Shadow.CSM.MaxCascades` | 3 |

Expect less GPU time and a little less VRAM, at the cost of softer and shorter-range shadows. Install it from the menu (options 9/10) or with `Switch-Preset.ps1 -Preset Balanced -Extras ShadowLite`. Going back is just installing the plain preset.

**This is experimental and has not been measured in-game.** These are standard Unreal Engine 4 cvars, and the base presets are completely unchanged, but I could not confirm the exact effect size for this game. Because a device-profile value takes priority over the in-game Scalability menu, the shadow quality slider will no longer raise these limits while ShadowLite is installed.

To check whether it helps you: play the same demanding scene (for example a Koboh open area) for a minute with plain Balanced, then with Balanced + ShadowLite, and compare average FPS and 1% lows in MSI Afterburner or CapFrameX. Keep it only if the numbers improve and you like the look. The packs are data in `presets.json` under `extras`, so you can add your own.

## Recommended Game Settings

For a 4 GB card, start with:

- Resolution: 1920x1080
- Ray tracing: Off
- FSR: Quality first, Balanced if heavy areas are still below 30 FPS
- Graphics preset: Medium or Low, then adjust shadows/effects downward first

Do not expect 60 FPS everywhere. A good result on 4 GB VRAM is "not broken anymore," not "looks like an 8 GB card."

## After A Game Update

The presets contain a full copy of the game's `DefaultDeviceProfiles.ini` and `DefaultScalability.ini`. If the game patches those files and the preset is not rebuilt, the preset silently reverts those patch changes.

To protect against this, each build records fingerprints of the game's own two files. After a game update:

1. Run `Switch-Preset.ps1 -Status` (or menu option 1). It reports whether the build in `dist` is **Current** or **Stale**.
2. Re-run `build.ps1` (or menu option 2) to rebuild from the updated game files.
3. Install the preset again.

Switch-Preset refuses to install a stale build unless you pass `-Force`.

## What This Changes

These presets do not include replacement textures. They only override texture streaming configuration.

The presets adjust:

- VRAM headroom reserved for non-texture resources
- minimum texture streaming pool
- dedicated mesh streaming pool
- per-texture mip bias
- texture upload rate
- effective screen size used for texture streaming decisions
- maximum texture size for selected texture groups

Balanced keeps important color textures up to 2K where possible, while capping many normals and secondary maps at 1K to reduce VRAM pressure.

The numbers live in `presets.json`. You can edit preset settings or texture caps there without changing any code, then rebuild. Preserved groups (UI, lightmaps, render targets, shadow maps and similar) are listed there too and are never touched. The builder also refuses to produce a preset that raises any stock texture cap or duplicates a managed cvar.

## Troubleshooting

**"Could not find your Jedi Survivor install automatically."**
Re-run with the folder that contains `SwGame`:
```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1 -GameRoot "C:\Path\To\STAR WARS Jedi Survivor"
```

**"The game's own config changed since the build" (Stale).**
The game was updated after you built. Run `build.ps1` again, then install. Use `-Force` only if you accept reverted patch changes in those two files.

**"Build in dist: Unknown" or "The build predates stale-config detection."**
Rebuild once with `build.ps1`. This is harmless and enables the check.

**"Conflicting texture fix PAKs are installed."**
An older workaround is still in `SwGame\Content\Paks`. Either delete the listed `z_targetheadroom*.pak`, `z_improved_meshes.pak` or `z_increasedpool*.pak` files yourself, or re-run with `-DisableConflictingFixes` (the files are renamed, not deleted). Running two texture fixes at once is not supported.

**"Jedi Survivor is running."**
Close the game first. The game only reads PAK files at startup. `-Force` overrides this check, but the change will not take effect until the next launch.

**"More than one preset is installed."**
Run `Switch-Preset.ps1 -Preset <one of them>` to leave exactly one.

**Checksum or hash errors.**
Rebuild with `build.ps1`. If the repak download fails, check your internet connection, or download `repak` from the official release yourself and pass it with `-RepakPath`.

## Testing And Releases (For Developers)

- `tests\Run-Tests.ps1` runs the automated test suite. It uses a synthetic copy of the config, so no game files are needed. The same test script runs in GitHub Actions (`.github\workflows\test.yml`) on every push and pull request.
- `Make-Release.ps1` creates `release\JediSurvivor_4GB_TextureFix_Builder_P9.zip` and its `.sha256.txt`. The zip is built from an explicit allow-list of scripts and documentation, so `source\`, `build\`, `dist\`, `tools\` and any generated PAK are never included.

## Source And Privacy

The public repo intentionally does **not** include:

- extracted stock game configuration files
- prebuilt PAKs containing game-derived config files
- the `repak` executable
- local build folders
- private paths from my machine

The builder downloads the open-source `repak` packaging tool (v0.2.3) from its official GitHub release over TLS 1.2, verifies its SHA-256 hash, extracts the config files from your installed game, builds the three local PAKs, and verifies the output.

## Known Limitations And Ideas

- **Builds are not byte-identical between runs.** The PAK packer does not produce the same bytes each time, but the packed content (the two config files) is identical. Compare the content, not the file hash, when checking a rebuild.
- **Presets are full copies of two game files.** That is why a game update makes them stale. A smaller loose-overlay config approach could make the mod patch-proof, but it is unverified for this game and is **not implemented**.
- **Extra streaming cvar names** such as `r.Streaming.MemoryTargetHeadroomMb` were not independently confirmed from public sources. They are carried over from the original preset work.
- **Only 4 GB VRAM has been tested in-game.** The Auto choices for other VRAM sizes are suggestions.

## Built With Codex

This fix, builder, documentation, packaging, and verification workflow were created start-to-finish with OpenAI Codex / GPT-5 as a coding assistant. The actual working result was tested on a 4 GB VRAM card before public release.

The v1.1.0 changes (auto-detection, menu, status, stale-config protection, tests and release packaging) were verified with the automated tests and by comparing generated output with v1.0.0. They have not been re-tested in the game.

## Credits

Built after community investigation into the Patch 9 texture streaming issue. The original public workaround showed that changing texture streaming headroom could fix broken textures, but its settings were too blunt for some 4 GB cards.

This project uses a more conservative 4 GB-focused set of presets.
