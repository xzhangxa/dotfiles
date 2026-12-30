#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

# Pinned upstream versions (Omarchy 4.x "Quattro" DE on Debian testing / Ubuntu 26.04+).
OMARCHY_REPO_URL="https://github.com/omacom/omarchy.git"
OMARCHY_TAG="v4.6.3"

OMARCHY_BACKGROUNDS_REPO_URL="https://github.com/omacom/omarchy-themes-backgrounds.git"
OMARCHY_BACKGROUNDS_TAG="v2026.12.28.1"

OMARCHY_PKGS_REPO_URL="https://github.com/omacom/omarchy-pkgs.git"
OMARCHY_PKGS_COMMIT="5646147c35e05de939e5b89abeac388125e07c22"

NERD_FONTS_VERSION="3.4.0"

QT_VERSION="6.12.1"
QT_TAG="v${QT_VERSION}"
QT_MODULES=(
    qtbase
    qtshadertools
    qtdeclarative
    qtsvg
    qtimageformats
    qtwayland
)

QUICKSHELL_REPO_URL="https://github.com/quickshell-mirror/quickshell.git"
QUICKSHELL_COMMIT="2b4501a282689792b62e94f3fb30d8f512324fe6"

REPO_ROOT="${OMARCHY_DEBIAN_REPO_ROOT:-${OMARCHY_UBUNTU_REPO_ROOT:-$HOME/repo}}"
OMARCHY_DIR="$REPO_ROOT/omarchy"
OMARCHY_BACKGROUNDS_DIR="$REPO_ROOT/omarchy-themes-backgrounds"
OMARCHY_PKGS_DIR="$REPO_ROOT/omarchy-pkgs"
QT_SRC_ROOT="$REPO_ROOT/qt6"
QUICKSHELL_DIR="$REPO_ROOT/quickshell"

LOCAL_PREFIX="$HOME/.local"
QT_PREFIX="$LOCAL_PREFIX/opt/qt6-omarchy"
OMARCHY_BACKGROUNDS_LINK_ROOT="$LOCAL_PREFIX/share/omarchy-backgrounds"
BUILD_JOBS="${BUILD_JOBS:-$(nproc)}"

TOUCHPAD_BLOCK_BEGIN="-- >>> dotfiles: personal Hyprland touchpad settings >>>"
TOUCHPAD_BLOCK_END="-- <<< dotfiles: personal Hyprland touchpad settings <<<"
LOOKNFEEL_BLOCK_BEGIN="-- >>> dotfiles: workspace animations >>>"
LOOKNFEEL_BLOCK_END="-- <<< dotfiles: workspace animations <<<"
DEBIAN_BINDINGS_BEGIN="-- >>> dotfiles: Debian/Ubuntu fallback overrides >>>"
DEBIAN_BINDINGS_END="-- <<< dotfiles: Debian/Ubuntu fallback overrides <<<"
LEGACY_UBUNTU_BINDINGS_BEGIN="-- >>> dotfiles: Ubuntu fallback overrides >>>"
LEGACY_UBUNTU_BINDINGS_END="-- <<< dotfiles: Ubuntu fallback overrides <<<"

OS_ID=""
OS_VERSION_ID=""
OS_CODENAME=""

SKIP_ROOT=0
FORCE_REBUILD=0
ONLY_STEP=""

usage() {
    cat <<'EOF'
Usage: ./setup_omarchy_debian.sh [options]

Installs or updates Omarchy 4.x's desktop environment (Hyprland Lua + patched
Quickshell + Qt 6.12 + themes) on Debian testing (forky/sid) and Ubuntu 26.04 LTS
alongside your existing desktop session.

Re-run this script after bumping pinned versions or editing dotfiles to update
in place. Source repositories live under ~/repo/ and built artifacts are
installed under ~/.local/ (Qt 6 in ~/.local/opt/qt6-omarchy, Quickshell in
~/.local/bin).

Options:
  --skip-root      Skip apt/PPA/PAM steps that require sudo
  --force-rebuild  Force rebuilding Qt 6 and Quickshell even if already built
  --only <step>    Run only one step:
                   root | repos | qt | quickshell | config | verify
  -h, --help       Show this help message
EOF
}

