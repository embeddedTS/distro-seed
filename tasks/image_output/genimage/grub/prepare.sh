#!/bin/bash
set -euo pipefail

root_image=$1
esp=$2
qemu_path=$(command -v "$DS_QEMU_STATIC")
work=$(mktemp -d /vm-work/grub.XXXXXX)
root=$work/root
disk=$work/disk.img
loop=
mkdir "$root"

cleanup() {
    if mountpoint -q "$root"; then
        rm -f "$root$qemu_path" "$root/tmp/distro-seed-grub.cfg" "$root/tmp/distro-seed-grubarm.efi"
        umount -R "$root"
    fi
    if [[ -n "$loop" ]]; then
        losetup -d "$loop"
    fi
    rm -rf "$work"
}
trap cleanup EXIT

for asset in EFI/BOOT/BOOTARM.EFI EFI/debian/shimarm.efi; do
    if [[ ! -s "$esp/$asset" ]]; then
        echo "The EFI source directory must contain $asset" >&2
        exit 1
    fi
done
# Debian's GRUB scripts skip loop devices backed directly by filesystem files.
# Present the root as GPT partition 2, as it will be on the generated disk.
root_start=$((8192 + 131072))
root_sectors=$(($(stat -c %s "$root_image") / 512))
truncate -s "$(((root_start + root_sectors + 34) * 512))" "$disk"
sfdisk --quiet "$disk" <<PART
label: gpt
unit: sectors

start=8192, size=131072, type=U
start=$root_start, size=$root_sectors, type=L
PART
dd if="$root_image" of="$disk" oflag=seek_bytes seek="$((root_start * 512))" \
    bs=4M conv=sparse,notrunc status=none
loop=$(losetup --find --show --partscan "$disk")
udevadm settle
partition=${loop}p2
mount "$partition" "$root"
if [[ -f "$root/etc/sprout/efi.conf" ]]; then
    python3 "$root/usr/bin/sprout" efi-dtbs --root "$root" --esp "$esp"
    test -s "$esp/EFI/embeddedts/dtbs.conf"
fi
root_uuid=$(blkid -s UUID -o value "$partition")
test -n "$root_uuid"

install -D "$qemu_path" "$root$qemu_path"
DS_TARGET_ROOTFS="$root" /src/common/vm/mount-target.sh

install -d "$root/boot/grub/arm-efi" "$root/boot/efi" "$root/etc/default/grub.d"
cp -a "$root/usr/lib/grub/arm-efi/." "$root/boot/grub/arm-efi/"
cat > "$root/etc/default/grub.d/30-distro-seed-efi.cfg" <<'GRUB'
GRUB_TERMINAL=console
GRUB_TIMEOUT_STYLE=hidden
GRUB_TIMEOUT=0
GRUB_DISABLE_OS_PROBER=true
GRUB
console=$CONFIG_DS_OUTPUT_GENIMAGE_GRUB_CONSOLE
if [[ -n "$console" ]]; then
    if [[ ! "$console" =~ ^[a-zA-Z0-9_,]+$ ]]; then
        echo "Invalid GRUB Linux console: $console" >&2
        exit 1
    fi
    printf 'GRUB_CMDLINE_LINUX="${GRUB_CMDLINE_LINUX:+$GRUB_CMDLINE_LINUX }console=%s"\n' "$console" >> "$root/etc/default/grub.d/30-distro-seed-efi.cfg"
fi
if ! awk '$1 !~ /^#/ && $2 == "/boot/efi" { found = 1 } END { exit !found }' "$root/etc/fstab"; then
    printf 'LABEL=TS-EFI /boot/efi vfat umask=0077,nofail 0 2\n' >> "$root/etc/fstab"
fi

cat > "$root/tmp/distro-seed-grub.cfg" <<GRUB
search --no-floppy --fs-uuid --set=root $root_uuid
set prefix=(\$root)/boot/grub
configfile \$prefix/grub.cfg
GRUB
# Preload commands that grub-mkconfig uses before GRUB can load modules from disk.
chroot "$root" grub-mkimage -O arm-efi -p /boot/grub -c /tmp/distro-seed-grub.cfg \
    -o /tmp/distro-seed-grubarm.efi \
    part_gpt part_msdos fat ext2 normal configfile linux search search_fs_uuid \
    echo test loadenv efifwsetup terminal serial gettext gzio xzio lzopio bli probe
install -m 0644 "$root/tmp/distro-seed-grubarm.efi" "$esp/EFI/debian/grubarm.efi"
chroot "$root" grub-mkconfig -o /boot/grub/grub.cfg
chroot "$root" grub-script-check /boot/grub/grub.cfg
grep -Eq "^[[:space:]]+linux[[:space:]].* root=UUID=$root_uuid([[:space:]]|$)" "$root/boot/grub/grub.cfg"
grep -Eq '^[[:space:]]+initrd[[:space:]]' "$root/boot/grub/grub.cfg"
rm -f "$root$qemu_path" "$root/tmp/distro-seed-grub.cfg" "$root/tmp/distro-seed-grubarm.efi"
for mountpoint in dev sys proc; do
    umount -R "$root/$mountpoint"
done
/src/tasks/core/rootfs_identification/add_version_sums.sh "$root"
umount "$root"
dd if="$partition" of="$root_image" bs=4M conv=sparse status=none
