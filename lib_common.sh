#!/bin/bash

# Shared helpers and setup steps used by the setup_*.sh entrypoints.
# This is a library: it is meant to be *sourced*, not executed directly
# (hence the lib_ prefix rather than the setup_ prefix of the entrypoints).
# It resolves SRC_DIR to this repo so callers can use its functions regardless
# of their current working directory.

# Resolve the repo dir regardless of the caller's cwd. When sourced,
# BASH_SOURCE[0] points at this file, which lives at the repo root.
SRC_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

require_non_root() {
    if ((EUID == 0)); then
        echo "Error: run this script as a regular user, not with sudo." >&2
        exit 1
    fi
}

log() {
    printf '\n==> %s\n' "$*"
}

apt_update() {
    sudo --preserve-env=http_proxy,https_proxy apt-get update
}

apt_install() {
    sudo --preserve-env=http_proxy,https_proxy apt-get install -y "$@"
}

# The temporary suffix prevents an interrupted download from being mistaken
# for a complete file.
download_file() {
    local url=$1
    local destination=$2
    local partial="${destination}.part"

    mkdir -p "$(dirname "$destination")"
    rm -f -- "$partial"
    if ! wget -q -O "$partial" "$url"; then
        rm -f -- "$partial"
        return 1
    fi
    mv -- "$partial" "$destination"
}

common_preamble() {
    mkdir -p ~/.local/bin
    mkdir -p ~/.config
    mkdir -p /tmp/zx_setup
    cd /tmp/zx_setup
}

copy_config_files() {
    echo "=== Copy config files ==="
    cp "$SRC_DIR"/gitconfig ~/.gitconfig
    mkdir -p ~/.config/tmux
    cp "$SRC_DIR"/tmux.conf ~/.config/tmux/tmux.conf
    cp "$SRC_DIR"/dgdb ~/.local/bin
}

setup_gdb() {
    echo "=== Setup GDB ==="
    download_file https://raw.githubusercontent.com/cyrus-and/gdb-dashboard/master/.gdbinit ~/.gdbinit
    mkdir -p ~/.gdbinit.d
    cp "$SRC_DIR"/gdb_dashboard ~/.gdbinit.d/dashboard
}

setup_fzf() {
    echo "=== Setup fzf ==="
    if [ -d ~/.fzf ]; then
        git -C ~/.fzf pull --ff-only || true
    else
        git clone --depth 1 https://github.com/junegunn/fzf.git ~/.fzf
    fi
    ~/.fzf/install --all --no-fish
}

set_login_shell() {
    local shell_path=$1
    local current_shell

    if [[ $(uname) == Darwin ]]; then
        current_shell=$(dscl . -read "/Users/$(id -un)" UserShell | awk '{print $2}')
    else
        current_shell=$(getent passwd "$(id -un)" | cut -d: -f7)
    fi
    if [[ $current_shell == "$shell_path" ]]; then
        return 0
    fi

    chsh -s "$shell_path"
}

setup_zsh_plugins() {
    if [ -d ~/.zsh-plugins ]; then
        rm -rf ~/.zsh-plugins/
    fi
    mkdir -p ~/.zsh-plugins/omz
    git clone --depth=1 https://github.com/zsh-users/zsh-syntax-highlighting.git ~/.zsh-plugins/zsh-syntax-highlighting
    download_file \
        https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/refs/heads/master/plugins/extract/extract.plugin.zsh \
        ~/.zsh-plugins/omz/extract.plugin.zsh
    download_file \
        https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/refs/heads/master/plugins/command-not-found/command-not-found.plugin.zsh \
        ~/.zsh-plugins/omz/command-not-found.plugin.zsh
    download_file \
        https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/refs/heads/master/plugins/colored-man-pages/colored-man-pages.plugin.zsh \
        ~/.zsh-plugins/omz/colored-man-pages.plugin.zsh
}

setup_zsh() {
    echo "=== Setup zsh ==="
    curl -fsSL https://starship.rs/install.sh | sh -s -- -y -b ~/.local/bin
    setup_zsh_plugins
    cp "$SRC_DIR"/zshrc ~/.zshrc
    cp "$SRC_DIR"/starship.toml ~/.config/starship.toml
    set_login_shell "$(command -v zsh)"
}

install_nvim_config() {
    mkdir -p ~/.config/nvim
    rsync -a --delete --exclude .opencode-enabled --exclude lazy-lock.json "$SRC_DIR"/nvim/ ~/.config/nvim/
    local nvim_bin
    nvim_bin="$(command -v nvim || true)"
    if [ -z "$nvim_bin" ] && [ -x ~/.local/bin/nvim ]; then
        nvim_bin=~/.local/bin/nvim
    fi
    if [ -n "$nvim_bin" ]; then
        "$nvim_bin" --headless "+Lazy! sync" +qa
    fi
}

install_lazygit_config() {
    mkdir -p ~/.config/lazygit
    cp "$SRC_DIR"/lazygit.yml ~/.config/lazygit/config.yml
}

setup_uv() {
    echo "=== Setup uv ==="
    curl -LsSf https://astral.sh/uv/install.sh | sh
}

setup_rust() {
    echo "=== Setup rust and tools from cargo ==="
    # if rustup is slow:
    #   export RUSTUP_DIST_SERVER=https://mirrors.ustc.edu.cn/rust-static
    #   export RUSTUP_UPDATE_ROOT=https://mirrors.ustc.edu.cn/rust-static/rustup
    if ! command -v rustup >/dev/null 2>&1 && [ ! -x "$HOME/.cargo/bin/rustup" ]; then
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
    fi
    if [ -f "$HOME/.cargo/env" ]; then
        source "$HOME/.cargo/env"
    fi
    if ! command -v cargo >/dev/null 2>&1; then
        echo "cargo is unavailable after rustup setup (expected $HOME/.cargo/env or cargo on PATH)." >&2
        exit 1
    fi
    rustup update
    cargo install ripgrep bat fd-find tree-sitter-cli
    cargo install eza --locked
    rustup component add rust-analyzer
}

goodbye() {
    echo "remember to re-login."
    echo "Bye Bye."
}
