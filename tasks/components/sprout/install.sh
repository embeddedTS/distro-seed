#!/bin/bash -e

DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends sprout

initramfs=no
if [[ "$CONFIG_DS_SPROUT_INITRAMFS" == y ]]; then
    initramfs=yes
    if [[ "$DS_RELEASE" == trixie && "$DS_TARGET_ARCH" == armhf ]]; then
        # Debian bug #1108617 excludes armhf compression libraries from the kmod hook.
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends kmod
        if grep -Fq '/usr/lib/*-linux-gnu/' /usr/share/initramfs-tools/hooks/kmod; then
            compatibility=/usr/lib/arm-linux-gnu
            install -d "$compatibility"
            for library in liblzma.so.5 libzstd.so.1; do
                if [[ ! -e "$compatibility/$library" && ! -L "$compatibility/$library" ]]; then
                    ln -s "../arm-linux-gnueabihf/$library" "$compatibility/$library"
                fi
            done
        fi
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends initramfs-tools
    update-initramfs -c -k all
fi

printf 'INITRAMFS=%s\n' "$initramfs" > /etc/sprout.conf
sprout update
test -s /boot/boot.scr
