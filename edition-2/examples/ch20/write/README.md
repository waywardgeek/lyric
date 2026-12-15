# One borrowed descriptor, one attempt

From Edition 2, set `compiler` to the absolute native compiler path. This POSIX
example checks a bad descriptor, then writes to standard output. Capture it as
bytes: neither NUL nor 0xff is a text delimiter.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
example=examples/ch20/write
"$compiler" "$example" --c-source "$example/adapter.c" -o "$work/demo"
"$work/demo" > "$work/observed"
printf 'A\000\377' > "$work/expected"
cmp "$work/expected" "$work/observed"
echo 'PASS binary write'
```

`write_once` never closes the descriptor or retries. Success can be short.
`python3 graders/ch20/posix_write.py "$PWD" "$compiler"` also checks partial
progress, would-block and broken pipe. The runtime ignores SIGPIPE so the
adapter can report EPIPE. For accumulated progress see [files](../files/README.md).
