#!/bin/bash -e

# Trixie's kmod hook expects a *-linux-gnu path even on armhf (Debian #1103478).
# Keep the Debian hook intact so kernel upgrades use the same library locations.
install -d "$DS_OVERLAY/usr/lib/arm-linux-gnu" "$DS_OVERLAY/etc/initramfs-tools/conf.d"
for library in liblzma.so.5 libzstd.so.1; do
    ln -s "../arm-linux-gnueabihf/$library" "$DS_OVERLAY/usr/lib/arm-linux-gnu/$library"
done

# The build chroot has no /dev/root for the fsck hook to inspect.
printf 'FSTYPE=ext4\n' > "$DS_OVERLAY/etc/initramfs-tools/conf.d/distro-seed-efi"
