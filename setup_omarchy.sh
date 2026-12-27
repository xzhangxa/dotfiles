#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

WORK_DIR=""
TMUX_BLOCK_BEGIN="# >>> dotfiles: personal tmux settings >>>"
TMUX_BLOCK_END="# <<< dotfiles: personal tmux settings <<<"
TOUCHPAD_BLOCK_BEGIN="-- >>> dotfiles: personal Hyprland touchpad settings >>>"
TOUCHPAD_BLOCK_END="-- <<< dotfiles: personal Hyprland touchpad settings <<<"
LOOKNFEEL_BLOCK_BEGIN="-- >>> dotfiles: workspace animations >>>"
LOOKNFEEL_BLOCK_END="-- <<< dotfiles: workspace animations <<<"

cleanup() {
    if [[ -n ${WORK_DIR:-} ]]; then
        rm -rf -- "$WORK_DIR"
    fi
}

check_omarchy() {
    local command_name

    for command_name in omarchy pacman mise; do
        if ! command -v "$command_name" >/dev/null 2>&1; then
            echo "Error: $command_name is required; run this script on Omarchy." >&2
            exit 1
        fi
    done
}

install_packages() {
    log "Install additional packages"
    omarchy pkg add \
        curl wget rsync trash-cli htop clang cloc bear \
        gdb meson pkgconf fuse3 pkgfile ranger keyd

    log "Initialize pkgfile"
    sudo pkgfile --update
    sudo systemctl enable --now pkgfile-update.timer
}

setup_git() {
    log "Configure Git"
    cp "$SRC_DIR"/gitconfig "$HOME"/.gitconfig
}

setup_zsh_omarchy() {
    log "Install and configure Zsh"
    omarchy pkg add zsh
    setup_zsh_plugins
    cp "$SRC_DIR"/zshrc "$HOME"/.zshrc
    # Omarchy already includes Starship; only install our prompt configuration.
    cp "$SRC_DIR"/starship.toml "$HOME"/.config/starship.toml

    set_login_shell "$(command -v zsh)"
}

setup_tmux() {
    log "Merge personal Tmux settings into Omarchy's configuration"
    local tmux_config="$HOME/.config/tmux/tmux.conf"
    local omarchy_default="/usr/share/omarchy/config/tmux/tmux.conf"
    local updated_config="$WORK_DIR/tmux.conf"

    mkdir -p "$(dirname "$tmux_config")"
    if [[ ! -f $tmux_config ]]; then
        if [[ ! -f $omarchy_default ]]; then
            echo "Error: Omarchy's default Tmux configuration was not found." >&2
            return 1
        fi
        cp "$omarchy_default" "$tmux_config"
    fi

    # Remove only our previous managed block, retaining Omarchy defaults and
    # any other user customizations.
    awk -v begin="$TMUX_BLOCK_BEGIN" -v end="$TMUX_BLOCK_END" '
        $0 == begin { in_block = 1; next }
        $0 == end { in_block = 0; next }
        !in_block { print }
    ' "$tmux_config" > "$updated_config"

    {
        printf '\n%s\n' "$TMUX_BLOCK_BEGIN"
        cat "$SRC_DIR"/tmux.conf
        printf '%s\n' "$TMUX_BLOCK_END"
    } >> "$updated_config"

    cat "$updated_config" > "$tmux_config"
}

setup_keyd() {
    log "Configure keyd and input quirks"
    sudo mkdir -p /etc/libinput /etc/keyd
    sudo cp "$SRC_DIR"/desktop/keyd-default.conf /etc/keyd/default.conf
    sudo cp "$SRC_DIR"/desktop/local-overrides.quirks /etc/libinput/local-overrides.quirks
    sudo systemctl enable keyd.service
    sudo systemctl restart keyd.service
}

setup_touchpad() {
    log "Configure touchpad gestures and natural scrolling"
    local input_config="$HOME/.config/hypr/input.lua"

    mkdir -p "$(dirname "$input_config")"
    touch "$input_config"
    sed -i "/^$TOUCHPAD_BLOCK_BEGIN$/,/^$TOUCHPAD_BLOCK_END$/d" "$input_config"

    {
        printf '%s\n' "$TOUCHPAD_BLOCK_BEGIN"
        cat "$SRC_DIR"/desktop/hypr-touchpad.lua
        printf '%s\n' "$TOUCHPAD_BLOCK_END"
    } >> "$input_config"
}

setup_workspace_animation() {
    log "Enable workspace switch animations"
    local looknfeel_config="$HOME/.config/hypr/looknfeel.lua"

    mkdir -p "$(dirname "$looknfeel_config")"
    touch "$looknfeel_config"
    sed -i "/^$LOOKNFEEL_BLOCK_BEGIN$/,/^$LOOKNFEEL_BLOCK_END$/d" "$looknfeel_config"

    {
        printf '%s\n' "$LOOKNFEEL_BLOCK_BEGIN"
        cat "$SRC_DIR"/desktop/hypr-workspace-animation.lua
        printf '%s\n' "$LOOKNFEEL_BLOCK_END"
    } >> "$looknfeel_config"
}

setup_ghostty() {
    log "Install Ghostty through Omarchy"
    omarchy install terminal ghostty
}

setup_edge() {
    log "Install Microsoft Edge through Omarchy and make it the default browser"
    omarchy install browser edge
    omarchy default browser edge
}

setup_vscode() {
    log "Install VSCode through Omarchy"
    omarchy install editor vscode
}

setup_neovim() {
    log "Make Neovim the default editor through Omarchy"
    omarchy default editor nvim
}

setup_opencode() {
    log "Install OpenCode CLI and Desktop through Omarchy"
    omarchy install ai cli opencode
    omarchy install and launch 'OpenCode Desktop' opencode-desktop ai.opencode.desktop
}

setup_flclash() {
    log "Install FlClash from the AUR through Omarchy"
    omarchy pkg aur add flclash-bin
}

setup_fcitx() {
    log "Add Pinyin through Omarchy"
    omarchy setup input pinyin
}

setup_python() {
    log "Install Python through Omarchy"
    omarchy install dev env python
}

setup_rust() {
    log "Install Rust through Omarchy"
    omarchy install dev env rust
    "$HOME/.cargo/bin/rustup" component add rust-analyzer
}

main() {
    check_omarchy
    common_preamble
    WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/zx_setup_omarchy.XXXXXX")
    trap cleanup EXIT

    install_packages
    setup_git
    setup_zsh_omarchy
    setup_tmux
    setup_keyd
    setup_touchpad
    setup_workspace_animation
    setup_ghostty
    setup_edge
    setup_vscode
    setup_neovim
    setup_opencode
    setup_flclash
    setup_fcitx
    setup_python
    setup_rust

    goodbye
}

main "$@"
