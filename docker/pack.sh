#!/bin/sh
set -eu
output=${1:?usage: pack.sh OUTPUT}
kernel=${KERNEL:?set KERNEL to the guest kernel release}
module_root=${MODULE_ROOT:-}
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT HUP INT TERM
mkdir -p "$root/bin" "$root/dev" "$root/proc" "$root/sys" "$root/tmp" "$root/root" "$root/lib/modules/$kernel"
cp "${BUSYBOX:-/bin/busybox}" "$root/bin/busybox"
for applet in $("$root/bin/busybox" --list); do
    [ "$applet" = busybox ] || ln -s busybox "$root/bin/$applet"
done
for module in xhci_pci; do
    dependencies=$(modprobe -d "${module_root:-/}" --show-depends -S "$kernel" "$module")
    printf '%s\n' "$dependencies" | while read -r action path rest; do
        [ "$action" = insmod ] || continue
        guest_path=${path#"$module_root"}
        mkdir -p "$root$(dirname "$guest_path")"
        cp "$path" "$root$guest_path"
    done
done
cp "$module_root"/lib/modules/"$kernel"/modules.builtin* "$root/lib/modules/$kernel/"
touch "$root/lib/modules/$kernel/modules.order"
depmod -b "$root" "$kernel"
cp kernel_stack "$root/bin/kernel_stack"
cp usb_stack.ko "$root/usb_stack.ko"
cp docker/usb-list "$root/bin/usb-list"
chmod +x "$root/bin/usb-list"
cp docker/init "$root/init"
chmod +x "$root/init"
(cd "$root" && find . -print0 | cpio --null -o --format=newc --owner=0:0) | gzip -9 > "$output"
