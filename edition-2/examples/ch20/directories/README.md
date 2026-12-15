# Walk a temporary tree

Run from Edition 2 on a POSIX host with Python 3 and a C compiler.
This walkthrough builds a local executable and creates a disposable directory
with one nested file and a symlink. It needs no credentials, network access, or
installation. It does not modify existing files outside its temporary directory.
The directory example reports errors as text, so the final output comparison is
part of the walkthrough rather than an optional check of an exit code.

Set `compiler` to the absolute path of the Edition 2 native executable.

```sh
set -eu
root=$(pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/tree/sub"
printf 'hello\n' > "$work/tree/plain"
printf 'nested\n' > "$work/tree/sub/child"
ln -s sub "$work/tree/link"
"$compiler" \
  "$root/examples/ch20/directories" \
  --c-source "$root/examples/ch20/directories/adapter.c" \
  -o "$work/walk"
(cd "$work" && ./walk) > "$work/observed"
python3 - "$work/observed" <<'PY'
from pathlib import Path
import sys
actual = sorted(Path(sys.argv[1]).read_bytes().splitlines())
expected = sorted([b'tree/plain', b'tree/sub', b'tree/sub/child', b'tree/link'])
assert actual == expected, actual
print('PASS directory traversal')
PY
```

Observe that `tree/sub/child` appears once and `tree/link/child` does not appear.
The order is intentionally unspecified. The symlink itself is an entry; it is
not traversed. This controlled example does not demonstrate safety against
concurrent hostile replacement of paths.


`Directory.next` copies the current name before the native stream advances.
The entry owns bytes after close. The walk prints paths separated by newlines;
that demonstration format is ambiguous for names containing newlines. A depth
limit bounds open streams, not total work. `directories.py` observes descriptors
0–255. `directory_errors.py` separately injects one read failure, not a close
failure or a real disk fault.
