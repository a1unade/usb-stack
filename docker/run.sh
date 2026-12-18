#!/bin/sh
set -eu
exec qemu-system-x86_64 \
    -machine pc,accel=tcg \
    -cpu max -smp 2 -m 512 \
    -device qemu-xhci,id=xhci \
    -qmp unix:/tmp/usb-stack-qmp.sock,server=on,wait=off \
    -kernel /opt/stack/vmlinuz \
    -initrd /opt/stack/initramfs.cpio.gz \
    -append 'console=ttyS0 rdinit=/init quiet panic=1' \
    -nic none -nographic -no-reboot "$@"
