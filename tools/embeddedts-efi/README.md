# embeddedTS EFI device-tree launcher

## Debian 13 on tsimx93

`make tsimx9_debian_13_headless_defconfig` followed by `make` builds
`work/output/tsimx93-root.ext4` with the signed embeddedTS APT repository and
`linux-image-embeddedts-tsimx93-nxp`. The root filesystem also includes
Debian's ARM64 shim, signed GRUB, and initramfs tools.

With the root filesystem mounted, build a DT-only `tsimx93-dtbs.itb` from the
installed kernel using Sprout's `dtb-fit` command, `--arch arm64`, and
`--match 'imx93-ts.*'`. Build the launcher with
`build-launcher.sh BUILT_SHIM_DIR LIBFDT_DIR tsimx93-dtbs.itb BOOTAA64.EFI aarch64`.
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

The TS-9370 test firmware's saved `fdt_addr` pointed to temporary RAM.
Clear it before the stock `bootflow scan -Gbl` so U-Boot supplies its
firmware tree as the identity input to the DT launcher.
On a board using the preserved-root layout with the ESP at `mmc 0:2`,
U-Boot can also launch the standard EFI fallback path explicitly:

```text
setenv fdt_addr
if fatload mmc 0:2 ${loadaddr} /EFI/BOOT/BOOTAA64.EFI; then
    bootefi ${loadaddr}
fi
```

The launcher also supports the ARM32 build used by the
[tsimx6ul EFI work](https://github.com/embeddedTS/distro-seed/tree/tsimx6ul-standard-efi/tools/embeddedts-efi).
The factory launcher compares the FIT with a compiled-in digest. Enforcing
Secure Boot also requires authenticating the launcher and provisioning the
shim trust chain.
