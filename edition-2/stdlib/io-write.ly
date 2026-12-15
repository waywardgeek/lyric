package std.io

// The adapter returns a byte count or a negative, platform-independent reason.
extern "C" func descriptor_write(fd: i32, bytes: const ref [u8]) -> i64

// Borrow both descriptor and bytes. A short write is successful progress.
pub ffi func write_once(fd: i32, const bytes: [u8]) -> Result<u64> {
    let count = descriptor_write(fd, const ref bytes)
    if count >= 0 {
        return Result<u64>.Ok(count as u64)
    }
    if count == -1 {
        return Status.error(StatusCode.InvalidArgument, "Invalid write descriptor or count")
    }
    if count == -2 {
        return Status.error(StatusCode.Unavailable, "Write interrupted or would block")
    }
    if count == -3 {
        return Status.error(StatusCode.FailedPrecondition, "Pipe has no reader")
    }
    return Status.error(StatusCode.Unknown, "Write failed")
}
