#!/bin/sh
# Build with an explicitly selected, already-built bootstrap. Never rebuild it.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${LYRIC_BOOTSTRAP:?Set LYRIC_BOOTSTRAP to the approved Lyric.dll absolute path}"
DOTNET=${DOTNET:-dotnet}
CC=${CC:-cc}
OPT=${OPT:-0}
case "$OPT" in
    0|2) ;;
    *) echo 'OPT must be 0 or 2' >&2; exit 2 ;;
esac
BOOT_DIR=$(CDPATH= cd -- "$(dirname -- "$LYRIC_BOOTSTRAP")" && pwd)
OUT="$ROOT/build/O$OPT"
mkdir -p "$OUT"
"$DOTNET" "$LYRIC_BOOTSTRAP" --emit-c --fast --header-out "$OUT/lyric_native.h" \
    "$ROOT/src/main.ly" > "$OUT/compiler.c"
# Rename only the generated entry: native.c captures argv and returns its status.
"$CC" -std=c11 "-O$OPT" -Dmain=lyric_entry -c "$OUT/compiler.c" -o "$OUT/compiler.o"
"$CC" -std=c11 "-O$OPT" -Wall -Wextra -Werror -c "$ROOT/src/native.c" -o "$OUT/native.o"
"$CC" -std=c11 "-O$OPT" -I "$OUT" "$OUT/compiler.o" "$OUT/native.o" \
    "$BOOT_DIR/stdlib/native/files.c" "$BOOT_DIR/stdlib/native/directories.c" -lm -o "$OUT/lyric"
# Deploy only the library slice understood by this compiler.
mkdir -p "$OUT/stdlib"
cp "$BOOT_DIR/stdlib/errors.ly" "$OUT/stdlib/errors.ly"
# Disposable model observers may contain only the compiler sources.
if [ -d "$ROOT/stdlib" ]; then
    cp -R "$ROOT/stdlib/." "$OUT/stdlib/"
    python3 "$ROOT/tools/deploy_ryu.py" "$OUT/stdlib/ryu"
fi
printf '%s\n' "$OUT/lyric"
