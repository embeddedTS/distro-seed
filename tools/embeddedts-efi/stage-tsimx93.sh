#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 4 ]]; then
    echo "Usage: $0 MOUNTED_ROOTFS ESP_DIRECTORY BOOTAA64.EFI tsimx93-dtbs.itb" >&2
    exit 2
fi

root=$1
esp=$2
launcher=$3
fit=$4
mountpoint -q "$root"
uuid=$(findmnt -n -o UUID --target "$root")
test -n "$uuid"
grep -Fxq VERSION_CODENAME=trixie "$root/etc/os-release"

sed -i -E "s@^/dev/root([[:blank:]])@UUID=$uuid\\1@" "$root/etc/fstab"

# Get the actual installed version independently of the suite's metapackage.
mapfile -t releases < <(find "$root/boot" -maxdepth 1 -type f -name 'vmlinuz-*-tsimx93-nxp' -printf '%f\n' | sort -Vr)
if (("${#releases[@]}" == 0)); then
    echo "The root filesystem has no installed tsimx93 NXP kernel" >&2
    exit 1
fi
kernel=${releases[0]}
release=${kernel#vmlinuz-}
initrd=initrd.img-$release
if [[ ! -s "$root/boot/$initrd" ]]; then
    chroot "$root" update-initramfs -c -k "$release"
fi
test -s "$root/boot/$initrd"

install -Dm644 "$root/usr/lib/shim/shimaa64.efi.signed" "$esp/EFI/debian/shimaa64.efi"
install -Dm644 "$root/usr/lib/grub/arm64-efi-signed/grubaa64.efi.signed" "$esp/EFI/debian/grubaa64.efi"
install -Dm644 "$launcher" "$esp/EFI/BOOT/BOOTAA64.EFI"
install -Dm644 "$fit" "$esp/EFI/embeddedts/tsimx93-dtbs.itb"
if [[ -f "$root/etc/sprout/efi.conf" ]]; then
    python3 "$root/usr/bin/sprout" efi-dtbs --root "$root" --esp "$esp"
    test -s "$esp/EFI/embeddedts/dtbs.conf"
fi

install -d "$root/boot/efi" "$root/boot/grub" "$root/etc/default/grub.d"
if ! awk '$2 == "/boot/efi" { found = 1 } END { exit !found }' "$root/etc/fstab"; then
    printf 'LABEL=TS-EFI /boot/efi vfat umask=0077 0 2\n' >> "$root/etc/fstab"
fi
cat > "$root/etc/default/grub.d/tsimx93.cfg" <<'GRUB'
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT=5
GRUB_CMDLINE_LINUX="console=ttyLP0,115200"
GRUB
cat > "$esp/EFI/debian/grub.cfg" <<GRUB
echo "Debian ARM64 GRUB loaded from the EFI System Partition"
search --no-floppy --fs-uuid --set=root $uuid
set prefix=(\$root)/boot/grub
configfile \$prefix/grub.cfg
GRUB
cat > "$root/boot/grub/grub.cfg" <<GRUB
set default=0
set timeout_style=menu
set timeout=5
menuentry 'Debian GNU/Linux 13, Linux $release' {
    linux /boot/$kernel root=UUID=$uuid rootwait rw console=ttyLP0,115200
    initrd /boot/$initrd
}
GRUB
