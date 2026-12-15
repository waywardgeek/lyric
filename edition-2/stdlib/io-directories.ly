package std.io

extern "C" opaque NativeDirectory
struct NativeEntry {
    length: u64
    kind: i32
}
extern "C" func directory_open(path: [u8]) -> ptr<NativeDirectory>
extern "C" func directory_error(state: ptr<NativeDirectory>) -> i32
extern "C" func directory_next(state: ptr<NativeDirectory>) -> NativeEntry
extern "C" func directory_copy(state: ptr<NativeDirectory>, bytes: ref [u8]) -> i32
extern "C" func directory_close(state: ptr<NativeDirectory>) -> i32

pub struct DirectoryEntry {
    pub name: [u8]
    pub is_directory: bool
    pub is_symlink: bool
}
pub enum DirectoryStep {
    Entry(entry: DirectoryEntry)
    End
}

func directory_failure(reason: i32) -> Status {
    if reason == 1 {
        return Status.error(StatusCode.InvalidArgument, "Invalid directory path")
    }
    if reason == 2 {
        return Status.error(StatusCode.NotFound, "Directory or entry not found")
    }
    if reason == 3 {
        return Status.error(StatusCode.PermissionDenied, "Directory access denied")
    }
    if reason == 4 {
        return Status.error(StatusCode.ResourceExhausted, "Directory resources exhausted")
    }
    return Status.error(StatusCode.Unknown, "Directory operation failed")
}

// Consumes the state even if closing its stream fails.
ffi func release_directory(state: ptr<NativeDirectory>) -> Status {
    let reason = directory_close(state)
    if reason != 0 {
        return directory_failure(reason)
    }
}

pub value class Directory {
    private state: ptr<NativeDirectory>

    // Take the single close obligation. Aliases share this slot.
    func Directory(self, state: ptr<NativeDirectory>) {
        self.state = state
    }

    pub ffi func next(self) -> Result<DirectoryStep> {
        let state = self.state
        if state == null {
            return Status.error(StatusCode.FailedPrecondition, "Directory is closed")
        }
        let data = directory_next(state)
        if data.kind == 0 {
            let reason = directory_error(state)
            if reason != 0 {
                return directory_failure(reason)
            }
            return Result<DirectoryStep>.Ok(DirectoryStep.End)
        }
        // No further read may intervene before copying libc's temporary name.
        var name: [u8] = []
        name.resize(data.length)
        if directory_copy(state, ref name) == 0 {
            return Status.error(StatusCode.Internal, "Directory name changed")
        }
        let entry = DirectoryEntry {
            name: name,
            is_directory: data.kind == 2,
            is_symlink: data.kind == 3
        }
        return Result<DirectoryStep>.Ok(DirectoryStep.Entry(entry))
    }

    pub func close(self) -> Status {
        let state = self.state
        if state != null {
            self.state = null
            return release_directory(state)
        }
    }

    final func finish(self) {
        let state = self.state
        if state != null {
            self.state = null
            let _ = release_directory(state)
        }
    }
}

pub ffi func open_directory(const path: [u8]) -> Result<Directory> {
    let state = directory_open(path)
    if state == null {
        return directory_failure(4)
    }
    let reason = directory_error(state)
    if reason != 0 {
        let _ = release_directory(state)
        return directory_failure(reason)
    }
    return Result<Directory>.Ok(Directory(state))
}
