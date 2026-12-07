# Sprout DT boot on Debian 13 armhf

The [launcher source and build instructions](https://github.com/embeddedTS/sprout/tree/cf015aa7037746c878e4293822ab2c68cffc9568/efi)
are maintained in Sprout. Build `BOOTARM.EFI` with the desired DT bundle
and stage it as `EFI/BOOT/BOOTARM.EFI` under `efi/tsimx6ul`. Stage
Debian shim as `EFI/debian/shimarm.efi`.

Run `make tsimx6ul_debian_13_headless_efi_defconfig` and `make`. The profile
requires Sprout 0.6 or later. It writes `/etc/sprout/efi.conf`, stages
`EFI/sprout/dtbs.itb` from the installed kernel, and builds GRUB's EFI
binary and initial menu. With Secure Boot enabled, the staged FIT must
match the digest pinned into the launcher.
