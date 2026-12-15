#define _POSIX_C_SOURCE 200809L
#include "lyric_native.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

typedef ly_native_std_2eio__NativeDirectory State;
struct ly_native_std_2eio__NativeDirectory {
    DIR *stream;
    int error;
    const char *name; // Borrowed until the next read or close.
    size_t length;
};

// Keep even a failed open local to this request until Lyric reads its error.
State *directory_open(const uint8_t *path, uint64_t length) {
    State *state = calloc(1, sizeof *state);
    if (!state) {
        return NULL;
    }
    state->stream = NULL;
    if (length >= SIZE_MAX || (length && memchr(path, 0, length))) {
        state->error = EINVAL;
        return state;
    }
    char *text = malloc(length + 1);
    if (!text) {
        state->error = ENOMEM;
        return state;
    }
    if (length) {
        memcpy(text, path, length);
    }
    text[length] = 0;
    state->stream = opendir(text);
    if (!state->stream) {
        state->error = errno;
    }
    free(text);
    return state;
}

static int32_t category(int error) {
    switch (error) {
        case 0: return 0;
        case EINVAL: case ENOTDIR: case ENAMETOOLONG: return 1;
        case ENOENT: return 2;
        case EACCES: case EPERM: return 3;
        case ENOMEM: case EMFILE: case ENFILE: return 4;
        default: return 5;
    }
}

int32_t directory_error(State *state) {
    return category(state->error);
}

// Kind zero means no entry. Only the captured error distinguishes EOF.
ly_native_std_2eio__NativeEntry directory_next(State *state) {
    state->name = NULL;
    state->error = 0;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(state->stream);
        if (!entry) {
            state->error = errno;
            return (ly_native_std_2eio__NativeEntry){0};
        }
        const char *name = entry->d_name;
        if (!strcmp(name, ".") || !strcmp(name, "..")) {
            continue;
        }
        struct stat info;
        int fd = dirfd(state->stream);
        if (fd < 0 || fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) < 0) {
            state->error = errno;
            return (ly_native_std_2eio__NativeEntry){0};
        }
        state->name = name;
        state->length = strlen(name);
        int32_t kind = S_ISDIR(info.st_mode) ? 2 : S_ISLNK(info.st_mode) ? 3 : 1;
        return (ly_native_std_2eio__NativeEntry){state->length, kind};
    }
}

int32_t directory_copy(State *state, uint8_t *bytes, uint64_t length) {
    if (!state->name || state->length != length) {
        return 0;
    }
    memcpy(bytes, state->name, length);
    return 1;
}

int32_t directory_close(State *state) {
    int error = 0;
    if (state->stream && closedir(state->stream) < 0) {
        error = errno;
    }
    free(state);
    return category(error);
}
