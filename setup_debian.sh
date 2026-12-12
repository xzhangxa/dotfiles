#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

common_preamble

log "Install necessary packages"
apt_update
apt_install \
            aptitude apt-file openssh-server curl wget rsync trash-cli unzip \
            git tmux zsh htop btop clang-format cloc bear \
            build-essential gdb cmake cmake-curses-gui meson pkgconf \
            fuse3 command-not-found ranger

copy_config_files

setup_gdb

setup_fzf

setup_zsh

log "Setup neovim and plugins"
download_file \
    https://github.com/neovim/neovim/releases/download/stable/nvim-linux-x86_64.appimage \
    ~/.local/bin/nvim
chmod +x ~/.local/bin/nvim
install_nvim_config

log "Setup lazygit"
LAZYGIT_VERSION=$(curl -s "https://api.github.com/repos/jesseduffield/lazygit/releases/latest" | grep -Po '"tag_name": "v\K[^"]*')
download_file \
    "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_Linux_x86_64.tar.gz" \
    lazygit.tar.gz
tar xf lazygit.tar.gz lazygit
mv lazygit ~/.local/bin
install_lazygit_config

setup_uv

setup_rust

goodbye
