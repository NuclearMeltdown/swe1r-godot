#!/usr/bin/env bash
# Launches the SWE1R-Godot GUI Launcher & Patcher on Linux and Steam Deck (x86_64).
# Requires no sudo, pacman, or Proton. Downloads native Godot 4.7.2 + uv/Python once into local folders.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RUNTIME="$ROOT/.runtime"
ENGINE_DIR="$ROOT/engine"
mkdir -p "$RUNTIME" "$ENGINE_DIR"
touch "$ENGINE_DIR/._sc_"

if [[ "$(uname -s)" != Linux || "$(uname -m)" != x86_64 ]]; then
    echo "SWE1R-Godot Linux launcher requires x86_64 Linux (or Steam Deck Desktop/Gaming Mode)." >&2
    exit 1
fi

download() {
    local url="$1" output="$2" digest="$3"
    curl --fail --location --retry 3 --output "$output.partial" "$url"
    printf '%s  %s\n' "$digest" "$output.partial" | sha256sum --check --status
    mv -- "$output.partial" "$output"
}

UV="$RUNTIME/uv-x86_64-unknown-linux-gnu/uv"
if [[ ! -x "$UV" ]]; then
    echo "Downloading local Python manager (uv) ..."
    download 'https://github.com/astral-sh/uv/releases/download/0.13.7/uv-x86_64-unknown-linux-gnu.tar.gz' \
        "$RUNTIME/uv.tar.gz" 'c5221ff41b7892bfc223543883600125f6a47fe845093e0f5bdff4f359196d83'
    tar -xzf "$RUNTIME/uv.tar.gz" -C "$RUNTIME"
    rm -f "$RUNTIME/uv.tar.gz"
fi

export UV_PYTHON_INSTALL_DIR="$RUNTIME/python"
export UV_CACHE_DIR="$RUNTIME/cache"
PYTHON="$RUNTIME/venv/bin/python"
if [[ ! -x "$PYTHON" ]]; then
    echo "Setting up local Python environment ..."
    "$UV" venv --managed-python --python 3.12 "$RUNTIME/venv"
    "$UV" pip install --python "$PYTHON" --requirement "$ROOT/tools/requirements.txt"
fi

GODOT="$ENGINE_DIR/Godot_v4.7.2-stable_linux.x86_64"
if [[ ! -x "$GODOT" ]]; then
    if [[ -x "$RUNTIME/Godot_v4.7.2-stable_linux.x86_64" ]]; then
        ln -sf "$RUNTIME/Godot_v4.7.2-stable_linux.x86_64" "$GODOT"
    else
        echo "Downloading native Linux Godot 4.7.2 ..."
        download 'https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip' \
            "$RUNTIME/godot-linux.zip" 'cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4'
        "$PYTHON" -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' \
            "$RUNTIME/godot-linux.zip" "$ENGINE_DIR"
        rm -f "$RUNTIME/godot-linux.zip"
        chmod +x "$GODOT"
    fi
fi

if [[ ! -f "$ROOT/game/addons/webrtc_native/lib/libwebrtc_native.linux.template_release.x86_64.so" ]]; then
    echo "Preparing WebRTC multiplayer runtime ..."
    "$PYTHON" -I "$ROOT/tools/bootstrap.py" --webrtc
fi

EXTRA_ARGS=()
HAS_DECK=0
for arg in "$@"; do
    [[ "$arg" == "--steam-deck" ]] && HAS_DECK=1
done
if [[ "${1:-}" == --check-runtime ]]; then
    "$PYTHON" -c 'import pefile; print("PASS local Python importers")'
    exec "$GODOT" --headless --version
fi
if [[ $HAS_DECK -eq 0 && ( "${SteamDeck:-0}" == "1" || -d /home/deck || "${USER:-}" == "deck" ) ]]; then
    EXTRA_ARGS+=("--steam-deck")
fi

exec "$GODOT" --path "$ROOT/patcher" -- --python="$PYTHON" "${EXTRA_ARGS[@]}" "$@"
