#!/bin/bash -e

DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends sprout

initramfs=no
if [[ "$CONFIG_DS_SPROUT_INITRAMFS" == y ]]; then
    initramfs=yes
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends initramfs-tools
    update-initramfs -c -k all
fi

printf 'INITRAMFS=%s\n' "$initramfs" > /etc/sprout.conf
sprout update
test -s /boot/boot.scr
