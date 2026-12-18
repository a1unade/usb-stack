ARG GUEST_PLATFORM=linux/amd64
FROM --platform=$GUEST_PLATFORM debian:trixie-slim AS build

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential linux-image-amd64 linux-headers-amd64 busybox-static \
    cpio gzip kmod pahole && rm -rf /var/lib/apt/lists/*

WORKDIR /work
COPY Makefile ./
COPY src ./src
COPY docker ./docker

RUN set -eu; \
    kernel=$(find /lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort -V | tail -n 1); \
    test -f "/boot/vmlinuz-$kernel"; \
    make module KDIR="/lib/modules/$kernel/build" W=1; \
    make cli CC=gcc CFLAGS='-std=c11 -O2 -Wall -Wextra -Wpedantic -Werror -static'; \
    mkdir -p /out; \
    cp "/boot/vmlinuz-$kernel" /out/vmlinuz; \
    KERNEL="$kernel" sh docker/pack.sh /out/initramfs.cpio.gz; \
    cp usb_stack.ko kernel_stack /out/; \
    printf '%s\n' "$kernel" > /out/kernel-version

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    qemu-system-x86 python3 && rm -rf /var/lib/apt/lists/*
COPY --from=build /out /opt/stack
COPY docker/usb-key.py /opt/stack/usb-key.py
COPY docker/run.sh /usr/local/bin/run-stack
RUN chmod +x /usr/local/bin/run-stack
ENTRYPOINT ["/usr/local/bin/run-stack"]
