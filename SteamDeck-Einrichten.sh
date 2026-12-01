#!/usr/bin/env bash
# Steam Deck convenience entry point: delegates to Launcher.sh with --steam-deck.
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ "${1:-}" == --check-runtime ]]; then
    exec "$ROOT/Launcher.sh" --check-runtime
fi
exec "$ROOT/Launcher.sh" --steam-deck "$@"
