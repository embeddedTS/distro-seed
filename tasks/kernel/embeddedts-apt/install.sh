#!/bin/bash -e

package=$CONFIG_DS_KERNEL_DEBIAN_PACKAGE_NAME
if [[ ! "$package" =~ ^linux-image-[a-z0-9.+-]+$ ]]; then
    echo "Set CONFIG_DS_KERNEL_DEBIAN_PACKAGE_NAME to an embeddedTS kernel package" >&2
    exit 1
fi
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$package"
