# Steam Deck / Native Linux Guide

## Quick Setup (Desktop Mode)

1. Extract `swe1r-godot-v0.1.1-linux-x86_64.tar.gz` (or clone the repo).
2. Run **`./Launcher.sh`** (or **`./SteamDeck-Einrichten.sh`**) in Desktop Mode — no `sudo`, `pacman`, Proton, or disabling SteamOS read-only mode required.
   On first launch it downloads portable `uv` + Python 3.12 + `pefile` into `.runtime/` and native Linux `Godot 4.7.2` into `engine/` (SHA256-verified).
3. In the GUI Launcher window:
   - Your Steam / Proton installation is scanned automatically (or click **Browse...** to select your Steam, GOG, or PC game folder). Original files are strictly read-only.
   - If existing PC saves (`*.sav` / `tgfd.dat`) are found, leave **Import existing saves** checked to copy them non-destructively into Godot's save directory.
   - Optionally check **HD Pod Models** (`SWE1R-model-overhaul`) or **HD UI Fonts** (`SW_RACER_RE`) — both default to **Off**.
   - Leave **Add SWE1R-Godot to Steam automatically after patching (Gaming Mode)** checked (or click **ADD TO STEAM** / **UPDATE SHORTCUT** anytime afterwards).
   - Click **PATCH & INSTALL** (or **PLAY GAME** once finished).
4. **Gaming Mode Shortcut (Automatic):** Similar to EmuDeck, the Launcher safely closes Desktop Steam (`steam -shutdown`), backs up your existing `shortcuts.vdf`, and inserts/updates a native Linux Non-Steam entry (no Proton, using `Play.sh` and the extracted `application.png` icon). Switch back to **Gaming Mode** and launch **SWE1R-Godot** directly with the **Gamepad** Steam Input template (manual fallback: add `Play.sh` or `SWE1R-Godot.desktop` with Steam Play **unchecked**).

## Supported Original Versions

Both **Steam** and **GOG** PC copies (including wrapped installations with unmodified `.rdata`, `.data`, `.rsrc` sections) are supported natively. Nothing from the original game or third-party mod packs ships inside this release.

## Steam Deck OLED Performance Profile

Passing `--steam-deck` (set automatically by `Launcher.sh` / `SteamDeck-Einrichten.sh` / `Play.sh` when running on Deck) enables the Deck preset on first launch:
- Native `1280x800` (`16:10`) fullscreen
- 85% 3D internal render scale (`2D` menus & HUD stay sharp at native resolution)
- Disables expensive post passes (MSAA / SSAO / SDFGI / SSIL) and caps shadow atlas size to `1024px`
- Target **90 Hz / 90 FPS** in SteamOS Performance overlay (or clamp to 60 Hz for cooler thermals / battery life)

> Performance varies with field size, track, and thermal envelope; 90 FPS is a target profile rather than a universal guarantee across all 25 tracks.

## Verification & Checks

- `bash Launcher.sh --check-runtime` verifies the Python environment and native Linux Godot binary headlessly.
- `python3 tools/tests/test_installer.py` tests path isolation, case folding, save import, Steam detection, and launcher quoting.
