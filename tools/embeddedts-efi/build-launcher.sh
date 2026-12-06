#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 4 && $# != 5 ]]; then
    echo "Usage: $0 BUILT_SHIM_DIR LIBFDT_SOURCE DTB_FIT OUTPUT_EFI [arm|aarch64]" >&2
    exit 2
fi
shim=$(realpath "$1")
libfdt=$(realpath "$2")
fit=$(realpath "$3")
output=$4
source=$(dirname "$(realpath "$0")")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
arch=${5:-arm}
case "$arch" in
    arm) default_cross=arm-linux-gnueabi-; platform_flags=(-marm); shim_name=shimarm.efi; pe_flags=(-O binary) ;;
    aarch64) default_cross=aarch64-linux-gnu-; platform_flags=(-mgeneral-regs-only -mstrict-align); shim_name=shimaa64.efi; pe_flags=(-O pei-aarch64-little --subsystem=10) ;;
    *) echo "Unknown EFI architecture: $arch" >&2; exit 2 ;;
esac
cross=${CROSS_COMPILE:-$default_cross}
cc=${cross}gcc
cflags=(-Os "${platform_flags[@]}" -fpic -fshort-wchar -ffreestanding -fno-stack-protector -fno-strict-aliasing)
if [[ ${SPROUT_LOCAL_DTBS:-0} == 1 ]]; then
    cflags+=(-DSPROUT_LOCAL_DTBS)
fi

python3 - "$fit" "$work/dtb_digest.h" "$shim_name" <<'PY'
from hashlib import sha256
from pathlib import Path
import sys
import re

fit_name = Path(sys.argv[1]).name
if not re.fullmatch(r"[A-Za-z0-9_.-]+\.itb", fit_name):
    raise SystemExit("The FIT filename must be a simple .itb filename")

digest = sha256(Path(sys.argv[1]).read_bytes()).digest()
values = ", ".join(f"0x{byte:02x}" for byte in digest)
Path(sys.argv[2]).write_text(
    f'#define FACTORY_FIT L"\\\\EFI\\\\embeddedts\\\\{fit_name}"\n'
    f'#define DEBIAN_SHIM L"\\\\EFI\\\\debian\\\\{sys.argv[3]}"\n'
    f"static const unsigned char expected_digest[] = {{{values}}};\n"
)
PY

"$cc" "${cflags[@]}" -D__builtin_ms_va_list=__builtin_va_list \
    -I"$shim/gnu-efi/inc" -I"$shim/gnu-efi/inc/$arch" -I"$libfdt" -I"$work" \
    -c "$source/dtboot.c" -o "$work/dtboot.o"
"$cc" "${cflags[@]}" -c "$source/memory.c" -o "$work/memory.o"
for name in fdt fdt_ro fdt_rw fdt_wip; do
    "$cc" "${cflags[@]}" -I"$libfdt" -c "$libfdt/$name.c" -o "$work/$name.o"
done
"${cross}ld" -nostdlib -znocombreloc --hash-style=sysv -T "$shim/elf_${arch}_efi.lds" \
    -shared -Bsymbolic --defsym=EFI_SUBSYSTEM=0xa --no-undefined \
    "$shim/gnu-efi/$arch/gnuefi/crt0-efi-${arch}.o" "$work/dtboot.o" "$work/memory.o" "$work"/fdt*.o \
    "$shim/gnu-efi/$arch/lib/libefi.a" "$shim/gnu-efi/$arch/gnuefi/libgnuefi.a" \
    --start-group "$shim/Cryptlib/OpenSSL/libopenssl.a" "$shim/lib/lib.a" \
    "$("$cc" -print-libgcc-file-name)" --end-group -o "$work/dtboot.so"
"${cross}objcopy" -D -j .text -j .sdata -j .data -j .data.ident -j .dynamic -j .rodata -j .dyn -j .dynstr -j .dynsym \
    -j '.rel*' -j .reloc -j .eh_frame --file-alignment 0x1000 "${pe_flags[@]}" "$work/dtboot.so" "$output"
"$shim/post-process-pe" "$output"
