/* OS and libc boundary. Lyric owns source syntax and output policy.
 * Compile generated C with -Dmain=lyric_entry, not this translation unit. */
#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#else
#define _GNU_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include <errno.h>
#include <limits.h>
#include <locale.h>
#include <math.h>
#ifdef __APPLE__
#include <xlocale.h>
#endif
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

// Immutable during lyric_entry. No process-wide setlocale or shared scratch.
static locale_t numeric_locale;

// Lyric supplies a normalized, terminated decimal. A malformed span returns
// NaN; overflow returns infinity. ERANGE alone can mean valid underflow.
double host_decimal(const uint8_t *bytes, uint64_t length, uint32_t width)
{
    if (length < 2 || length > SIZE_MAX || !bytes || bytes[length - 1] != 0)
    {
        return NAN;
    }
    const char *text = (const char *)bytes;
    char *end;
    double value;
    if (width == 32)
    {
        value = strtof_l(text, &end, numeric_locale);
    }
    else if (width == 64)
    {
        value = strtod_l(text, &end, numeric_locale);
    }
    else
    {
        return NAN;
    }
    return end == text + length - 1 ? value : NAN;
}

// Write only into the caller's reserved suffix. The count excludes the NUL.
uint32_t host_scientific(uint8_t *bytes, uint64_t length, uint64_t start,
                         double value, uint32_t precision)
{
    if (!bytes || length > SIZE_MAX || start >= length || precision > 16)
    {
        return 0;
    }
    char *out = (char *)bytes + start;
    size_t available = length - start;
#ifdef __APPLE__
    int count = snprintf_l(out, available, numeric_locale, "%.*e", (int)precision, value);
#else
    locale_t previous = uselocale(numeric_locale);
    if (!previous)
    {
        return 0;
    }
    int count = snprintf(out, available, "%.*e", (int)precision, value);
    if (!uselocale(previous))
    {
        abort();
    }
#endif
    return count > 0 && (size_t)count < available ? (uint32_t)count : 0;
}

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
        memchr(path, 0, (size_t)length - 1))
    {
        return -1;
    }
    if (stat((const char *)path, &info))
    {
        return errno == ENOENT ? -2 : -1;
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
static int spawn_cc(char **argv)
{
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

// The caller lends a packed sequence of nonempty, terminated arguments.
// Only the pointer vector needs allocating; spawn_cc does not retain it.
static int compile_c(char *directory, char *source, char *binary, const uint8_t *output, uint64_t size,
                     const uint8_t *inputs, uint64_t length)
{
    if (length > SIZE_MAX || (length && (!inputs || inputs[length - 1])))
    {
        return 0;
    }
    size_t count = 0;
    for (size_t i = 0; i < length; ++i)
    {
        if (!inputs[i])
        {
            ++count;
        }
    }
    if (count > SIZE_MAX / sizeof(char *) - 9)
    {
        return 0;
    }
    char **argv = malloc((count + 9) * sizeof *argv);
    if (!argv)
    {
        return 0;
    }
    argv[0] = "cc";
    argv[1] = "-std=c11";
    argv[2] = "-I";
    argv[3] = directory;
    argv[4] = source;
    size_t next = 5;
    for (size_t offset = 0; offset < length; )
    {
        const uint8_t *arg = inputs + offset;
        size_t span = strlen((const char *)arg) + 1;
        if (*arg != '-' && !host_distinct_output(output, size, arg, span))
        {
            free(argv);
            return 0;
        }
        argv[next++] = (char *)arg;
        offset += span;
    }
    argv[next++] = "-lm";
    argv[next++] = "-o";
    argv[next++] = binary;
    argv[next] = NULL;
    int success = spawn_cc(argv);
    free(argv);
    return success;
}

static int stage_file(const char *path, const uint8_t *bytes, uint64_t length)
{
    if (!bytes || length > SIZE_MAX)
    {
        return 0;
    }
    FILE *file = fopen(path, "wb");
    if (!file)
    {
        return 0;
    }
    size_t written = fwrite(bytes, 1, (size_t)length, file);
    return !fclose(file) && written == length;
}

// Stage on the destination filesystem so rename is the only publication step.
// A relative parent gets ./ so its spelling cannot become a cc option.
int32_t host_build_executable(const uint8_t *output, uint64_t size,
                              const uint8_t *document, uint64_t length,
                              const uint8_t *header, uint64_t header_length,
                              const uint8_t *inputs, uint64_t input_length)
{
    if (!valid_path(output, size) || size > PATH_MAX)
    {
        return -1;
    }
    const char *path = (const char *)output;
    const char *slash = strrchr(path, '/');
    int prefix = slash ? (int)(slash - path + 1) : 0;
    char directory[PATH_MAX + 32];
    char source[PATH_MAX + 48];
    char contract[PATH_MAX + 64];
    char binary[PATH_MAX + 48];
    snprintf(directory, sizeof directory, "%s%.*s.lyric-XXXXXX", path[0] == '/' ? "" : "./", prefix, path);
    if (!mkdtemp(directory))
    {
        return -1;
    }
    snprintf(source, sizeof source, "%s/input.c", directory);
    snprintf(binary, sizeof binary, "%s/program", directory);
    snprintf(contract, sizeof contract, "%s/lyric_native.h", directory);
    int success = 0;
    if (stage_file(source, document, length) && stage_file(contract, header, header_length) &&
        compile_c(directory, source, binary, output, size, inputs, input_length))
    {
        struct stat info;
        if (!lstat(binary, &info) && S_ISREG(info.st_mode) && !access(binary, X_OK))
        {
            success = rename(binary, path) == 0;
        }
    }
    int cleanup_failed = unlink(source) && errno != ENOENT;
    if (unlink(contract) && errno != ENOENT)
    {
        cleanup_failed = 1;
    }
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
    numeric_locale = newlocale(LC_NUMERIC_MASK, "C", (locale_t)0);
    if (!numeric_locale)
    {
        perror("newlocale");
        return 1;
    }
    int runtime_status = lyric_entry();
    freelocale(numeric_locale);
    if (runtime_status != 0)
    {
        return runtime_status;
    }
    return requested_status;
}
