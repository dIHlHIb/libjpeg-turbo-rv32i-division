#!/bin/sh
# usage: check_source.sh DIR   (unpacked, unmodified libjpeg-turbo 3.2.2)
# Native test of the real jcdctmgr.c: original, mode 1 and mode 2 must produce
# the same coefficients for all 65536 table entries.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$1/src" && pwd)
CC=${CC:-cc}
tmp=$(mktemp -d)
mkdir "$tmp/src"
trap 'rm -f "$tmp"/src/* "$tmp"/*.h "$tmp"/original "$tmp"/mode*; rmdir "$tmp/src" "$tmp"' EXIT
cp "$src/jcdctmgr.c" "$src/jdct.h" "$src/jfdctint.c" "$tmp/src/"
(cd "$tmp" && patch -p1 -s < "$here/../libjpeg-turbo-3.2.2-rv32i.patch")
printf '#define JPEG_LIB_VERSION 80\n' > "$tmp/jconfig.h"
printf '#define HIDDEN\n#define INLINE inline\n#define NO_GETENV\n#define NO_PUTENV\n' > "$tmp/jconfigint.h"
build() { # name, include directory, flags
  name=$1; inc=$2; shift 2
  "$CC" -O2 -w -I "$inc" -I "$tmp" -I "$src" "$@" -o "$tmp/$name" "$here/check_source.c"
  "$tmp/$name"
}
a=$(build original "$src")
b=$(build mode1 "$tmp/src" -D__riscv -D__riscv_xlen=32 -DJPEG_RV32_SOFT_QUANT=1)
c=$(build mode2 "$tmp/src" -D__riscv -D__riscv_xlen=32 -DJPEG_RV32_SOFT_QUANT=2)
echo "original $a"; echo "mode 1   $b"; echo "mode 2   $c"
[ "$a" = "$b" ] && [ "$a" = "$c" ] || { echo "DIFFERENT"; exit 1; }
echo "Source check: 4194304 coefficients agree."