parse_args() {
    while (( $# > 0 )); do
        case "$1" in
            --skip-root)
                SKIP_ROOT=1
                ;;
            --force-rebuild)
                FORCE_REBUILD=1
                ;;
            --only)
                shift
                if (( $# == 0 )); then
                    echo "Error: --only requires a step name." >&2
                    exit 1
                fi
                ONLY_STEP="$1"
                ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                echo "Error: unknown option: $1" >&2
                usage >&2
                exit 1
                ;;
        esac
        shift
    done
}

detect_distro() {
    if [[ -f /etc/os-release ]]; then
        OS_ID=$(awk -F= '/^ID=/{gsub(/"/, "", $2); print tolower($2)}' /etc/os-release)
        OS_VERSION_ID=$(awk -F= '/^VERSION_ID=/{gsub(/"/, "", $2); print $2}' /etc/os-release)
        OS_CODENAME=$(awk -F= '/^VERSION_CODENAME=/{gsub(/"/, "", $2); print tolower($2)}' /etc/os-release)
    fi

    case "$OS_ID" in
        ubuntu)
            if [[ $OS_VERSION_ID != "26.04" && $OS_VERSION_ID != "26.10" ]]; then
                echo "Warning: tested on Ubuntu 26.04+ (detected: ubuntu ${OS_VERSION_ID:-unknown})." >&2
            fi
            ;;
        debian)
            if [[ $OS_CODENAME != "forky" && $OS_CODENAME != "sid" && -n $OS_VERSION_ID && ${OS_VERSION_ID%%.*} -lt 14 ]]; then
                echo "Warning: Debian requires testing/forky (14+) or sid for Hyprland >= 0.56 (detected: debian ${OS_VERSION_ID:-$OS_CODENAME})." >&2
            fi
            ;;
        *)
            echo "Warning: this script targets Debian testing (forky/sid) and Ubuntu 26.04+ (detected: ${OS_ID:-unknown} ${OS_VERSION_ID:-$OS_CODENAME})." >&2
            ;;
    esac
}

setup_root_deps() {
    if (( SKIP_ROOT )); then
        log "Skipping root/sudo steps (--skip-root)"
        return 0
    fi

    if [[ $OS_ID == "ubuntu" ]]; then
        log "Add Hyprland PPA (ppa:cppiber/hyprland) and update apt cache"
        if ! grep -Rqs "cppiber/hyprland" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
            sudo --preserve-env=http_proxy,https_proxy add-apt-repository -y ppa:cppiber/hyprland
        fi
    else
        log "Update apt cache (using native ${OS_ID:-Debian} repositories for Hyprland)"
    fi
    apt_update

    log "Install Hyprland, Wayland session tools, and Qt 6 / Quickshell build dependencies"
    local base_packages=(
        # Hyprland compositor & desktop session
        hyprland
        xdg-desktop-portal-hyprland
        xdg-desktop-portal-gtk
        uwsm
        xdg-terminal-exec

        # Omarchy shell / CLI runtime tools
        socat
        jq
        wl-clipboard
        cliphist
        grim
        slurp
        hyprpicker
        pamixer
        brightnessctl
        playerctl
        imagemagick
        libvips-tools
        ffmpeg
        ffmpegthumbnailer
        libnotify-bin
        python3-gi
        gir1.2-glib-2.0

        # Build toolchain
        build-essential
        cmake
        ninja-build
        pkgconf
        git
        perl
        python3
        bison
        flex
        gperf
        extra-cmake-modules
        patchelf

        # Qt 6.12 build dependencies
        libfontconfig-dev
        libfreetype-dev
        libharfbuzz-dev
        libicu-dev
        libpcre2-dev
        libdouble-conversion-dev
        libb2-dev
        libmd4c-dev
        libzstd-dev
        libpng-dev
        libjpeg-dev
        libwebp-dev
        libtiff-dev
        libsqlite3-dev
        libssl-dev
        libdbus-1-dev
        libglib2.0-dev
        libinput-dev
        libudev-dev
        libmtdev-dev
        libdrm-dev
        libgbm-dev
        libegl-dev
        libgl-dev
        libvulkan-dev
        libwayland-dev
        libwayland-bin
        libwayland-egl-backend-dev
        wayland-protocols
        libxkbcommon-dev
        libxkbcommon-x11-dev
        libx11-dev
        libx11-xcb-dev
        libxcb1-dev
        libxcb-cursor-dev
        libxcb-icccm4-dev
        libxcb-image0-dev
        libxcb-keysyms1-dev
        libxcb-randr0-dev
        libxcb-render-util0-dev
        libxcb-shape0-dev
        libxcb-shm0-dev
        libxcb-sync-dev
        libxcb-xfixes0-dev
        libxcb-xinerama0-dev
        libxcb-xkb-dev
        libxcb-util-dev
        libxcb-glx0-dev
        libxrender-dev
        libxi-dev
        libxfixes-dev
        libxext-dev
        libxcursor-dev
        libxrandr-dev
        libxcomposite-dev
        libxdamage-dev
        libatspi2.0-dev
        libgtk-3-dev

        # Quickshell dependencies
        libcli11-dev
        libjemalloc-dev
        libpipewire-0.3-dev
        libpam0g-dev
        libpolkit-agent-1-dev
        libpolkit-gobject-1-dev
        spirv-tools
        glslang-dev
    )
    apt_install "${base_packages[@]}"

    # Install hyprsunset if available in apt (used by Omarchy's nightlight service).
    if apt-cache show hyprsunset >/dev/null 2>&1; then
        apt_install hyprsunset
    fi

    log "Configure PAM service for Omarchy lock screen"
    sudo tee /etc/pam.d/omarchy-lock-password >/dev/null <<'EOF'
#%PAM-1.0
@include common-auth
@include common-account
EOF
}

