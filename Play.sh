#!/usr/bin/env bash
# Starts SWE1R-Godot directly on Linux / Steam Deck using the local portable Godot engine.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
GODOT="$ROOT/engine/Godot_v4.7.2-stable_linux.x86_64"
if [[ ! -x "$GODOT" && -x "$ROOT/.runtime/Godot_v4.7.2-stable_linux.x86_64" ]]; then
    GODOT="$ROOT/.runtime/Godot_v4.7.2-stable_linux.x86_64"
fi
if [[ ! -x "$GODOT" ]]; then
    echo "Godot Linux binary not found. Run ./Launcher.sh first to set up and patch the game." >&2
    exit 1
fi

if [[ ! -f "$ROOT/game/.godot/global_script_class_cache.cfg" ]]; then
    "$GODOT" --headless --path "$ROOT/game" --import
fi

GAME_ARGS=()
HAS_DECK=0
for arg in "$@"; do
    [[ "$arg" == "--steam-deck" ]] && HAS_DECK=1
done
if [[ $HAS_DECK -eq 0 ]]; then
    if [[ "${SteamDeck:-0}" == "1" || -d /home/deck || "${USER:-}" == "deck" ]] || \
       grep -q '"steam_deck": true' "$ROOT/port-install.json" 2>/dev/null; then
        GAME_ARGS+=("--" "--steam-deck")
    fi
fi

exec "$GODOT" --path "$ROOT/game" "${GAME_ARGS[@]}" "$@"
