#define _POSIX_C_SOURCE 200809L
#include "lyric_native.h"
#include <errno.h>
#include <limits.h>
#include <unistd.h>

int64_t descriptor_write(int32_t fd, const uint8_t *bytes, uint64_t length) {
    if (fd < INT_MIN || fd > INT_MAX || length > SSIZE_MAX || length > INT64_MAX) {
        return -1;
    }
    // Even for an empty request, pass a valid address and let POSIX check fd.
    const uint8_t empty = 0;
    ssize_t n = write((int)fd, length ? bytes : &empty, (size_t)length);
    if (n >= 0) {
        return (int64_t)n;
    }
    int reason = errno;
    if (reason == EBADF || reason == EINVAL) {
        return -1;
    }
    if (reason == EAGAIN || reason == EWOULDBLOCK || reason == EINTR) {
        return -2;
    }
    return reason == EPIPE ? -3 : -4;
}