ensure_git_repo_at_ref() {
    local url=$1
    local dest=$2
    local ref=$3

    mkdir -p "$(dirname "$dest")"
    if [[ ! -d $dest/.git ]]; then
        git clone --depth 1 --branch "$ref" "$url" "$dest" 2>/dev/null || {
            git clone --filter=blob:none --no-checkout "$url" "$dest"
            git -C "$dest" fetch --depth 1 origin "$ref"
            git -C "$dest" checkout --detach FETCH_HEAD
        }
    else
        local current_head target_head
        current_head=$(git -C "$dest" rev-parse HEAD)
        target_head=$(git -C "$dest" rev-parse "${ref}^{commit}" 2>/dev/null || true)
        if [[ -z $target_head || $current_head != "$target_head" ]]; then
            git -C "$dest" fetch --depth 1 origin "$ref"
            git -C "$dest" checkout --detach FETCH_HEAD
        fi
    fi
}

setup_repos() {
    log "Clone or update pinned Omarchy ($OMARCHY_TAG), theme backgrounds ($OMARCHY_BACKGROUNDS_TAG), omarchy-pkgs patches, and Quickshell under $REPO_ROOT"
    mkdir -p "$REPO_ROOT"

    ensure_git_repo_at_ref "$OMARCHY_REPO_URL" "$OMARCHY_DIR" "$OMARCHY_TAG"
    ensure_git_repo_at_ref "$OMARCHY_BACKGROUNDS_REPO_URL" "$OMARCHY_BACKGROUNDS_DIR" "$OMARCHY_BACKGROUNDS_TAG"

    if [[ ! -d $OMARCHY_PKGS_DIR/.git ]]; then
        git clone --filter=blob:none --sparse --no-checkout "$OMARCHY_PKGS_REPO_URL" "$OMARCHY_PKGS_DIR"
        git -C "$OMARCHY_PKGS_DIR" sparse-checkout set pkgbuilds/quickshell
        git -C "$OMARCHY_PKGS_DIR" fetch --depth 1 origin "$OMARCHY_PKGS_COMMIT"
        git -C "$OMARCHY_PKGS_DIR" checkout --detach FETCH_HEAD
    else
        local pkgs_head
        pkgs_head=$(git -C "$OMARCHY_PKGS_DIR" rev-parse HEAD)
        if [[ $pkgs_head != "$OMARCHY_PKGS_COMMIT" ]]; then
            git -C "$OMARCHY_PKGS_DIR" fetch --depth 1 origin "$OMARCHY_PKGS_COMMIT"
            git -C "$OMARCHY_PKGS_DIR" checkout --detach FETCH_HEAD
        fi
    fi

    ensure_git_repo_at_ref "$QUICKSHELL_REPO_URL" "$QUICKSHELL_DIR" "$QUICKSHELL_COMMIT"
}

build_qt6() {
    log "Clone and build Qt $QT_VERSION (${QT_MODULES[*]}) into $QT_PREFIX"
    mkdir -p "$QT_SRC_ROOT" "$QT_PREFIX"

    local mod mod_src mod_build stamp
    for mod in "${QT_MODULES[@]}"; do
        mod_src="$QT_SRC_ROOT/$mod"
        mod_build="$mod_src/build-omarchy"
        stamp="$QT_PREFIX/.built-${mod}-${QT_VERSION}"

        ensure_git_repo_at_ref "https://github.com/qt/${mod}.git" "$mod_src" "$QT_TAG"

        if [[ -f $stamp ]] && (( ! FORCE_REBUILD )); then
            printf 'Qt module %s (%s) already built; skipping.\n' "$mod" "$QT_VERSION"
            continue
        fi

        log "Building Qt $QT_VERSION module: $mod"
        rm -rf "$mod_build"

        local cmake_args=(
            -G Ninja
            -S "$mod_src"
            -B "$mod_build"
            -DCMAKE_BUILD_TYPE=Release
            -DCMAKE_INSTALL_PREFIX="$QT_PREFIX"
            -DCMAKE_PREFIX_PATH="$QT_PREFIX"
            -DQT_BUILD_TESTS=OFF
            -DQT_BUILD_EXAMPLES=OFF
            -DQT_BUILD_BENCHMARKS=OFF
            -DQT_BUILD_MANUAL_TESTS=OFF
        )

        if [[ $mod == "qtbase" ]]; then
            cmake_args+=(
                -DQT_FEATURE_dbus=ON
                -DQT_FEATURE_openssl_linked=ON
                -DQT_FEATURE_system_freetype=ON
                -DQT_FEATURE_system_harfbuzz=ON
                -DQT_FEATURE_system_pcre2=ON
                -DQT_FEATURE_system_png=ON
                -DQT_FEATURE_system_jpeg=ON
                -DQT_FEATURE_system_sqlite=ON
                -DQT_FEATURE_system_zlib=ON
                -DQT_FEATURE_xcb=ON
                -DQT_FEATURE_xcb_xlib=ON
                -DQT_FEATURE_xkbcommon=ON
                -DQT_FEATURE_xkbcommon_x11=ON
                -DQT_FEATURE_vulkan=ON
                -DQT_FEATURE_sql_mysql=OFF
                -DQT_FEATURE_sql_psql=OFF
                -DQT_FEATURE_sql_odbc=OFF
                -DQT_FEATURE_cups=OFF
                -DQT_FEATURE_gtk3=ON
            )
        fi

        cmake "${cmake_args[@]}"
        cmake --build "$mod_build" --parallel "$BUILD_JOBS"
        cmake --install "$mod_build"
        touch "$stamp"
    done
}

