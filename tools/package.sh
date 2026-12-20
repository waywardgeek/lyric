#!/bin/bash
set -euo pipefail
# Trusted inputs: a deployed installation and its corresponding source checkout.
install=$1
source_root=$2
out=$3
mkdir "$out"
package="$out/lyric"
mkdir "$package"
test -x "$install/lyric"
test -d "$install/stdlib"
test -z "$(find "$install/lyric" "$install/stdlib" -type l -print)"
cp -R "$install/lyric" "$install/stdlib" "$package/"
cp "$source_root/LICENSE" "$package/"
for file in third_party/minicoro/{README.md,LICENSE} third_party/ryu/{LICENSE,LICENSE-APACHE,PROVENANCE.md} unicode/LICENSE.txt; do
    mkdir -p "$package/$(dirname "$file")"
    cp "$source_root/$file" "$package/$file"
done
COPYFILE_DISABLE=1 /usr/bin/tar -czf "$out/local.tar.gz" -C "$out" lyric
