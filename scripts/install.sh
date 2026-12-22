#!/usr/bin/env bash

set -euo pipefail

REPO_URL="https://github.com/obakaliya/private_whisper.git"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-}")" 2>/dev/null && pwd || true)"
SOURCE_REPO=""

if [[ -n "$SCRIPT_DIR" && -d "$SCRIPT_DIR/../.git" ]]; then
    SOURCE_REPO="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

INSTALL_DIR="${PRIVATE_WHISPER_INSTALL_DIR:-${SOURCE_REPO:-$HOME/.local/share/private_whisper}}"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Private Whisper currently supports macOS on Apple silicon."
    exit 1
fi

if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Private Whisper requires Apple silicon."
    exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "curl is required."
    exit 1
fi

if ! command -v git >/dev/null 2>&1; then
    echo "Git is required."
    exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
    echo "Installing uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi

mkdir -p "$(dirname "$INSTALL_DIR")"

if [[ -n "$SOURCE_REPO" ]]; then
    :
elif [[ -d "$INSTALL_DIR/.git" ]]; then
    git -C "$INSTALL_DIR" pull --ff-only
else
    rm -rf "$INSTALL_DIR"
    git clone "$REPO_URL" "$INSTALL_DIR"
fi

cd "$INSTALL_DIR"
uv sync

bash scripts/install-app.sh
open -n -a "/Applications/Private Whisper.app"

echo ""
echo "Private Whisper is installed and running."
