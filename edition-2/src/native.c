/* OS boundary only. Source decoding and all output formatting belong to Lyric.
 * Compile generated C with -Dmain=lyric_entry, not this translation unit. */
#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#else
#define _POSIX_C_SOURCE 200809L
#endif
#include <errno.h>
#include <limits.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

// Return the physical executable path, not a possibly PATH-relative argv[0].
int64_t host_executable(uint8_t *buffer, uint64_t capacity)
{
    if (!buffer || !capacity || capacity > UINT32_MAX)
    {
        return -1;
    }
#ifdef __APPLE__
    uint32_t size = (uint32_t)capacity;
    if (_NSGetExecutablePath((char *)buffer, &size))
    {
        return 0;
    }
    char *path = realpath((char *)buffer, NULL);
    if (!path)
    {
        return -1;
    }
    size_t length = strlen(path);
    if (length <= capacity)
    {
        memcpy(buffer, path, length);
    }
    free(path);
    return length <= capacity ? (int64_t)length : 0;
#else
    ssize_t length = readlink("/proc/self/exe", (char *)buffer, capacity);
    return length == (ssize_t)capacity ? 0 : length;
#endif
}

// A zero result asks the caller for a larger buffer. A directory name
// returned by getcwd is absolute and therefore never empty.
int64_t host_working_directory(uint8_t *buffer, uint64_t capacity)
{
    if (!buffer || !capacity || capacity > SIZE_MAX)
    {
        return -1;
    }
    if (!getcwd((char *)buffer, (size_t)capacity))
    {
        return errno == ERANGE ? 0 : -1;
    }
    return (int64_t)strlen((char *)buffer);
}

// The caller supplies the terminator. Never silently accept a path prefix.
int32_t host_path_kind(const uint8_t *path, uint64_t length)
{
    struct stat info;
    if (!path || length < 2 || length > SIZE_MAX || path[length - 1] != 0 ||
        memchr(path, 0, (size_t)length - 1) || stat((const char *)path, &info))
    {
        return -1;
    }
    if (S_ISDIR(info.st_mode))
    {
        return 1;
    }
    return S_ISREG(info.st_mode) ? 0 : -1;
}

// Paths supplied by the driver include a terminal zero, unlike the C document.
static int valid_path(const uint8_t *path, uint64_t length)
{
    return path && length >= 2 && length <= SIZE_MAX && path[length - 1] == 0 &&
           !memchr(path, 0, (size_t)length - 1);
}

// Compare filesystem identities, not spellings (relative paths, case, links).
int32_t host_distinct_output(const uint8_t *output, uint64_t size,
                             const uint8_t *source, uint64_t length)
{
    struct stat destination, input;
    if (!valid_path(output, size) || !valid_path(source, length))
    {
        return 0;
    }
    if (stat((const char *)output, &destination))
    {
        return errno == ENOENT;
    }
    if (!S_ISREG(destination.st_mode) || stat((const char *)source, &input))
    {
        return 0;
    }
    return destination.st_dev != input.st_dev || destination.st_ino != input.st_ino;
}

extern char **environ;

// Both child streams flow directly to the diagnostic descriptor. No shell,
// captured buffers or pipes that can fill while the parent waits.
static int compile_c(char *source, char *binary)
{
    char *argv[] = {"cc", "-std=c11", source, "-lm", "-o", binary, NULL};
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions))
    {
        return 0;
    }
    pid_t child;
    int error = posix_spawn_file_actions_adddup2(&actions, STDERR_FILENO, STDOUT_FILENO);
    if (!error)
    {
        error = posix_spawnp(&child, "cc", &actions, NULL, argv, environ);
    }
    posix_spawn_file_actions_destroy(&actions);
    if (error)
    {
        return 0;
    }
    int status;
    pid_t result;
    do
    {
        result = waitpid(child, &status, 0);
    } while (result < 0 && errno == EINTR);
    return result == child && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

// Stage on the destination filesystem so rename is the only publication step.
// A relative parent gets ./ so its spelling cannot become a cc option.
int32_t host_build_executable(const uint8_t *output, uint64_t size,
                              const uint8_t *document, uint64_t length)
{
    if (!valid_path(output, size) || size > PATH_MAX || !document || length > SIZE_MAX)
    {
        return -1;
    }
    const char *path = (const char *)output;
    const char *slash = strrchr(path, '/');
    int prefix = slash ? (int)(slash - path + 1) : 0;
    char directory[PATH_MAX + 32];
    char source[PATH_MAX + 48];
    char binary[PATH_MAX + 48];
    snprintf(directory, sizeof directory, "%s%.*s.lyric-XXXXXX", path[0] == '/' ? "" : "./", prefix, path);
    if (!mkdtemp(directory))
    {
        return -1;
    }
    snprintf(source, sizeof source, "%s/input.c", directory);
    snprintf(binary, sizeof binary, "%s/program", directory);
    int success = 0;
    FILE *file = fopen(source, "wb");
    if (file)
    {
        size_t written = fwrite(document, 1, (size_t)length, file);
        int closed = fclose(file);
        if (written == length && !closed && compile_c(source, binary))
        {
            struct stat info;
            if (!lstat(binary, &info) && S_ISREG(info.st_mode) && !access(binary, X_OK))
            {
                success = rename(binary, path) == 0;
            }
        }
    }
    int cleanup_failed = unlink(source) && errno != ENOENT;
    if (!success && unlink(binary) && errno != ENOENT)
    {
        cleanup_failed = 1;
    }
    if (rmdir(directory) || cleanup_failed)
    {
        return -2;
    }
    return success ? 0 : -1;
}

static int argument_count;
static char **arguments;
static int requested_status;
extern int lyric_entry(void);

uint64_t host_arg_count(void)
{
    return (uint64_t)argument_count;
}

uint64_t host_arg_size(uint64_t index)
{
    if (index >= (uint64_t)argument_count)
    {
        return 0;
    }
    return (uint64_t)strlen(arguments[index]);
}

int32_t host_arg_copy(uint64_t index, uint8_t *target, uint64_t length)
{
    if (index >= (uint64_t)argument_count || length != strlen(arguments[index]))
    {
        return -1;
    }
    if (length != 0)
    {
        memcpy(target, arguments[index], (size_t)length);
    }
    return 0;
}

int32_t host_write(uint32_t channel, const uint8_t *bytes, uint64_t length)
{
    if (channel != 1 && channel != 2)
    {
        return -1;
    }
    uint64_t offset = 0;
    while (offset < length)
    {
        uint64_t remaining = length - offset;
        size_t count = remaining > 1048576 ? 1048576 : (size_t)remaining;
        ssize_t written = write((int)channel, bytes + offset, count);
        if (written < 0 && errno == EINTR)
        {
            continue;
        }
        if (written <= 0)
        {
            return -1;
        }
        offset += (uint64_t)written;
    }
    return 0;
}

int32_t host_status(int32_t status)
{
    requested_status = status;
    return 0;
}

int main(int argc, char **argv)
{
    argument_count = argc;
    arguments = argv;
    int runtime_status = lyric_entry();
    if (runtime_status != 0)
    {
        return runtime_status;
    }
    return requested_status;
}
