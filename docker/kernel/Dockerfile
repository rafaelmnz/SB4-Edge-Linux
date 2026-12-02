# Kernel build container (kernel, out-of-tree modules): Ubuntu 26.04 LTS. The kernel in out/ was built here, and its
# host tools (sign-file) link libcrypto.so.3, which Ubuntu 27.04 no longer ships, so modules are built here too.
FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential bc bison flex libssl-dev libelf-dev libdw-dev dwarves squashfs-tools xorriso systemd-ukify stubble python3-pefile python3-libfdt binutils gawk kmod cpio rsync git ca-certificates \
    debhelper-compat python3 zstd xz-utils lz4 device-tree-compiler curl wget \
    debootstrap ubuntu-keyring mtools dosfstools e2fsprogs fdisk gdisk grub-efi-arm64-bin grub-common \
    && rm -rf /var/lib/apt/lists/*
# GNU coreutils first in PATH (Ubuntu 26.04 defaults to uutils): uutils' "install -D" fails when parallel jobs create
# the same directory, which broke the kernel's dtbs_install in bindeb-pkg ("cannot create directory .../allwinner").
RUN mkdir -p /usr/local/lib/gnu-coreutils \
    && for f in $(dpkg -L gnu-coreutils | grep '^/usr/bin/gnu'); do ln -s "$f" "/usr/local/lib/gnu-coreutils/${f#/usr/bin/gnu}"; done \
    && test -x /usr/local/lib/gnu-coreutils/install
ENV PATH=/usr/local/lib/gnu-coreutils:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
WORKDIR /work
