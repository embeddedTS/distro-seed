#!/bin/bash -e

if [[ "$CONFIG_DS_SPROUT_EMBEDDED_SCRIPT" != y ]] && [[ -z "$CONFIG_DS_SPROUT_KERNEL_OPTIONS" || ( -n "$CONFIG_DS_SPROUT_FIT_CONFIG" && ! "$CONFIG_DS_SPROUT_FIT_CONFIG" =~ ^conf-[A-Za-z0-9,._+-]+$ ) ]]; then
    echo "Set the Sprout Linux command line and a valid FIT configuration override if needed" >&2
    exit 1
fi
make -s -C "$DS_TASK_WORK/source" install DESTDIR="$DS_OVERLAY"
install -d "$DS_OVERLAY/etc/sprout" "$DS_OVERLAY_PKG_DEBIAN"
if [[ "$CONFIG_DS_SPROUT_EMBEDDED_SCRIPT" == y ]]; then
    printf '[boot]\n' > "$DS_OVERLAY/etc/sprout/fit.conf"
else
    cat > "$DS_OVERLAY/etc/sprout/extlinux.conf" <<EOF
[boot]
options = $CONFIG_DS_SPROUT_KERNEL_OPTIONS
EOF
    if [[ -n "$CONFIG_DS_SPROUT_FIT_CONFIG" ]]; then
        printf 'fit_config = %s\n' "$CONFIG_DS_SPROUT_FIT_CONFIG" >> "$DS_OVERLAY/etc/sprout/extlinux.conf"
    fi
fi
cat > "$DS_OVERLAY_PKG_DEBIAN/control" <<EOF
Package: sprout
Version: 0.4+distroseed2
Architecture: all
Maintainer: embeddedTS <support@embeddedts.com>
Depends: device-tree-compiler, python3, u-boot-tools
Description: U-Boot boot FIT management for installed kernels
EOF
