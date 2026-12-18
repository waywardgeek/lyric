package std.io

// Native results carry an immediate error category, never a borrowed errno.
struct NativeOpen {
    descriptor: i32
    error: i32
}
struct NativeRead {
    count: u64
    error: i32
}
struct NativeWrite {
    count: u64
    error: i32
}
extern "C" func lyric_file_open(path: [u8], create: i32) -> NativeOpen
extern "C" func lyric_file_read(fd: i32, bytes: ref [u8]) -> NativeRead
extern "C" func lyric_file_write(fd: i32, bytes: [u8], offset: u64) -> NativeWrite
extern "C" func lyric_file_close(fd: i32) -> i32

func file_error(reason: i32) -> Status {
    if reason == 1 {
        return Status.error(StatusCode.InvalidArgument, "Invalid file request")
    }
    if reason == 2 {
        return Status.error(StatusCode.NotFound, "Path not found")
    }
    if reason == 3 {
        return Status.error(StatusCode.AlreadyExists, "File already exists")
    }
    if reason == 4 {
        return Status.error(StatusCode.PermissionDenied, "File access denied")
    }
    if reason == 5 {
        return Status.error(StatusCode.Unavailable, "Interrupted or would block")
    }
    if reason == 6 {
        return Status.error(StatusCode.ResourceExhausted, "File resources exhausted")
    }
    if reason == 7 {
        return Status.error(StatusCode.FailedPrecondition, "File or pipe closed")
    }
    return Status.error(StatusCode.Unknown, "File operation failed")
}

// A failure doesn't undo a prefix already accepted by the destination.
pub struct WriteProgress {
    pub written: u64
    pub status: Status
}

ffi func write_all_descriptor(fd: i32, const bytes: [u8]) -> WriteProgress {
    var sent = 0u64
    while sent < len(bytes) {
        let step = lyric_file_write(fd, bytes, sent)
        if step.error != 0 {
            return WriteProgress { written: sent, status: file_error(step.error) }
        }
        if step.count == 0 {
            let stalled = Status.error(StatusCode.Unavailable, "No write progress")
            return WriteProgress { written: sent, status: stalled }
        }
        if step.count > len(bytes) - sent {
            let invalid = Status.error(StatusCode.Internal, "Impossible write count")
            return WriteProgress { written: sent, status: invalid }
        }
        sent += step.count
    }
    return WriteProgress { written: sent, status: Status.ok() }
}

// Only the descriptor crosses this boundary, never a finalizing receiver.
ffi func close_descriptor(fd: i32) -> Status {
    let reason = lyric_file_close(fd)
    if reason != 0 {
        return file_error(reason)
    }
}

// All aliases share one close obligation. A negative slot means discharged.
pub value class File {
    private descriptor: i32

    func File(self, fd: i32) {
        self.descriptor = fd
    }

    pub ffi func read(self, var bytes: [u8]) -> Result<u64> {
        if self.descriptor < 0 {
            return file_error(7)
        }
        let step = lyric_file_read(self.descriptor, ref bytes)
        if step.error != 0 {
            return file_error(step.error)
        }
        return Result<u64>.Ok(step.count)
    }

    pub ffi func write_once(self, const bytes: [u8]) -> Result<u64> {
        if self.descriptor < 0 {
            return file_error(7)
        }
        let step = lyric_file_write(self.descriptor, bytes, 0u64)
        if step.error != 0 {
            return file_error(step.error)
        }
        return Result<u64>.Ok(step.count)
    }

    pub func write_all(self, const bytes: [u8]) -> WriteProgress {
        if self.descriptor < 0 {
            return WriteProgress { written: 0u64, status: file_error(7) }
        }
        return write_all_descriptor(self.descriptor, bytes)
    }

    pub func close(self) -> Status {
        let fd = self.descriptor
        if fd >= 0 {
            // Never retry: even after an error this number may have been reused.
            self.descriptor = -1
            return close_descriptor(fd)
        }
    }

    final func finish(self) {
        let fd = self.descriptor
        if fd >= 0 {
            self.descriptor = -1
            let _ = close_descriptor(fd)
        }
    }
}

ffi func acquire_file(const path: [u8], create: i32) -> Result<File> {
    let opened = lyric_file_open(path, create)
    if opened.error != 0 {
        return file_error(opened.error)
    }
    return Result<File>.Ok(File(opened.descriptor))
}

pub func open_file(const path: [u8]) -> Result<File> {
    return acquire_file(path, 0)
}

pub func create_file(const path: [u8]) -> Result<File> {
    return acquire_file(path, 1)
}
