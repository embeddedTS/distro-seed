# embeddedTS EFI device-tree launcher

U-Boot's EFI boot method finds `EFI/BOOT/BOOTARM.EFI` on the ESP. This
launcher authenticates the contents of
`EFI/embeddedts/tsimx6ul-dtbs.itb` against a digest compiled into the launcher,
selects a tree using the firmware's FDT and applies firmware fixups through
the EFI DT Fixup protocol. It starts `EFI/debian/shimarm.efi`, which starts
the Debian ARM EFI GRUB binary next to it.

On TS-7100 systems, the firmware's `/chosen/io-model` strap value selects
the TS-7100-Z (1) or TS-7100 (3) tree even when the firmware uses a common
control tree. Firmware that exposes the detected strap only through its
`io_model` environment variable can copy the control tree to RAM, set
`/chosen/io-model` there, and pass the copy through `fdt_addr` before
starting the EFI bootflow.

The tested TS-4100 firmware lacks `bbdetect` and supplies the generic TS-4100
model. For a board on a known TS-8551 carrier, set a local model hint in a
RAM copy of the firmware tree before starting the EFI bootflow:

```text
fdt move ${fdtcontroladdr} ${fdt_addr_r} 0x20000
fdt addr ${fdt_addr_r}
fdt set / model "embeddedTS i.MX6UL TS-4100 (TS-8551)"
fdt resize 0
env set fdt_addr ${fdt_addr_r}
bootflow scan -Gbl mmc1
```

The launcher uses the model hint to select `imx6ul-ts4100-16` from the
authenticated FIT. The `fdt resize 0` step trims unused space from the
copied firmware tree. The tested board stalled after GRUB when handed the
full 128 KiB copy.

Use upstream shim 16.1 (commit `afc49558b34548644c1cd0ad1b6526a9470182ed`)
with its submodules. Apply `shim-armv7-cache.patch` before building shim
for `ARCH=arm CROSS_COMPILE=arm-linux-gnueabi-`. The ARMv7 patch synchronizes
the instruction cache before starting GRUB using CPU instructions available
under EFI. Use the shim build directory as the first argument to
`build-launcher.sh`.
The remaining arguments are the libfdt source directory, the DTB FIT, and the
destination EFI executable. The factory FIT remains pinned to the launcher.
A verified deployment must authenticate the launcher and provision the shim
trust chain.

For local development, build with `SPROUT_LOCAL_DTBS=1`. This launcher
honors `EFI/embeddedts/dtbs.conf` only when EFI reports `SecureBoot=0`. Sprout
lists the preferred and fallback FIT filenames there. The launcher checks the
digest in each filename and looks for a matching board tree. If neither
candidate can be used, it loads the pinned factory FIT. The local digests
check integrity. The factory FIT remains the trusted path under Secure Boot.

The `tsimx6ul_efi.cfg` genimage layout can package those staged ESP files
through `DS_OUTPUT_GENIMAGE_ESP_SOURCE` alongside `rootfs.ext4`.

For the Debian 13 armhf test image, generate `grubarm.efi` with
`grub-mkimage` using the modules from `grub-efi-arm-bin`.

```sh
grub-mkimage -O arm-efi -p /boot/grub -c tools/embeddedts-efi/grub-early.cfg \
  -o "$esp/EFI/debian/grubarm.efi" \
  part_gpt part_msdos fat ext2 normal configfile linux search search_label
```

Label the ext4 root filesystem `rootfs`. It carries the Linux image, Debian's
generated initramfs and `/boot/grub/grub.cfg`. A four-second timeout was
verified on the TS-7250-V3 with both menu and countdown styles over the
serial console. Mount the FAT partition labeled `TS-EFI` at `/boot/efi`.
