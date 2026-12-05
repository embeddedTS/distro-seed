#!/bin/bash -e

if [[ ! "$CONFIG_DS_SPROUT_FIT_CONFIG" =~ ^conf-[A-Za-z0-9,._+-]+$ || -z "$CONFIG_DS_SPROUT_KERNEL_OPTIONS" ]]; then
    echo "Set the Sprout FIT configuration and Linux command line for this image" >&2
    exit 1
fi
make -s -C "$DS_TASK_WORK/source" install DESTDIR="$DS_OVERLAY"
install -d "$DS_OVERLAY/etc/sprout" "$DS_OVERLAY_PKG_DEBIAN"
cat > "$DS_OVERLAY/etc/sprout/extlinux.conf" <<EOF
[boot]
fit_config = $CONFIG_DS_SPROUT_FIT_CONFIG
options = $CONFIG_DS_SPROUT_KERNEL_OPTIONS
EOF
cat > "$DS_OVERLAY_PKG_DEBIAN/control" <<EOF
Package: sprout
Version: 0.2~distroseed1
Architecture: all
Maintainer: embeddedTS <support@embeddedts.com>
Depends: device-tree-compiler, python3
Description: U-Boot extlinux menu for installed embeddedTS kernels
EOF
