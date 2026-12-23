#!/bin/sh
# Build with an explicitly selected, already-built bootstrap. Never rebuild it.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
: "${LYRIC_BOOTSTRAP:?Set LYRIC_BOOTSTRAP to a native lyric executable or a generated pair directory}"
CC=${CC:-cc}
OPT=${OPT:-0}
case "$OPT" in
    0|2) ;;
    *) echo 'OPT must be 0 or 2' >&2; exit 2 ;;
esac
case "$LYRIC_BOOTSTRAP" in
    /*) BOOT=$LYRIC_BOOTSTRAP ;;
    *) BOOT=$PWD/$LYRIC_BOOTSTRAP ;;
esac
OUT=${1:-"$ROOT/build/O$OPT"}
mkdir -p "$OUT"
D=$(mktemp -d "$OUT/.build.XXXXXXXX")
trap 'rm -rf "$D"' EXIT

# Make reports progress on stderr. Direct callers still get just the path.
stage() {
    if [ "${LYRIC_PROGRESS:-}" = 1 ]; then
        echo "$1" >&2
        shift
        /usr/bin/time -p "$@"
    else
        shift
        "$@"
    fi
}

if [ -d "$BOOT" ]; then
    cp "$BOOT/compiler.c" "$BOOT/lyric_native.h" "$D/"
elif [ -f "$BOOT" ] && [ -x "$BOOT" ]; then
    stage "Generating C and native header" "$BOOT" --emit-c --header-out "$D/lyric_native.h" "$ROOT/src/main.ly" > "$D/compiler.c"
else
    echo "Not a native compiler or pair directory: $BOOT" >&2
    exit 2
fi
if [ ! -s "$D/compiler.c" ] || [ ! -s "$D/lyric_native.h" ]; then
    echo 'Empty bootstrap C or header' >&2
    exit 2
fi

# Source-only model observers omit the library and use a deployed compiler.
if [ -d "$ROOT/stdlib" ]; then
    cp -R "$ROOT/stdlib" "$D/stdlib"
    cp "$ROOT/third_party/minicoro/minicoro.h" "$D/stdlib/native/"
    python3 "$ROOT/tools/deploy_ryu.py" "$D/stdlib/ryu"
elif [ -f "$BOOT" ]; then
    cp -R "$(dirname -- "$BOOT")/stdlib" "$D/stdlib"
else
    echo 'Building from generated C requires the checkout library' >&2
    exit 2
fi

# Rename only the generated entry: native.c captures argv and returns its status.
NATIVE="$D/stdlib/native"
stage "Compiling generated C (-O$OPT)" "$CC" -std=c11 "-O$OPT" -Dmain=lyric_entry -c "$D/compiler.c" -o "$D/compiler.o"
"$CC" -std=c11 "-O$OPT" -Wall -Wextra -Werror -c "$ROOT/src/native.c" -o "$D/native.o"
stage "Linking compiler" "$CC" -std=c11 "-O$OPT" -I "$D" "$D/compiler.o" "$D/native.o" \
    "$NATIVE/files.c" "$NATIVE/directories.c" "$NATIVE/write.c" -lm -o "$D/lyric"

# Publish only after successful emission, deployment and linking. Don't merge stale modules.
if [ -d "$OUT/stdlib" ]; then
    mv "$OUT/stdlib" "$D/previous"
fi
mv "$D/stdlib" "$D/compiler.c" "$D/lyric_native.h" "$D/lyric" "$OUT/"
printf '%s\n' "$OUT/lyric"
