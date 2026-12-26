#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

WORK_DIR=""

cleanup() {
    if [[ -n ${WORK_DIR:-} ]]; then
        rm -rf -- "$WORK_DIR"
    fi
}

setup_keyd() {
    log "Configure keyd and input quirks"
    apt_install keyd
    sudo mkdir -p /etc/libinput /etc/keyd
    sudo cp "$SRC_DIR"/desktop/keyd-default.conf /etc/keyd/
    sudo cp "$SRC_DIR"/desktop/local-overrides.quirks /etc/libinput/
}

setup_base_dependencies() {
    log "Install desktop dependencies"
    apt_install wl-clipboard
}

setup_fcitx() {
    log "Configure Fcitx"
    apt_install fcitx5-pinyin
    rsync -a "$SRC_DIR"/desktop/fcitx5/ "$HOME"/.config/fcitx5/
    mkdir -p "$HOME"/.config/autostart
    cp /usr/share/applications/org.fcitx.Fcitx5.desktop "$HOME"/.config/autostart/
}

setup_fonts() {
    log "Install Nerd Fonts"
    local version=3.4.0
    local font_dir="$HOME/.local/share/fonts"
    local font_work="$WORK_DIR/fonts"
    local terminus_zip="$font_work/Terminus.zip"
    local jetbrains_zip="$font_work/JetBrainsMono.zip"
    local font_file
    local fonts_missing=0
    local required_fonts=(
        TerminessNerdFontMono-Regular.ttf
        TerminessNerdFontMono-Bold.ttf
        TerminessNerdFontMono-Italic.ttf
        TerminessNerdFontMono-BoldItalic.ttf
        JetBrainsMonoNerdFontMono-Regular.ttf
        JetBrainsMonoNerdFontMono-Bold.ttf
        JetBrainsMonoNerdFontMono-Italic.ttf
        JetBrainsMonoNerdFontMono-BoldItalic.ttf
    )

    for font_file in "${required_fonts[@]}"; do
        if [[ ! -f $font_dir/$font_file ]]; then
            fonts_missing=1
            break
        fi
    done
    if ((fonts_missing == 0)); then
        echo "Nerd Fonts are already installed; skipping downloads."
        return 0
    fi

    mkdir -p "$font_work"
    download_file \
        "https://github.com/ryanoasis/nerd-fonts/releases/download/v$version/Terminus.zip" \
        "$terminus_zip"
    download_file \
        "https://github.com/ryanoasis/nerd-fonts/releases/download/v$version/JetBrainsMono.zip" \
        "$jetbrains_zip"

    unzip -tqq "$terminus_zip"
    unzip -tqq "$jetbrains_zip"
    unzip -q -o -d "$font_work/Terminus" "$terminus_zip"
    unzip -q -o -d "$font_work/JetBrainsMono" "$jetbrains_zip"

    mkdir -p "$font_dir"
    cp "$font_work"/Terminus/TerminessNerdFontMono-*.ttf "$font_dir"/
    cp "$font_work"/JetBrainsMono/JetBrainsMonoNerdFontMono-{Regular,Bold,Italic,BoldItalic}.ttf \
        "$font_dir"/
    fc-cache -f
}

setup_ghostty() {
    log "Install Ghostty"
    local ghostty_arch
    local release_info
    local latest_version
    local installed_version=""
    local ghostty_appimage_url
    local appimage_name
    local appimage
    local ghostty_bin="$HOME/.local/bin/ghostty"
    local desktop_file="$HOME/.local/share/applications/com.mitchellh.ghostty.desktop"

    case "$(uname -m)" in
        x86_64) ghostty_arch=x86_64 ;;
        aarch64 | arm64) ghostty_arch=aarch64 ;;
        *)
            echo "Unsupported architecture for Ghostty AppImage: $(uname -m)" >&2
            return 1
            ;;
    esac

    release_info=$(curl -fsSL https://api.github.com/repos/pkgforge-dev/ghostty-appimage/releases/latest)
    latest_version=$(jq -er '.tag_name | ltrimstr("v")' <<< "$release_info")
    ghostty_appimage_url=$(jq -er --arg arch "$ghostty_arch" \
        'first(.assets[] | select(.name | endswith("-" + $arch + ".AppImage")) | .browser_download_url)' \
        <<< "$release_info")

    if [[ -x $ghostty_bin ]]; then
        installed_version=$(
            "$ghostty_bin" --version 2>/dev/null |
                awk 'NR == 1 && $1 == "Ghostty" {print $2}' || true
        )
    fi

    if [[ -n $installed_version && $installed_version == "$latest_version" ]]; then
        printf 'Ghostty %s is already installed; skipping AppImage download.\n' "$installed_version"
        if [[ ! -f $desktop_file ]]; then
            # Reuse the installed AppImage to repair missing desktop integration.
            "$SRC_DIR"/integrate_appimage.sh "$ghostty_bin"
        fi
    else
        download_file "$ghostty_appimage_url" "$ghostty_bin"
        # The installed command remains "ghostty" for shortcuts and desktop integration.
        "$SRC_DIR"/integrate_appimage.sh "$ghostty_bin"
    fi

    mkdir -p "$HOME"/.config/ghostty
    cp "$SRC_DIR"/desktop/config.ghostty "$HOME"/.config/ghostty/
}

