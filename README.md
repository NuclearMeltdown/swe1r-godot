# SWE1R-Godot

Unofficial open-source **Godot 4** engine reimplementation of *Star Wars Episode I: Racer* (1999), licensed under **GNU GPL-3.0**.

> **Legal & Asset-Free Notice**
>
> - This repository and its binary releases contain **zero** original assets, executables, 3D models, textures, tracks, sounds, music, cutscenes, localization strings, or save files from *Star Wars Episode I: Racer*, and **zero** bundled third-party mod assets.
> - You must supply your own legally owned PC copy of *Star Wars Episode I: Racer* (**Steam** or **GOG**). The built-in GUI Launcher reads your original installation strictly **read-only** to convert local assets into Godot-ready game data on your machine.
> - *SWE1R-Godot* is an independent, non-commercial clean-room fan reimplementation and is **not affiliated with or endorsed by Lucasfilm Ltd., Disney, LucasArts, or Aspyr**.

---

## What Is SWE1R-Godot?

*SWE1R-Godot* rebuilds the 1999 PC classic inside **Godot 4.7** with faithful handling physics, original data tables, modern dynamic lighting and volumetric VFX, native Linux / Steam Deck support, original save-file import, and WebRTC P2P online multiplayer.

### Key Features

- **1:1 Gameplay Parity:** Authentic podracer physics, heat/boost/repair mechanics, all 25 tracks across 4 circuits, 23 racers and podracers, pit droids, parts upgrades, classic PC menus, and native save-file format compatibility.
- **Cross-Platform GUI Launcher & Auto-Patcher:** Native **Windows (`x64`)** and **Linux / Steam Deck (`x86_64`)** support. Automatically scans for **Steam** and **GOG** installations (supporting SteamStub-wrapped Steam copies without touching or bypassing DRM) or lets you browse manually. On **Steam Deck / Linux**, a built-in one-click **Add to Steam (Gaming Mode)** option registers `SWE1R-Godot` directly in Steam's `shortcuts.vdf` (native Linux, no Proton) after safely closing Steam so you can launch straight from Gaming Mode.
- **Non-Destructive Save-File Import:** Automatically detects original PC pilot saves (`*.sav`) and track records (`tgfd.dat`) from your Steam or GOG install — or any folder via **Import Saves...** — and copies them safely into Godot's save directory without overwriting existing port saves.
- **Optional Community HD Packs (OFF by default):** Stock 1999 visuals are the default. If desired, opt-in checkboxes in the Launcher download and install Digger's **HD Pod Models** (`Full` or `Lite`) and `SW_RACER_RE` **HD UI Fonts** in one click.
- **Modern Rendering & Volumetric VFX:** Dynamic directional/pod lighting, glowing engine thrusters, volumetric exhaust contrails and crackling energy binders, widescreen aspect support, and a built-in **Steam Deck OLED performance preset** (`--steam-deck`).
- **Cantina Bar Online Multiplayer:** Host or join up to **12-player** P2P races over WebRTC with 6-character room codes, live Cantina lobby chat and ready states, holographic pod selection, and track voting (signaling Worker source included in [`server/worker/`](server/worker/README.md)).

---

## Screenshots & Visual Tour

### 1. GUI Launcher & Auto-Patcher

| Setup & Steam/GOG Auto-Detection | Optional Community HD Packs |
| :---: | :---: |
| ![GUI Launcher Setup](docs/screenshots/01_launcher_setup.png) | ![GUI Launcher HD Options](docs/screenshots/02_launcher_hd_options.png) |
| Fresh setup view: Steam/GOG auto-detection, non-destructive save import (`ANAKIN`, `CORE` + track records), and optional HD packs unchecked by default. | Ready-to-play state after patching, with optional **HD Pod Models** (`Full` / `Lite`) and **HD UI Fonts** checked for opt-in installation. |

### 2. Classic 1999 Stock vs. Optional HD Enhancements

Both comparison shots show the default **1999 Stock** visuals converted solely from your PC copy (left) alongside the optional **Digger HD Pod Overhaul + `SW_RACER_RE` HD UI Fonts** (right):

![Vehicle Select Stock vs HD Comparison](docs/screenshots/13_compare_workshop_hd.png)
*Vehicle Select side-by-side: authentic 1999 pod geometry and classic bitmap fonts (left) vs. optional Digger HD Pod Overhaul and crisp `SW_RACER_RE` HD UI Fonts (right).*

![Hangar Inspect Stock vs HD Comparison](docs/screenshots/14_compare_inspect_hd.png)
*Hangar Inspect side-by-side: close-up of classic low-poly chassis and textures (left) vs. high-detail HD pod geometry, emissive lights, and sharp UI text (right).*

### 3. Authentic Menus

| Classic PC Title / Main Menu | Cantina Holographic Hub |
| :---: | :---: |
| ![Classic PC Main Menu](docs/screenshots/03_main_menu.png) | ![Cantina Holographic Hub](docs/screenshots/04_main_menu_cantina.png) |
| Faithful 1:1 recreation of the classic 1999 PC Title / Main Menu rendered live over Anakin's podracer. | Cantina holographic main hub for Tournament, Free Play, Time Attack, Settings, and Multiplayer. |

### 4. Cantina Bar Online Multiplayer

