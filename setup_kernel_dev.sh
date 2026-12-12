#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

# A few packages needed for kernel build and/or BPF related tools.

# for kernel itself
apt_install flex bison gawk libssl-dev libelf-dev debhelper libdw-dev

# for tools/bpf, tools/lib/bpf, BTF
apt_install binutils-dev libreadline-dev libcap-dev clang llvm pahole

# if use Ubuntu default kernel config
# ./scripts/config --disable SYSTEM_TRUSTED_KEYS
# ./scripts/config --disable SYSTEM_REVOCATION_KEYS
