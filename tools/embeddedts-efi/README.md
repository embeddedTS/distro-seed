# embeddedTS EFI device-tree launcher

U-Boot's EFI boot method finds `EFI/BOOT/BOOTARM.EFI` on the ESP. This
launcher authenticates the contents of
`EFI/embeddedts/tsimx6ul-dtbs.itb` against a digest compiled into the launcher,
selects a tree using the firmware's FDT and applies firmware fixups through
the EFI DT Fixup protocol. It starts `EFI/debian/shimarm.efi`, which starts
the Debian ARM EFI GRUB binary next to it.

Build upstream shim 16.1 for `ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-`
and use its output directory as the first argument to `build-launcher.sh`.
The remaining arguments are the libfdt source directory, the DTB FIT, and the
destination EFI executable. Build the FIT with DTBs from the same kernel used
on the image. This launcher must be rebuilt when the FIT changes. A verified
deployment must authenticate the launcher and provision the shim trust chain.

The `tsimx6ul_efi.cfg` genimage layout can package those staged ESP files
through `DS_OUTPUT_GENIMAGE_ESP_SOURCE` alongside `rootfs.ext4`.