| Multiplayer Hub & Callsign | 6-Digit Room Keypad |
| :---: | :---: |
| ![Cantina Bar Multiplayer Home](docs/screenshots/05_mp_cantina_home.png) | ![Holographic Room Keypad](docs/screenshots/06_mp_cantina_numpad.png) |
| Cantina Bar multiplayer hub: set your pilot callsign and host or join a P2P WebRTC room. | Holographic 6-character room-code keypad for joining a friend's lobby. |

| Live Cantina Lobby Roster | Holographic Pod Selection | Holographic Track Voting |
| :---: | :---: | :---: |
| ![Cantina Lobby Roster](docs/screenshots/07_mp_cantina_lobby.png) | ![Multiplayer Pod Select](docs/screenshots/08_mp_holo_pod_select.png) | ![Multiplayer Track Vote](docs/screenshots/09_mp_holo_track_vote.png) |
| Live Cantina lobby roster showing connected pilots and ready states. | Holographic multiplayer podracer picker with live stats. | Interactive holographic track voting before race start. |

### 5. Ingame Racing

![Tatooine Boonta Classic](docs/screenshots/10_race_tatooine.png)
*Boonta Classic (Tatooine): Mos Espa grandstands, twin thruster plumes, and crackling energy binder.*

| Ando Prime — Beedo's Wild Ride | Baroonda — Baroo Coast |
| :---: | :---: |
| ![Ando Prime](docs/screenshots/11_race_ando_prime.png) | ![Baroonda](docs/screenshots/12_race_baroonda.png) |
| Snow canyon on Ando Prime with Ben Quadinaros' four-engine pod and dynamic shadows. | High-speed canyon run on Baroonda with volumetric contrails and fiery atmosphere. |

---

## Quick Start

### Option A — Windows (`x64`)

1. Download **`swe1r-godot-v0.1.3-win64.zip`** from [GitHub Releases](https://github.com/NuclearMeltdown/swe1r-godot/releases/tag/v0.1.3) and extract it to a writable folder.
2. Run **`SWE1R-Godot.exe`** (single GUI launcher executable — on first run it creates an isolated Python `.venv` with `pefile` if needed).
3. Confirm your auto-detected **Steam** or **GOG** folder (or click **Browse...**), optionally toggle **Import existing saves** or the off-by-default **HD Packs**, and click **Patch & Install**.
4. Click **Play Game** in the Launcher (or run **`SWE1R-Godot.exe --play`** directly for shortcuts).
   - *Optional:* Having `ffmpeg` on `PATH` enables automatic conversion of the original intro/cutscene videos.

### Option B — Linux / Steam Deck (`x86_64`)

Runs **natively on Linux** (Vulkan / OpenGL) — no `sudo`, `pacman`, Proton, or disabling SteamOS read-only mode required:

1. Download **`swe1r-godot-v0.1.3-linux-x86_64.tar.gz`** from [GitHub Releases](https://github.com/NuclearMeltdown/swe1r-godot/releases/tag/v0.1.3) and extract it.
2. In Desktop Mode (or terminal), run **`./SWE1R-Godot`** (single executable — on first launch it automatically downloads portable `uv`/Python and native Linux Godot 4.7.2 into local subfolders).
3. Point the Launcher at your **Steam/Proton** or **GOG** install of *Star Wars Episode I: Racer*, configure optional save import or HD packs, and leave **Add SWE1R-Godot to Steam automatically after patching** checked (or click **Add to Steam** afterwards).
4. Click **Patch & Install** — the Launcher backs up `shortcuts.vdf`, safely shuts down Desktop Steam (`steam -shutdown`) so edits are preserved, and adds a native Linux Non-Steam entry (`./SWE1R-Godot --play`, no Proton) with the official SWE1R cover artwork + a subtle Godot corner badge. Switch back to **Gaming Mode** and launch directly.
   - See [docs/steam-deck.md](docs/steam-deck.md) for the Steam Deck OLED performance preset details and direct `--play` launch.

### Option C — Running from Source

```bash
git clone https://github.com/NuclearMeltdown/swe1r-godot.git
cd swe1r-godot
```

- **Windows:** run `python tools/bootstrap.py --launch` (or build the single launcher EXE via `python tools/build_launchers.py`)
- **Linux / Steam Deck:** run `./SWE1R-Godot`

Source checkouts omit large engine and extension binaries; `tools/bootstrap.py --launch` and `./SWE1R-Godot` automatically bootstrap portable Godot 4.7.2, `webrtc-native` 1.2.2, and `pefile` locally on first launch.

---

## Optional Community HD Packs & Credits

- **HD Pod Models (Optional):** [Digger-github/SWE1R-model-overhaul](https://github.com/Digger-github/SWE1R-model-overhaul)
- **HD UI Fonts (Optional):** [tim-tim707/SW_RACER_RE](https://github.com/tim-tim707/SW_RACER_RE)
- **WebRTC GDExtension:** [godotengine/webrtc-native](https://github.com/godotengine/webrtc-native) (MIT)
- **Engine & Badge Icon:** [Godot Engine 4.7](https://godotengine.org/) (MIT; Godot logo © Andrea Calabró, CC-BY 4.0)
- **Port Author:** [NuclearMeltdown](https://github.com/NuclearMeltdown)
- **License:** [GNU General Public License v3.0](LICENSE)
