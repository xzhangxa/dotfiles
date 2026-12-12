#!/bin/bash

set -euo pipefail

# shellcheck source=lib_common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib_common.sh"
require_non_root

apt_update
apt_install software-properties-common

sudo add-apt-repository -y ppa:kobuk-team/intel-graphics

apt_install libze-intel-gpu1 libze1 intel-metrics-discovery intel-opencl-icd clinfo intel-gsc
apt_install intel-media-va-driver-non-free libmfx-gen1.2 libvpl2 libvpl-tools libva-glx2 va-driver-all vainfo
apt_install libze-dev intel-ocloc
apt_install libze-intel-gpu-raytracing

sudo usermod -a -G video "${USER}"
sudo usermod -a -G render "${USER}"
