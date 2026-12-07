#!/bin/bash -e

DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends sprout

if [[ "$CONFIG_DS_SPROUT_EFI_DTBS" == y ]]; then
    # genimage will seed the separately staged ESP.
    test -x /usr/bin/sprout
    test -s /etc/sprout/efi.conf
    exit
fi
sprout update --require-entries
if [[ "$CONFIG_DS_SPROUT_EMBEDDED_SCRIPT" == y ]]; then
    fit=/boot/sprout/active.itb
    test -f /boot/boot.scr
    test -n "$(fdtget /boot/boot.scr /configurations/boot script)"
    test -n "$(fdtget "$fit" /configurations/boot script)"
    while read -r configuration; do
        [[ "$configuration" == conf-* ]] || continue
        kernel=$(fdtget "$fit" "/configurations/$configuration" kernel)
        test "$(fdtget "$fit" "/images/$kernel" os)" = efi
    done < <(fdtget -l "$fit" /configurations)
fi
