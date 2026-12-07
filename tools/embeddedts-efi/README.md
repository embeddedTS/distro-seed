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

For a Debian 13 armhf disk image, use the EFI headless profile. Stage the
launcher, shim, and the factory FIT pinned by the launcher before building.

```sh
make tsimx6ul_debian_13_headless_efi_defconfig
# Stage the EFI files in efi/tsimx6ul, then build the disk image.
make
```

The EFI source directory contains `EFI/BOOT/BOOTARM.EFI`,
`EFI/debian/shimarm.efi`, and `EFI/embeddedts/tsimx6ul-dtbs.itb`. The build
uses Debian's `grub-efi-arm-bin` to generate `EFI/debian/grubarm.efi` and
installs the matching modules under `/boot/grub/arm-efi`. It runs
`grub-mkconfig` against the image's ext4 filesystem so the initial menu uses
the correct root UUID. Debian's kernel hooks regenerate that menu for later
upgrades. The image mounts the FAT partition labeled `TS-EFI` at `/boot/efi`.

The EFI headless profile installs `sprout` from APT and preseeds
`/etc/sprout/efi.conf`. Image assembly runs Sprout against the installed
kernel and the staged ESP before formatting the FAT partition. Build
the launcher with `SPROUT_LOCAL_DTBS=1` to use these generated FITs when
Secure Boot is off. Once the image is running, the kernel hooks update
the FITs on the mounted ESP.