build_quickshell() {
    local stamp="$LOCAL_PREFIX/.built-quickshell-${QUICKSHELL_COMMIT}-pkgs${OMARCHY_PKGS_COMMIT:0:8}-qt${QT_VERSION}"
    if [[ -f $stamp && -x $LOCAL_PREFIX/bin/quickshell ]] && (( ! FORCE_REBUILD )); then
        log "Quickshell ($QUICKSHELL_COMMIT, patches ${OMARCHY_PKGS_COMMIT:0:8}) already built; skipping."
        return 0
    fi

    log "Patch and build Quickshell ($QUICKSHELL_COMMIT) against Qt $QT_VERSION"
    local patch_dir="$OMARCHY_PKGS_DIR/pkgbuilds/quickshell"
    local build_dir="$QUICKSHELL_DIR/build-omarchy"
    local patches=(
        load_qtquick_611.patch
        quickshell-layershell-cursor.patch
        quickshell-async-powerprofiles.patch
    )

    # Start from a clean pinned commit so patches apply cleanly on re-runs.
    git -C "$QUICKSHELL_DIR" checkout --force --detach "$QUICKSHELL_COMMIT"
    git -C "$QUICKSHELL_DIR" clean -fdx -e build-omarchy

    local patch_file
    for patch_file in "${patches[@]}"; do
        patch -d "$QUICKSHELL_DIR" -Np1 --fuzz=0 -i "$patch_dir/$patch_file"
    done

    rm -rf "$build_dir"
    cmake -G Ninja \
        -S "$QUICKSHELL_DIR" \
        -B "$build_dir" \
        -Wno-dev \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DCMAKE_PREFIX_PATH="$QT_PREFIX" \
        -DCMAKE_INSTALL_PREFIX="$LOCAL_PREFIX" \
        -DCMAKE_BUILD_RPATH="$QT_PREFIX/lib" \
        -DCMAKE_INSTALL_RPATH="$QT_PREFIX/lib" \
        -DINSTALL_QMLDIR="$QT_PREFIX/qml" \
        -DDISTRIBUTOR="Omarchy" \
        -DCRASH_HANDLER=OFF

    cmake --build "$build_dir" --parallel "$BUILD_JOBS"
    cmake --install "$build_dir"

    rm -f "$LOCAL_PREFIX"/.built-quickshell-*
    touch "$stamp"
}

remove_managed_block() {
    local target_file=$1
    local begin_marker=$2
    local end_marker=$3

    [[ -f $target_file ]] || return 0
    local tmp_file
    tmp_file=$(mktemp)
    awk -v begin="$begin_marker" -v end="$end_marker" '
        $0 == begin { in_block = 1; next }
        $0 == end { in_block = 0; next }
        !in_block { print }
    ' "$target_file" > "$tmp_file"
    mv "$tmp_file" "$target_file"
}

upsert_managed_block() {
    local target_file=$1
    local begin_marker=$2
    local end_marker=$3
    local content=$4

    mkdir -p "$(dirname "$target_file")"
    touch "$target_file"

    remove_managed_block "$target_file" "$begin_marker" "$end_marker"

    local tmp_file
    tmp_file=$(mktemp)
    cat "$target_file" > "$tmp_file"
    {
        printf '\n%s\n' "$begin_marker"
        printf '%s\n' "$content"
        printf '%s\n' "$end_marker"
    } >> "$tmp_file"

    mv "$tmp_file" "$target_file"
}

