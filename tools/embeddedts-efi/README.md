# embeddedTS EFI device-tree launcher

## Debian 13 on tsimx93

`make tsimx9_debian_13_headless_defconfig` followed by `make` builds
`work/output/tsimx93-root.ext4` with the signed embeddedTS APT repository and
`linux-image-embeddedts-tsimx93-nxp`. The root filesystem also includes
Debian's ARM64 shim, signed GRUB, and initramfs tools.

With the root filesystem mounted, build a DT-only `tsimx93-dtbs.itb` from the
installed kernel using the packaged Sprout `dtb-fit` command, `--arch arm64`, and
`--match 'imx93-ts.*'`. Build the launcher with
`SPROUT_LOCAL_DTBS=1 build-launcher.sh BUILT_SHIM_DIR LIBFDT_DIR tsimx93-dtbs.itb BOOTAA64.EFI aarch64`.
For the launcher build libraries, build the upstream shim `shimaa64.so`
and `post-process-pe` targets with `ARCH=aarch64` and
`CROSS_COMPILE=aarch64-linux-gnu-`. The deployed shim and GRUB binaries
come from the Debian packages in the image.

Run `stage-tsimx93.sh MOUNTED_ROOTFS ESP_DIRECTORY BOOTAA64.EFI tsimx93-dtbs.itb`
as root to install the EFI files and create the initial GRUB menu. Use
`work/efi-stage` for the ESP directory. Unmount the root filesystem, enter
`make vm-shell`, and generate the GPT image:

```sh
export CONFIG_DS_OUTPUT_GENIMAGE_PATH=genimage/tsimx93_efi.cfg
export CONFIG_DS_OUTPUT_GENIMAGE_ESP_SOURCE=work/efi-stage
export CONFIG_DS_OUTPUT_GENIMAGE_XZ=y
export DS_OUTPUT_BASENAME=tsimx93-debian-13-headless-efi
/src/tasks/image_output/genimage/generate_image.sh
```

On the Kallax TS-9370, U-Boot 2026.01 was built from
`c85fd7b5a9fc` with `CONFIG_SHA256=y`. This revision reads the board
straps for DDR configuration. At startup, rebinding the eMMC lets U-Boot
register the disk with its EFI subsystem. The boot command then verifies
and extracts the TS-9370 tree from the FIT before launching the EFI
fallback executable. The launcher verifies the pinned FIT and starts
Debian shim. The preserved-root test layout has its ESP at `mmc 0:2`.
The generated disk image has its ESP at `mmc 0:1`.

```text
unbind /soc@0/bus@42800000/mmc@42850000
bind /soc@0/bus@42800000/mmc@42850000 fsl_esdhc
mmc list
sleep 1
setenv verify yes
if mmc dev 0 && fatload mmc 0:2 ${scriptaddr} /EFI/embeddedts/tsimx93-dtbs.itb &&
   imxtract ${scriptaddr} imx93-ts9370 ${fdt_addr_r} &&
   fatload mmc 0:2 ${loadaddr} /EFI/BOOT/BOOTAA64.EFI; then
    bootefi ${loadaddr} ${fdt_addr_r}
fi
```

The launcher also supports the ARM32 build used by the
[tsimx6ul EFI work](https://github.com/embeddedTS/distro-seed/tree/tsimx6ul-standard-efi/tools/embeddedts-efi).
The factory launcher compares the FIT with a compiled-in digest. Enforcing
Secure Boot also requires authenticating the launcher and provisioning the
shim trust chain.

The headless profile installs `sprout` from APT and preseeds
`/etc/sprout/efi.conf`. The staging script initializes the per-kernel FITs on
the ESP. Sprout's kernel hooks refresh them on the mounted ESP after upgrades.
The launcher can use those locally generated FITs with Secure Boot off and
retains its pinned FIT as a fallback.
