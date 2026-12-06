#!/bin/bash -e

GENIMAGE="genimage"
OUTPUT="$DS_WORK/output"

if [[ "$CONFIG_DS_OUTPUT_GENIMAGE_PATH" = /* ]]; then
	export GENIMAGE_CONFIG="$CONFIG_DS_OUTPUT_GENIMAGE_PATH"
else
	export GENIMAGE_CONFIG="/src/$CONFIG_DS_OUTPUT_GENIMAGE_PATH"
fi
export GENIMAGE_INPUTPATH="$OUTPUT"
export GENIMAGE_OUTPUTPATH="$OUTPUT"
export GENIMAGE_TMPPATH="$DS_WORK/genimage-tmp/"

if [[ "$CONFIG_DS_OUTPUT_GENIMAGE_GRUB_ARM" == y && -z "$CONFIG_DS_OUTPUT_GENIMAGE_ESP_SOURCE" ]]; then
    echo "Set the EFI source directory for the ARM EFI launcher and shim" >&2
    exit 1
fi

if [[ -n "$CONFIG_DS_OUTPUT_GENIMAGE_ESP_SOURCE" ]]; then
    esp_source="$CONFIG_DS_OUTPUT_GENIMAGE_ESP_SOURCE"
    if [[ "$esp_source" != /* ]]; then
        esp_source="/src/$esp_source"
    fi
    test -d "$esp_source/EFI"
    if [[ "$CONFIG_DS_OUTPUT_GENIMAGE_GRUB_ARM" == y ]]; then
        staged_esp=$(mktemp -d)
        trap 'rm -rf "$staged_esp"' EXIT
        cp -a "$esp_source/EFI" "$staged_esp/"
        "$DS_TASK_PATH/grub/prepare.sh" "$OUTPUT/${CONFIG_DS_OUTPUT_ROOTFS_EXT_LABEL}.ext4" "$staged_esp"
        esp_source=$staged_esp
    fi
    esp="$OUTPUT/esp.vfat"
    rm -f "$esp"
    truncate -s 64M "$esp"
    # GPT supplies the partition table. Format the ESP as a plain FAT32 volume.
    mkfs.fat -F 32 --mbr=n -n TS-EFI "$esp"
    mcopy -s -i "$esp" "$esp_source"/EFI ::/
fi

# Build final filename
FILENAME="${DS_OUTPUT_BASENAME}.dd"

$GENIMAGE

# The genimage script needs to normalize on disk.img as the output. If that file
# does not exist, then throw an error
if [ ! -f "${OUTPUT}/disk.img" ]; then
	echo -e "\nDisk image file '${OUTPUT}/disk.img' does not exist (or is not a regular file). Ensure the genimage configuration file used outputs to the name 'disk.img'!\n"
	exit 1
fi


(
cd "${OUTPUT}"

# Move the disk.img file to the correct filename
mv disk.img "${FILENAME}"

# Compress tarball
if [[ "$CONFIG_DS_OUTPUT_GENIMAGE_NONE" == 'y' ]]; then
	true;
elif [[ "$CONFIG_DS_OUTPUT_GENIMAGE_XZ" == 'y' ]]; then
	xz -2 -T0 "${FILENAME}"
	EXT=".xz"
elif [[ "$CONFIG_DS_OUTPUT_GENIMAGE_BZIP2" == 'y' ]]; then
	bzip2 "${FILENAME}"
	EXT=".bz2"
else
        echo "Invalid compression!"
        exit 1
fi

# Create md5sum of the tarball
md5sum "${FILENAME}${EXT}" > "${FILENAME}${EXT}.md5"

printf '%s\n' "${FILENAME}${EXT}" > ".rootfs-dd-link-target"
printf '%s\n' "${FILENAME}${EXT}.md5" > ".rootfs-dd-md5-link-target"
)