setup_user_config() {
    log "Configure per-user Omarchy session, Hyprland Lua configs, shell.json, and theme"
    mkdir -p \
        "$LOCAL_PREFIX/bin" \
        "$LOCAL_PREFIX/share/fonts" \
        "$LOCAL_PREFIX/share/applications" \
        "$LOCAL_PREFIX/share/icons/hicolor/512x512/apps" \
        "$HOME/.config/environment.d" \
        "$HOME/.config/hypr" \
        "$HOME/.config/uwsm" \
        "$HOME/.config/omarchy/extensions" \
        "$HOME/.config/omarchy/themes" \
        "$HOME/.config/btop/themes" \
        "$HOME/.local/state/omarchy"

    # Install or update Omarchy's icon font and the non-Mono JetBrainsMono Nerd Font
    # that Omarchy expects for full-size bar glyphs.
    local fonts_updated=0
    if [[ -f "$OMARCHY_DIR/default/fonts/omarchy/omarchy.ttf" ]]; then
        if ! cmp -s "$OMARCHY_DIR/default/fonts/omarchy/omarchy.ttf" "$LOCAL_PREFIX/share/fonts/omarchy.ttf" 2>/dev/null; then
            cp "$OMARCHY_DIR/default/fonts/omarchy/omarchy.ttf" "$LOCAL_PREFIX/share/fonts/omarchy.ttf"
            fonts_updated=1
        fi
    fi

    local jb_missing=0
    local jb_font
    for jb_font in \
        JetBrainsMonoNerdFont-Regular.ttf \
        JetBrainsMonoNerdFont-Bold.ttf \
        JetBrainsMonoNerdFont-Italic.ttf \
        JetBrainsMonoNerdFont-BoldItalic.ttf; do
        if [[ ! -f "$LOCAL_PREFIX/share/fonts/$jb_font" ]]; then
            jb_missing=1
            break
        fi
    done
    if (( jb_missing )); then
        log "Install JetBrainsMono Nerd Font (non-Mono, for Omarchy bar glyphs)"
        local jb_work jb_zip
        jb_work=$(mktemp -d)
        jb_zip="$jb_work/JetBrainsMono.zip"
        if download_file \
            "https://github.com/ryanoasis/nerd-fonts/releases/download/v${NERD_FONTS_VERSION}/JetBrainsMono.zip" \
            "$jb_zip"; then
            unzip -q -o -d "$jb_work/out" "$jb_zip" \
                'JetBrainsMonoNerdFont-Regular.ttf' \
                'JetBrainsMonoNerdFont-Bold.ttf' \
                'JetBrainsMonoNerdFont-Italic.ttf' \
                'JetBrainsMonoNerdFont-BoldItalic.ttf'
            cp "$jb_work"/out/JetBrainsMonoNerdFont-{Regular,Bold,Italic,BoldItalic}.ttf \
                "$LOCAL_PREFIX/share/fonts/"
            fonts_updated=1
        fi
        rm -rf "$jb_work"
    fi

    if (( fonts_updated )); then
        fc-cache -f "$LOCAL_PREFIX/share/fonts" >/dev/null 2>&1 || true
    fi

    # Point monospace fontconfig default at JetBrainsMono Nerd Font (non-Mono)
    # when unconfigured or still set to the narrow Mono variant.
    local fontconfig_file="$HOME/.config/fontconfig/fonts.conf"
    if [[ ! -f $fontconfig_file ]] || grep -q "JetBrainsMono Nerd Font Mono" "$fontconfig_file" 2>/dev/null; then
        OMARCHY_PATH="$OMARCHY_DIR" \
        OMARCHY_FONT_HEADLESS=1 \
        PATH="$LOCAL_PREFIX/bin:$OMARCHY_DIR/bin:$PATH" \
        "$OMARCHY_DIR/bin/omarchy-font-set" "JetBrainsMono Nerd Font" >/dev/null 2>&1 || true
    fi

    # Expose omarchy-themes-backgrounds in the <theme>/backgrounds/ layout that
    # omarchy-theme-set and omarchy-theme-bg-boot-intro expect via OMARCHY_PACKAGED_THEMES_PATH.
    if [[ -d "$OMARCHY_BACKGROUNDS_DIR" ]]; then
        mkdir -p "$OMARCHY_BACKGROUNDS_LINK_ROOT"
        local theme_bg_dir theme_slug
        for theme_bg_dir in "$OMARCHY_BACKGROUNDS_DIR"/*/; do
            [[ -d $theme_bg_dir ]] || continue
            theme_slug=$(basename "$theme_bg_dir")
            [[ $theme_slug == .* ]] && continue
            mkdir -p "$OMARCHY_BACKGROUNDS_LINK_ROOT/$theme_slug"
            ln -sfn "${theme_bg_dir%/}" "$OMARCHY_BACKGROUNDS_LINK_ROOT/$theme_slug/backgrounds"
        done
        # Clean up any symlinks left behind by removed/renamed upstream themes.
        find "$OMARCHY_BACKGROUNDS_LINK_ROOT" -xtype l -delete 2>/dev/null || true
    fi

    # Install or refresh Omarchy's original PNG fallback app icons using the same
    # slugified icon IDs as upstream's PKGBUILD (e.g. "Google Maps.png" ->
    # "google-maps.png") so switching the icon set to "Original" keeps both
    # Omarchy dock apps and web apps valid (Papercraft/Arcade's scalable/*.svg
    # symlinks still take priority when selected).
    if [[ -d "$OMARCHY_DIR/applications/icons" ]]; then
        local app_icon app_icon_name app_icon_id app_icon_dest
        for app_icon in "$OMARCHY_DIR/applications/icons"/*.png; do
            [[ -f $app_icon ]] || continue
            app_icon_name=$(basename "$app_icon")
            app_icon_id=$(printf '%s\n' "${app_icon_name%.*}" \
                | tr '[:upper:]' '[:lower:]' \
                | sed 's/[^[:alnum:]]\+/-/g; s/^-//; s/-$//')
            app_icon_dest="$LOCAL_PREFIX/share/icons/hicolor/512x512/apps/${app_icon_id}.png"
            if ! cmp -s "$app_icon" "$app_icon_dest" 2>/dev/null; then
                cp "$app_icon" "$app_icon_dest"
            fi
        done
    fi

    # Install or refresh core Omarchy desktop entries referenced by the dock and bindings.
    local desktop_entry
    for desktop_entry in \
        omarchy-terminal.desktop \
        omarchy-browser.desktop \
        omarchy-agent.desktop \
        omarchy-launch-editor.desktop \
        "Activity Monitor.desktop"; do
        if [[ -f "$OMARCHY_DIR/applications/$desktop_entry" ]]; then
            if ! cmp -s "$OMARCHY_DIR/applications/$desktop_entry" "$LOCAL_PREFIX/share/applications/$desktop_entry" 2>/dev/null; then
                cp "$OMARCHY_DIR/applications/$desktop_entry" "$LOCAL_PREFIX/share/applications/$desktop_entry"
            fi
        fi
    done

    # Fallback uwsm-app shim if the distro's uwsm package does not ship /usr/bin/uwsm-app.
    if ! command -v uwsm-app >/dev/null 2>&1; then
        cat > "$LOCAL_PREFIX/bin/uwsm-app" <<'EOF'
#!/bin/bash
set -euo pipefail

if [[ ${1:-} == "--" ]]; then
    shift
fi

if command -v uwsm >/dev/null 2>&1 && uwsm check is-active >/dev/null 2>&1; then
    exec uwsm app -- "$@"
fi

exec "$@"
EOF
        chmod +x "$LOCAL_PREFIX/bin/uwsm-app"
    fi

    # Export Omarchy env vars into uwsm's Hyprland session environment so
    # "Hyprland (uwsm-managed)" and uwsm-app inherit OMARCHY_PATH and ~/.local/bin.
    cat > "$HOME/.config/uwsm/env-hyprland" <<EOF
export OMARCHY_PATH="$OMARCHY_DIR"
export OMARCHY_PACKAGED_THEMES_PATH="$OMARCHY_BACKGROUNDS_LINK_ROOT"
export PATH="$LOCAL_PREFIX/bin:$OMARCHY_DIR/bin:\$PATH"
EOF

    # Also expose OMARCHY_PATH and ~/.local/bin to systemd --user / GDM sessions
    # so even the non-uwsm "Hyprland" session finds ~/repo/omarchy and quickshell.
    cat > "$HOME/.config/environment.d/omarchy.conf" <<EOF
OMARCHY_PATH=$OMARCHY_DIR
OMARCHY_PACKAGED_THEMES_PATH=$OMARCHY_BACKGROUNDS_LINK_ROOT
PATH=$LOCAL_PREFIX/bin:\${PATH}
EOF

    # Disable hyprsunset's global graphical-session unit so it doesn't fail on
    # GNOME logins (Omarchy's nightlight service manages hyprsunset inside Hyprland).
    systemctl --user disable hyprsunset.service >/dev/null 2>&1 || true

    # Seed default Hyprland config files without overwriting existing user files.
    local hypr_file
    for hypr_file in hyprland.lua autostart.lua bindings.lua input.lua looknfeel.lua monitors.lua hyprsunset.conf xdph.conf; do
        if [[ -f "$OMARCHY_DIR/config/hypr/$hypr_file" && ! -f "$HOME/.config/hypr/$hypr_file" ]]; then
            cp "$OMARCHY_DIR/config/hypr/$hypr_file" "$HOME/.config/hypr/$hypr_file"
        fi
    done

    # Point hyprland.lua's fallback path at $OMARCHY_DIR instead of /usr/share/omarchy.
    if [[ -f "$HOME/.config/hypr/hyprland.lua" ]]; then
        sed -i "s|\"/usr/share/omarchy\"|\"$OMARCHY_DIR\"|g" "$HOME/.config/hypr/hyprland.lua"
    fi

    # Apply personal touchpad gestures and workspace animations from this dotfiles repo.
    upsert_managed_block \
        "$HOME/.config/hypr/input.lua" \
        "$TOUCHPAD_BLOCK_BEGIN" \
        "$TOUCHPAD_BLOCK_END" \
        "$(cat "$SRC_DIR/desktop/hypr-touchpad.lua")"

    upsert_managed_block \
        "$HOME/.config/hypr/looknfeel.lua" \
        "$LOOKNFEEL_BLOCK_BEGIN" \
        "$LOOKNFEEL_BLOCK_END" \
        "$(cat "$SRC_DIR/desktop/hypr-workspace-animation.lua")"

    # Debian/Ubuntu fallback overrides: use Nautilus when Omarchy's folio isn't installed,
    # point packaged theme backgrounds at ~/.local/share/omarchy-backgrounds,
    # and fall back to gtk3 platform theme when qtengine isn't available.
    remove_managed_block \
        "$HOME/.config/hypr/bindings.lua" \
        "$LEGACY_UBUNTU_BINDINGS_BEGIN" \
        "$LEGACY_UBUNTU_BINDINGS_END"
    upsert_managed_block \
        "$HOME/.config/hypr/bindings.lua" \
        "$DEBIAN_BINDINGS_BEGIN" \
        "$DEBIAN_BINDINGS_END" \
        "hl.env(\"OMARCHY_PACKAGED_THEMES_PATH\", \"$OMARCHY_BACKGROUNDS_LINK_ROOT\")
if o.cmd_missing(\"folio\") and o.cmd_present(\"nautilus\") then
  o.rebind(\"SUPER + SHIFT + F\", \"File manager\", { launch = \"nautilus --new-window\" })
  o.rebind(\"SUPER + ALT + SHIFT + F\", \"File manager (cwd)\", { launch = \"nautilus --new-window\" })
end
if not o.cmd_present(\"qtengine\") then
  hl.env(\"QT_QPA_PLATFORMTHEME\", \"gtk3\")
end"

    # Configure xdg-terminal-exec to launch Ghostty if present.
    if [[ -f "$HOME/.local/share/applications/com.mitchellh.ghostty.desktop" ]]; then
        if [[ ! -f "$HOME/.config/xdg-terminals.list" ]]; then
            printf 'com.mitchellh.ghostty.desktop\n' > "$HOME/.config/xdg-terminals.list"
        fi
    fi

    # Seed ~/.config/omarchy/shell.json with Arch-only system-update disabled
    # and Debian/Ubuntu-appropriate dock pins.
    if [[ ! -f "$HOME/.config/omarchy/shell.json" ]]; then
        jq '
            .disabledPlugins = ((.disabledPlugins // []) + ["omarchy.system-update"] | unique)
            | .bar.layout.centerEnd = ((.bar.layout.centerEnd // []) | map(select(.id != "omarchy.system-update")))
            | .dock.pinned = ((.dock.pinned // [])
                | map(if . == "folio" then "org.gnome.Nautilus" else . end)
                | map(select(. != "omacalc" and . != "omawrite" and . != "cliamp" and . != "Game Vibes")))
        ' "$OMARCHY_DIR/config/omarchy/shell.json" > "$HOME/.config/omarchy/shell.json"
    fi

    # Hide Arch/pacman-only menu items under Install, Remove, and Update while
    # keeping Debian/Ubuntu-compatible entries (Theme, Background, Icons, Web App,
    # TUI, Process/Hardware restarts, Config resets, Firmware, Time).
    local menu_ext="$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
    local menu_marker="// Managed by dotfiles/setup_omarchy_debian.sh"
    local legacy_menu_marker="// Managed by dotfiles/setup_omarchy_ubuntu.sh"
    if [[ ! -f $menu_ext ]] || head -n 1 "$menu_ext" | grep -qxE "^(${menu_marker}|${legacy_menu_marker})$"; then
        python3 - "$OMARCHY_DIR/default/omarchy/omarchy-menu.jsonc" "$menu_ext" "$menu_marker" <<'PY'
import json
import re
import sys

src_path, dst_path, marker = sys.argv[1], sys.argv[2], sys.argv[3]

with open(src_path, encoding="utf-8") as f:
    raw = f.read()

out, i, n, in_str, esc = [], 0, len(raw), False, False
while i < n:
    c = raw[i]
    if in_str:
        out.append(c)
        if esc:
            esc = False
        elif c == "\\":
            esc = True
        elif c == '"':
            in_str = False
        i += 1
    else:
        if c == '"':
            in_str = True
            out.append(c)
            i += 1
        elif c == "/" and i + 1 < n and raw[i + 1] == "/":
            while i < n and raw[i] != "\n":
                i += 1
        else:
            out.append(c)
            i += 1

data = json.loads(re.sub(r",(\s*[}\]])", r"\1", "".join(out)))

keep_install = {
    "install",
    "install.style",
    "install.style.theme",
    "install.style.background",
    "install.style.icons",
    "install.webapp",
    "install.tui",
}
keep_remove = {
    "remove",
    "remove.theme",
    "remove.icons",
    "remove.webapp",
    "remove.tui",
}
hide_update_exact = {
    "update.omarchy",
    "update.channel",
    "update.kernel",
    "update.password",
    "update.games",
}

hidden = {}
for key in data:
    if (key.startswith("install.") and key not in keep_install) or \
       (key.startswith("remove.") and key not in keep_remove) or \
       (key in hide_update_exact or key.startswith("update.channel.")):
        hidden[key] = {"when": "false"}

with open(dst_path, "w", encoding="utf-8") as f:
    f.write(marker + "\n")
    f.write("// Hides Arch/pacman-only menu items on Debian/Ubuntu while preserving\n")
    f.write("// Theme, Background, Icons, Web App, TUI, and process/config entries.\n")
    json.dump(hidden, f, indent=2)
    f.write("\n")
PY
    fi

    # Initialize the default Omarchy theme headlessly so the first Hyprland login
    # already has theme colors and wallpaper state populated.
    if [[ ! -s "$HOME/.local/state/omarchy/current/theme.name" ]]; then
        log "Seed initial Omarchy theme"
        local default_theme
        default_theme=$(
            OMARCHY_PATH="$OMARCHY_DIR" \
            PATH="$LOCAL_PREFIX/bin:$OMARCHY_DIR/bin:$PATH" \
            "$OMARCHY_DIR/bin/omarchy-theme-default" 2>/dev/null || echo "Tokyo Night"
        )
        OMARCHY_PATH="$OMARCHY_DIR" \
        OMARCHY_PACKAGED_THEMES_PATH="$OMARCHY_BACKGROUNDS_LINK_ROOT" \
        OMARCHY_THEME_HEADLESS=1 \
        PATH="$LOCAL_PREFIX/bin:$OMARCHY_DIR/bin:$PATH" \
        "$OMARCHY_DIR/bin/omarchy-theme-set" "$default_theme" || true
    fi

    if [[ -f "$HOME/.local/state/omarchy/current/theme/btop.theme" ]]; then
        ln -snf "$HOME/.local/state/omarchy/current/theme/btop.theme" \
            "$HOME/.config/btop/themes/current.theme"
    fi

    # If re-running inside an active Hyprland session, refresh live env, config, and shell.
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null 2>&1; then
        log "Reload active Hyprland and Omarchy shell session"
        systemctl --user set-environment \
            OMARCHY_PATH="$OMARCHY_DIR" \
            OMARCHY_PACKAGED_THEMES_PATH="$OMARCHY_BACKGROUNDS_LINK_ROOT" >/dev/null 2>&1 || true
        hyprctl reload >/dev/null 2>&1 || true
        if [[ -x "$OMARCHY_DIR/bin/omarchy-restart-shell" ]]; then
            OMARCHY_PATH="$OMARCHY_DIR" \
            OMARCHY_PACKAGED_THEMES_PATH="$OMARCHY_BACKGROUNDS_LINK_ROOT" \
            PATH="$LOCAL_PREFIX/bin:$OMARCHY_DIR/bin:$PATH" \
            "$OMARCHY_DIR/bin/omarchy-restart-shell" >/dev/null 2>&1 || true
        fi
    fi
}

verify_install() {
    log "Verify installed binaries and libraries"
    local ok=1

    if command -v Hyprland >/dev/null 2>&1; then
        Hyprland --version | head -n 3
    else
        echo "Warning: Hyprland is not installed yet (run without --skip-root)." >&2
        ok=0
    fi

    if [[ -x "$LOCAL_PREFIX/bin/quickshell" ]]; then
        "$LOCAL_PREFIX/bin/quickshell" --version
        ldd "$LOCAL_PREFIX/bin/quickshell" | grep -E 'libQt6Core|not found' || true
    else
        echo "Error: $LOCAL_PREFIX/bin/quickshell was not built." >&2
        ok=0
    fi

    if [[ -f "$OMARCHY_DIR/shell/shell.qml" ]]; then
        echo "Omarchy checkout: $OMARCHY_DIR ($(git -C "$OMARCHY_DIR" describe --tags --always))"
    else
        echo "Error: $OMARCHY_DIR/shell/shell.qml missing." >&2
        ok=0
    fi

    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null 2>&1; then
        local hypr_errors
        hypr_errors=$(hyprctl configerrors 2>/dev/null || true)
        if [[ -n $hypr_errors ]]; then
            echo "Warning: hyprctl configerrors reported:" >&2
            echo "$hypr_errors" >&2
        fi
    fi

    if (( ! ok )); then
        return 1
    fi

    cat <<EOF

Done! Your existing desktop session is untouched.
To try Omarchy:
  1. Log out of your current desktop session.
  2. Click the gear icon in GDM and select "Hyprland (uwsm-managed)" (recommended)
     or "Hyprland".
  3. Log in.
EOF
}

main() {
    parse_args "$@"
    detect_distro
    common_preamble

    if [[ -n $ONLY_STEP ]]; then
        case "$ONLY_STEP" in
            root) setup_root_deps ;;
            repos) setup_repos ;;
            qt) build_qt6 ;;
            quickshell) build_quickshell ;;
            config) setup_user_config ;;
            verify) verify_install ;;
            *)
                echo "Error: unknown step: $ONLY_STEP" >&2
                usage >&2
                exit 1
                ;;
        esac
        return 0
    fi

    setup_root_deps
    setup_repos
    build_qt6
    build_quickshell
    setup_user_config
    verify_install
    goodbye
}

main "$@"
