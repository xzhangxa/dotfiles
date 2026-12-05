#!/bin/bash

set -euo pipefail

SRC_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

mkdir -p /tmp/zx_setup
cd /tmp/zx_setup

sudo --preserve-env=http_proxy,https_proxy apt-get install -y keyd
sudo mkdir -p /etc/libinput /etc/keyd
sudo cp "$SRC_DIR"/desktop/keyd-default.conf /etc/keyd/
sudo cp "$SRC_DIR"/desktop/local-overrides.quirks /etc/libinput/

sudo --preserve-env=http_proxy,https_proxy apt-get install -y wl-clipboard

sudo --preserve-env=http_proxy,https_proxy apt-get install -y fcitx5-pinyin
rsync -a "$SRC_DIR"/desktop/fcitx5/ ~/.config/fcitx5/
mkdir -p ~/.config/autostart
cp /usr/share/applications/org.fcitx.Fcitx5.desktop ~/.config/autostart/

wget https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/Terminus.zip
wget https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/JetBrainsMono.zip
unzip -d Terminus Terminus.zip
unzip -d JetBrainsMono JetBrainsMono.zip
mkdir -p ~/.local/share/fonts/
cp Terminus/TerminessNerdFontMono-*.ttf ~/.local/share/fonts/
cp JetBrainsMono/JetBrainsMonoNerdFontMono-{Regular,Bold,Italic,BoldItalic}.ttf ~/.local/share/fonts/
fc-cache -f

OS_ID=""
if [ -f /etc/os-release ]; then
    OS_ID=$(awk -F= '/^ID=/{gsub(/"/, "", $2); print tolower($2)}' /etc/os-release)
fi

case "$(uname -m)" in
    x86_64) GHOSTTY_ARCH=x86_64 ;;
    aarch64 | arm64) GHOSTTY_ARCH=aarch64 ;;
    *)
        echo "Unsupported architecture for Ghostty AppImage: $(uname -m)" >&2
        exit 1
        ;;
esac
GHOSTTY_APPIMAGE_URL=$(
    curl -fsSL https://api.github.com/repos/pkgforge-dev/ghostty-appimage/releases/latest |
        jq -er --arg arch "$GHOSTTY_ARCH" \
            'first(.assets[] | select(.name | endswith("-" + $arch + ".AppImage")) | .browser_download_url)'
)
# Keep the command name expected by the GNOME shortcuts and extension settings.
wget -O ghostty "$GHOSTTY_APPIMAGE_URL"
"$SRC_DIR"/integrate_appimage.sh ghostty
mkdir -p ~/.config/ghostty
cp "$SRC_DIR"/desktop/config.ghostty ~/.config/ghostty/

sed "s|@HOME@|$HOME|g" "$SRC_DIR"/desktop/gnome_custom_shortcuts.dconf |
    dconf load /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/
gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
    "['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1/']"

if [ "$OS_ID" = "ubuntu" ]; then
    gsettings set org.gnome.desktop.wm.keybindings switch-applications "['<Super>Tab', '<Alt>Tab']"
    gsettings set org.gnome.desktop.wm.keybindings switch-windows "[]"
fi

# Get current GNOME Shell major version (e.g., "49" from "49.5")
GNOME_VERSION=""
if command -v gnome-shell &>/dev/null; then
    GNOME_VERSION=$(gnome-shell --version 2>/dev/null | sed 's/[^0-9]*\([0-9]*\).*/\1/' || true)
fi

array=(
    dash-to-panel@jderose9.github.com
    kimpanel@kde.org
    tilingshell@ferrarodomenico.com
    appindicatorsupport@rgcjonas.gmail.com
    touchpad-gesture-customization@coooolapps.com
)

for ext in "${array[@]}"; do
    echo "Installing: $ext"

    ext_info=$(curl -Lfs "https://extensions.gnome.org/extension-info/?uuid=${ext}" 2>/dev/null || true)

    if [ -z "$ext_info" ] || [ "$ext_info" = "Not Found" ]; then
        echo "Extension not found: $ext"
        continue
    fi

    # Try to get version for current GNOME Shell version, fallback to latest
    version=""
    if [ -n "$GNOME_VERSION" ]; then
        version=$(echo "$ext_info" | jq -r --arg v "$GNOME_VERSION" '.shell_version_map[$v].version // empty')
    fi

    if [ -z "$version" ]; then
        version=$(echo "$ext_info" | jq -r '[.shell_version_map[] | .version] | max')
    fi

    if [ -z "$version" ] || [ "$version" = "null" ]; then
        echo "No version found for: $ext"
        continue
    fi

    # Construct direct download URL (remove @ from UUID)
    download_url="https://extensions.gnome.org/extension-data/${ext//@/}.v${version}.shell-extension.zip"

    if ! wget -q -O "${ext}.zip" "$download_url"; then
        echo "Failed to download: $ext"
        continue
    fi

    gnome-extensions install --force "${ext}.zip"
    gnome-extensions enable "${ext}" 2>/dev/null || echo "Note: Enable ${ext} after restarting GNOME Shell (Alt+F2, type 'r')"
    rm -f "${ext}.zip"
done

dconf load /org/gnome/shell/extensions/ < "$SRC_DIR"/desktop/gnome_shell_extensions_backup.dconf
gsettings set org.gnome.shell always-show-log-out true
