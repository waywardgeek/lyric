# Rehearse a local compiler distribution

Use a trusted macOS arm64 build and its corresponding source checkout. The
relocation grader executes the compiler from the archive. Neither grader
establishes who published an archive. Never use this as a sandbox for downloads.

From the source root, set `INSTALL` to the absolute directory containing an
already built `lyric` and its deployed `stdlib`. Use Bash, Python 3, macOS tar
and the host C toolchain. The following leaves the archive and staging tree
in a fresh directory under `build`; it does not install or publish anything.

```bash
set -euo pipefail
work=$(mktemp -d "$PWD/build/distribution.XXXXXXXX")
bash tools/package.sh "$INSTALL" "$PWD" "$work/package"
archive="$work/package/local.tar.gz"
python3 graders/distribution/attribution.py "$archive" "$PWD"
python3 graders/distribution/relocation.py "$archive"
```

Stage only the executable and its adjacent deployed library under `lyric/`.
The checkout library alone lacks material added during the build, including
minicoro and Ryu. Copying the whole build directory would ship intermediates.
Preserve the project license and the minicoro, Ryu and Unicode records at their
source-relative paths. Archive the new tree, not a previously populated output.

Expect seven notice files matching the checkout, each present once. The grader
owns its own list so a missing copy instruction cannot erase the requirement.
The compiler can still work if the archive has lost its attribution.

The second grader extracts outside the checkout into a path containing spaces.
The nested spawn example must print main, first, second and third on separate
lines, even though main finishes before the third job is queued. Keep the same
valid source for the next build. Remove the old executable and withhold only
the extracted library. Expect exit 1, the missing-library diagnostic LYC007
and no new executable. Otherwise a stale output or an unrelated failure could
mislead us. This is not a fresh-machine test or a compiler self-build.
