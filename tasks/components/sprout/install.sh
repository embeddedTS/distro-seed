#!/bin/bash -e

install -d "$DS_OVERLAY/etc/sprout"
if [[ "$CONFIG_DS_SPROUT_EFI_DTBS" == y ]]; then
    if [[ "$CONFIG_DS_ARCH_AARCH64" == y ]]; then
        arch=arm64
    else
        arch=arm
    fi
    printf '[efi]\narch = %s\nmatch = %s\nlayout = single\n' "$arch" "$CONFIG_DS_SPROUT_EFI_DTB_MATCH" \
        > "$DS_OVERLAY/etc/sprout/efi.conf"
    exit 0
fi

if [[ "$CONFIG_DS_SPROUT_EMBEDDED_SCRIPT" != y ]] && [[ -z "$CONFIG_DS_SPROUT_KERNEL_OPTIONS" || ( -n "$CONFIG_DS_SPROUT_FIT_CONFIG" && ! "$CONFIG_DS_SPROUT_FIT_CONFIG" =~ ^conf-[A-Za-z0-9,._+-]+$ ) ]]; then
    echo "Set the Sprout Linux command line and a valid FIT configuration override if needed" >&2
    exit 1
fi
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
