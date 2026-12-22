#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"

# Make curl-installed binaries available to this script and future shells.
export PATH="$HOME/.opencode/bin:$PATH"

if command -v opencode >/dev/null 2>&1; then
    opencode upgrade
else
    curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
fi

case "$(uname -s)" in
    Darwin)
        brew install --cask opencode-desktop
        ;;
    Linux)
        case "$(uname -m)" in
            x86_64) OPENCODE_DESKTOP_ARCH=x86_64 ;;
            aarch64 | arm64) OPENCODE_DESKTOP_ARCH=arm64 ;;
            *)
                echo "Unsupported architecture for OpenCode Desktop: $(uname -m)" >&2
                exit 1
                ;;
        esac
        OPENCODE_DESKTOP_WORK_DIR=$(mktemp -d)
        trap 'rm -rf "$OPENCODE_DESKTOP_WORK_DIR"' EXIT
        OPENCODE_DESKTOP_APPIMAGE="$OPENCODE_DESKTOP_WORK_DIR/opencode-desktop-linux-$OPENCODE_DESKTOP_ARCH.AppImage"
        download_file \
            "https://opencode.ai/update/api/latest/desktop/opencode/opencode-desktop-linux-$OPENCODE_DESKTOP_ARCH.AppImage" \
            "$OPENCODE_DESKTOP_APPIMAGE"
        "$SRC_DIR"/integrate_appimage.sh "$OPENCODE_DESKTOP_APPIMAGE"
        ;;
    *)
        echo "Unsupported operating system for OpenCode Desktop: $(uname -s)" >&2
        exit 1
        ;;
esac

# Back up the existing shared config before replacing it with the saved version.
OPENCODE_CONFIG_DIR="$CONFIG_HOME/opencode"
OPENCODE_CONFIG="$OPENCODE_CONFIG_DIR/opencode.jsonc"
mkdir -p "$OPENCODE_CONFIG_DIR"
if [[ -f "$OPENCODE_CONFIG" ]]; then
    cp "$OPENCODE_CONFIG" "$OPENCODE_CONFIG.bak"
    echo "Backed up existing OpenCode config to $OPENCODE_CONFIG.bak"
fi
cp -R "$SRC_DIR/opencode/." "$OPENCODE_CONFIG_DIR/"

if ! grep -q "opencode --completions" "$ZSHRC" 2>/dev/null; then
    cat >> "$ZSHRC" <<'EOF'

# opencode
if [[ ! "$PATH" == *$HOME/.opencode/bin* ]]; then
  PATH="$HOME/.opencode/bin:$PATH"
fi
source <(opencode --completions zsh)
EOF
fi