setup_gnome_keybindings() {
    log "Configure GNOME keyboard shortcuts"
    local os_id=""

    if [[ -f /etc/os-release ]]; then
        os_id=$(awk -F= '/^ID=/{gsub(/"/, "", $2); print tolower($2)}' /etc/os-release)
    fi

    if [[ $os_id == ubuntu ]]; then
        gsettings set org.gnome.desktop.wm.keybindings switch-applications "['<Super>Tab', '<Alt>Tab']"
        gsettings set org.gnome.desktop.wm.keybindings switch-windows "[]"
    fi

    gsettings set org.gnome.desktop.wm.keybindings close "['<Alt>F4', '<Super>q']"

    sed "s|@HOME@|$HOME|g" "$SRC_DIR"/desktop/gnome_custom_shortcuts.dconf |
        dconf load /org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/
    gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings \
        "['/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/', '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom1/']"
}

installed_extension_version() {
    local extension=$1

    gnome-extensions info "$extension" 2>/dev/null |
        awk -F ': *' '/^[[:space:]]+Version:/{
            version = $2
            if (match(version, /\([0-9]+\)/)) {
                print substr(version, RSTART + 1, RLENGTH - 2)
            } else {
                print version
            }
            exit
        }' || true
}

setup_local_gnome_extensions() {
    local extension=fullscreen-workspace@local
    local extension_dir="$HOME/.local/share/gnome-shell/extensions/$extension"

    printf '\nConfiguring local extension: %s\n' "$extension"
    mkdir -p "$extension_dir"
    rsync -a --delete \
        "$SRC_DIR"/desktop/gnome-shell-extensions/"$extension"/ \
        "$extension_dir"/

    gnome-extensions enable "$extension" 2>/dev/null ||
        echo "Note: Enable $extension after logging out and back in on Wayland"
}

setup_gnome_extensions() {
    log "Install GNOME Shell extensions"
    local gnome_version=""
    local extension ext_info version installed_version download_url extension_zip
    local info_url curl_status metadata_fetched
    local extensions=(
        simple-taskbar@sultech
        kimpanel@kde.org
        tilingshell@ferrarodomenico.com
        appindicatorsupport@rgcjonas.gmail.com
        touchpad-gesture-customization@coooolapps.com
    )

    # Get the current GNOME Shell major version (for example, "49" from "49.5").
    if command -v gnome-shell &>/dev/null; then
        gnome_version=$(gnome-shell --version 2>/dev/null | sed 's/[^0-9]*\([0-9]*\).*/\1/' || true)
    fi

    setup_local_gnome_extensions

    mkdir -p "$WORK_DIR/extensions"
    for extension in "${extensions[@]}"; do
        printf '\nConfiguring: %s\n' "$extension"

        info_url="https://extensions.gnome.org/extension-info/?uuid=$extension"
        metadata_fetched=0
        curl_status=0
        ext_info=$(curl -fLsS --show-error -- "$info_url" 2>&1) || curl_status=$?
        if ((curl_status == 0)); then
            metadata_fetched=1
        elif ((curl_status == 60)); then
            printf 'Certificate verification failed; retrying without verification: %s\n' \
                "$extension" >&2
            if ext_info=$(curl -k -fLsS --show-error -- "$info_url"); then
                metadata_fetched=1
            fi
        else
            printf 'Failed to fetch extension metadata: %s\n' "$ext_info" >&2
        fi

        if ((metadata_fetched == 0)); then
            installed_version=$(installed_extension_version "$extension")
            if [[ -n $installed_version ]]; then
                printf 'Metadata unavailable; keeping installed version %s: %s\n' \
                    "$installed_version" "$extension" >&2
            else
                printf 'Metadata unavailable and no installed version found: %s\n' \
                    "$extension" >&2
            fi
            continue
        fi

        if [[ -z $ext_info || $ext_info == "Not Found" ]]; then
            echo "Extension metadata not found: $extension" >&2
            continue
        fi

        # Prefer the version for this GNOME Shell, falling back to the latest.
        version=""
        if [[ -n $gnome_version ]]; then
            version=$(jq -r --arg v "$gnome_version" \
                '.shell_version_map[$v].version // empty' <<< "$ext_info")
        fi
        if [[ -z $version ]]; then
            version=$(jq -r '[.shell_version_map[] | .version] | max' <<< "$ext_info")
        fi
        if [[ -z $version || $version == null ]]; then
            echo "No version found for: $extension"
            continue
        fi

        installed_version=$(installed_extension_version "$extension")
        if [[ $installed_version == "$version" ]]; then
            printf 'Version %s is already installed; skipping download.\n' "$version"
        else
            download_url="https://extensions.gnome.org/extension-data/${extension//@/}.v$version.shell-extension.zip"
            extension_zip="$WORK_DIR/extensions/$extension.zip"
            if ! download_file "$download_url" "$extension_zip"; then
                echo "Failed to download: $extension"
                continue
            fi
            gnome-extensions install --force "$extension_zip"
        fi

        gnome-extensions enable "$extension" 2>/dev/null ||
            echo "Note: Enable $extension after restarting GNOME Shell (Alt+F2, type 'r')"
    done
}

setup_extension_settings() {
    log "Apply GNOME Shell extension settings"
    dconf load /org/gnome/shell/extensions/ < "$SRC_DIR"/desktop/gnome_shell_extensions_backup.dconf
    gsettings set org.gnome.shell always-show-log-out true
}

main() {
    WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/zx_setup.XXXXXX")
    trap cleanup EXIT

    setup_keyd
    setup_base_dependencies
    setup_fcitx
    setup_fonts
    setup_ghostty
    setup_gnome_keybindings
    setup_gnome_extensions
    setup_extension_settings

    log "Desktop setup complete"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
