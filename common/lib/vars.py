#!/usr/bin/env python3

import os
import sys
import re
from datetime import datetime, timezone
from lib.kconfiglib import kconfiglib

# Retain portable values for re-expansion in each execution environment.
_config_templates = {}
_reference = re.compile(r"\$\(([A-Za-z_][A-Za-z0-9_]*)\)")


def expand_config_vars(environment, templates=None):
    """Resolve $(NAME) references without shell evaluation or modifying inputs."""
    templates = _config_templates if templates is None else templates
    resolved = {}

    def resolve(name, stack=()):
        if name in resolved:
            return resolved[name]
        if name in stack:
            raise ValueError("Configuration variable cycle: " + " -> ".join(stack + (name,)))
        if name not in templates and name not in environment:
            raise ValueError(f"Undefined configuration variable {name} referenced by {stack[-1]}")
        value = templates[name] if name in templates else environment[name]
        value = _reference.sub(lambda match: resolve(match[1], stack + (name,)), value)
        resolved[name] = value
        return value

    return {name: resolve(name) for name in templates}

def kconfig_export_vars(kconf):
    ''' Exports Kconfig options to the environment '''
    if kconf.eval_string('DS_ARCH_AARCH64') != 0:
        DS_TARGET_ARCH='arm64'
        DS_QEMU_STATIC='qemu-aarch64-static'
    elif kconf.eval_string('DS_ARCH_ARMHF') != 0:
        DS_TARGET_ARCH='armhf'
        DS_QEMU_STATIC='qemu-arm-static'
    elif kconf.eval_string('DS_ARCH_ARMEL') != 0:
        DS_TARGET_ARCH='armel'
        DS_QEMU_STATIC='qemu-armeb-static'
    else:
        print("Unsupported arch!")
        sys.exit(1)

    if kconf.eval_string('DS_DISTRO_DEBIAN_11') != 0:
        DS_DISTRO='debian'
        DS_RELEASE='bullseye'
        DS_RELEASE_NUM='11'
    elif kconf.eval_string('DS_DISTRO_DEBIAN_12') != 0:
        DS_DISTRO='debian'
        DS_RELEASE='bookworm'
        DS_RELEASE_NUM='12'
    elif kconf.eval_string('DS_DISTRO_DEBIAN_13') != 0:
        DS_DISTRO='debian'
        DS_RELEASE='trixie'
        DS_RELEASE_NUM='13'
    elif kconf.eval_string('DS_DISTRO_UBUNTU_22_04') != 0:
        DS_DISTRO='ubuntu'
        DS_RELEASE='jammy'
        DS_RELEASE_NUM='22.04'
    elif kconf.eval_string('DS_DISTRO_UBUNTU_24_04') != 0:
        DS_DISTRO='ubuntu'
        DS_RELEASE='noble'
        DS_RELEASE_NUM='24.04'
    elif kconf.eval_string('DS_DISTRO_UBUNTU_26_04') != 0:
        DS_DISTRO='ubuntu'
        DS_RELEASE='resolute'
        DS_RELEASE_NUM='26.04'
    else:
        print("Unsupported Distro!")
        sys.exit(1)

    DS_HOST_ROOT_PATH = os.path.dirname(os.path.abspath("__file__"))
    DS_DL = os.path.dirname(DS_HOST_ROOT_PATH + "/dl/")
    DS_WORK = os.path.dirname(DS_HOST_ROOT_PATH + "/work/")
    DS_CACHE = os.path.dirname(DS_HOST_ROOT_PATH + "/cache/")
    DS_BUILD_DATE = datetime.now(timezone.utc).strftime("%Y%m%d")
    defconfig = os.path.basename(kconf.syms["DS_DEFCONFIG"].str_value)
    platform = defconfig.split("_", 1)[0] if defconfig else "rootfs"
    name_suffix = kconf.syms["DS_OUTPUT_NAME_CUSTOM"].str_value
    if name_suffix:
        platform = f"{platform}-{name_suffix}"
    pkgvariant = defconfig[:-10] if defconfig.endswith("_defconfig") else defconfig
    pkgvariant = pkgvariant.rsplit("_", 1)[-1] if pkgvariant else "image"
    DS_OUTPUT_BASENAME = f"{platform}-{DS_DISTRO}-{DS_RELEASE_NUM}-{DS_RELEASE}-{pkgvariant}-{DS_BUILD_DATE}"

    # Set common env variables
    os.environ["DS_WORK"] = DS_WORK
    os.environ["DS_DL"] = DS_DL
    os.environ["DS_CACHE"] = DS_CACHE
    os.environ["DS_HOST_ROOT_PATH"] = DS_HOST_ROOT_PATH
    os.environ["DS_DISTRO"] = DS_DISTRO
    os.environ["DS_RELEASE"] = DS_RELEASE
    os.environ["DS_RELEASE_NUM"] = DS_RELEASE_NUM
    os.environ["DS_TARGET_ARCH"] = DS_TARGET_ARCH
    os.environ["DS_QEMU_STATIC"] = DS_QEMU_STATIC
    os.environ["DS_BUILD_DATE"] = DS_BUILD_DATE
    os.environ["DS_OUTPUT_BASENAME"] = DS_OUTPUT_BASENAME
    # DS_OVERLAY and DS_OVERLAY_PKG_DEBIAN are set per task at runtime.

    # Save originals before resolving: VM paths differ from host paths.
    _config_templates.clear()
    for key, value in kconf.syms.items():
        # Skip the preset MODULES symbol which does not apply here
        if key == 'MODULES':
            continue
        _config_templates[f'CONFIG_{key}'] = value.str_value
    os.environ.update(expand_config_vars(os.environ))
