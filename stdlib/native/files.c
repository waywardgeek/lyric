#define _POSIX_C_SOURCE 200809L
#include "lyric_native.h"
#include <errno.h>
#include <limits.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// All POSIX descriptors must fit our fixed-width interface and vice versa.
_Static_assert(INT_MAX == INT32_MAX && INT_MIN == INT32_MIN, "Expected 32-bit int");

// Shared with file_error. In particular, don't leak system errno values into Lyric.
static int32_t category(int reason) {
    switch (reason) {
        case EBADF:
        case EINVAL:
        case ENAMETOOLONG: return 1;
        case ENOENT: return 2;
        case EEXIST: return 3;
        case EACCES:
        case EPERM: return 4;
        case EINTR:
        case EAGAIN:
#if EWOULDBLOCK != EAGAIN
        case EWOULDBLOCK:
#endif
            return 5;
        case ENOSPC:
        case ENOMEM:
        case EMFILE:
        case ENFILE: return 6;
        case EPIPE: return 7;
        default: return 8;
    }
}

ly_native_std_2eio__NativeOpen lyric_file_open(const uint8_t *path, uint64_t length, int32_t create) {
    ly_native_std_2eio__NativeOpen result = {-1, 1};
    if (!length || length >= SIZE_MAX || memchr(path, 0, (size_t)length)) {
        return result;
    }
    char *name = malloc((size_t)length + 1);
    if (!name) {
        result.item1 = 6;
        return result;
    }
    memcpy(name, path, (size_t)length);
    name[length] = 0;
    // Never truncate or replace a preexisting file, even in a creation race.
    int flags = create ? O_WRONLY | O_CREAT | O_EXCL : O_RDONLY;
    int fd = open(name, flags, 0600);
    int reason = fd < 0 ? errno : 0;
    free(name);
    result.item0 = fd;
    result.item1 = fd < 0 ? category(reason) : 0;
    return result;
}

ly_native_std_2eio__NativeRead lyric_file_read(int32_t fd, uint8_t *bytes, uint64_t length) {
    ly_native_std_2eio__NativeRead result = {0, 1};
    if (length > SSIZE_MAX) {
        return result;
    }
    uint8_t empty;
    ssize_t n = read(fd, length ? bytes : &empty, (size_t)length);
    if (n < 0) {
        result.item1 = category(errno);
        return result;
    }
    result.item0 = (uint64_t)n;
    result.item1 = 0;
    return result;
}

ly_native_std_2eio__NativeWrite lyric_file_write(int32_t fd, const uint8_t *bytes,
                                            uint64_t length, uint64_t offset) {
    ly_native_std_2eio__NativeWrite result = {0, 1};
    if (offset > length || length > SIZE_MAX || length - offset > SSIZE_MAX) {
        return result;
    }
    // Even adding zero to a null pointer is undefined. Empty arrays need no data.
    const uint8_t empty = 0;
    const uint8_t *start = length == offset ? &empty : bytes + offset;
    ssize_t n = write(fd, start, (size_t)(length - offset));
    if (n < 0) {
        result.item1 = category(errno);
        return result;
    }
    result.item0 = (uint64_t)n;
    result.item1 = 0;
    return result;
}

int32_t lyric_file_close(int32_t fd) {
    if (close(fd) < 0) {
        return category(errno);
    }
    return 0;
}
