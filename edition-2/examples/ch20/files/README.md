# Read bytes and create a new file

Run from Edition 2 with `compiler` set to the absolute path of a built native
compiler. The two operations share a disposable client. The read loop uses a
nonempty buffer: a short read isn't EOF. Truncate before printing so an old
suffix never leaks into output. For the write, check both progress and status:
resending the whole input after a partial failure duplicates its prefix.

```sh
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/client"
cp examples/ch20/files/files.ly "$work/client/"
cat > "$work/client/main.ly" <<'LY'
func show() -> Status {
    let input = open_file("input")?
    var bytes: [u8] = []
    do {
        bytes.resize(2u64)
        let count = input.read(bytes)?
    } while count != 0 {
        bytes.truncate(count)
        print(bytes)
    }
    return input.close()
}

func save() -> Status {
    let output = create_file("output")?
    let bytes: [u8] = [65, 0, 255]
    let progress = output.write_all(bytes)
    if !progress.status.is_ok() {
        return copy progress.status
    }
    assert(progress.written == len(bytes))
    return output.close()
}

func main() {
    let read_status = show()
    assert(read_status.is_ok())
    let write_status = save()
    assert(write_status.is_ok())
}
LY
"$compiler" "$work/client" --c-source examples/ch20/files/adapter.c -o "$work/demo"
printf 'A\000\377' > "$work/input"
(cd "$work" && ./demo > observed)
cmp "$work/input" "$work/observed"
cmp "$work/input" "$work/output"
echo 'PASS binary read and exclusive write'
```

`create_file` requests mode 0600 subject to umask and refuses existing paths.
The grader `posix_files.py` also checks existing contents after refusal. The
owner clears its descriptor before close, even if close fails. A last-holder
finalizer is a fallback, not evidence that a write reached durable storage.
