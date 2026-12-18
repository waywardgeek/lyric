# Read bytes and create a new file

Run from Edition 2 with `compiler` set to the absolute path of a built native
compiler. Build the two `std.io` clients separately. The read loop uses a
nonempty buffer: a short read isn't EOF. Truncate before printing so an old
suffix never leaks into output. For the write, check both progress and status:
resending the whole input after a partial failure duplicates its prefix.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
"$compiler" examples/ch20/files/read.ly -o "$work/read"
"$compiler" examples/ch20/files/write.ly -o "$work/write"
printf 'A\000\377' > "$work/input"
(cd "$work" && ./read > observed && ./write)
cmp "$work/input" "$work/observed"
cmp "$work/input" "$work/output"
echo 'PASS binary read and exclusive write'
```

`create_file` requests mode 0600 subject to umask and refuses existing paths.
The grader `posix_files.py` also checks existing contents after refusal. The
owner clears its descriptor before close, even if close fails. A last-holder
finalizer is a fallback, not evidence that a write reached durable storage.
