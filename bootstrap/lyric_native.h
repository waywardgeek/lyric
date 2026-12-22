#ifndef LYRIC_NATIVE_H
#define LYRIC_NATIVE_H
#include <stdint.h>
typedef struct ly_native_std_2eio__NativeDirectory ly_native_std_2eio__NativeDirectory;
typedef struct ly_native_std_2eio__NativeDirectory ly_native_std_2eio__NativeDirectory;
typedef struct ly_native_std_2eio__NativeDirectory ly_native_std_2eio__NativeDirectory;
typedef struct ly_native_std_2eio__NativeDirectory ly_native_std_2eio__NativeDirectory;
typedef struct ly_native_std_2eio__NativeDirectory ly_native_std_2eio__NativeDirectory;
typedef struct ly_native_std_2eio__NativeEntry {
    uint64_t item0;
    int32_t item1;
} ly_native_std_2eio__NativeEntry;
typedef struct ly_native_std_2eio__NativeWrite {
    uint64_t item0;
    int32_t item1;
} ly_native_std_2eio__NativeWrite;
typedef struct ly_native_std_2eio__NativeRead {
    uint64_t item0;
    int32_t item1;
} ly_native_std_2eio__NativeRead;
typedef struct ly_native_std_2eio__NativeOpen {
    int32_t item0;
    int32_t item1;
} ly_native_std_2eio__NativeOpen;
extern int32_t directory_close(ly_native_std_2eio__NativeDirectory *);
extern int32_t directory_copy(ly_native_std_2eio__NativeDirectory *, uint8_t *, uint64_t);
extern ly_native_std_2eio__NativeEntry directory_next(ly_native_std_2eio__NativeDirectory *);
extern int32_t directory_error(ly_native_std_2eio__NativeDirectory *);
extern ly_native_std_2eio__NativeDirectory * directory_open(const uint8_t *, uint64_t);
extern int32_t lyric_file_close(int32_t);
extern ly_native_std_2eio__NativeWrite lyric_file_write(int32_t, const uint8_t *, uint64_t, uint64_t);
extern ly_native_std_2eio__NativeRead lyric_file_read(int32_t, uint8_t *, uint64_t);
extern ly_native_std_2eio__NativeOpen lyric_file_open(const uint8_t *, uint64_t, int32_t);
extern int64_t descriptor_write(int32_t, const uint8_t *, uint64_t);
extern int32_t host_status(int32_t);
extern int32_t host_write(uint32_t, const uint8_t *, uint64_t);
extern int32_t host_arg_copy(uint64_t, uint8_t *, uint64_t);
extern uint64_t host_arg_size(uint64_t);
extern uint64_t host_arg_count(void);
extern int32_t host_build_executable(const uint8_t *, uint64_t, const uint8_t *, uint64_t, const uint8_t *, uint64_t, const uint8_t *, uint64_t);
extern int32_t host_distinct_output(const uint8_t *, uint64_t, const uint8_t *, uint64_t);
extern int32_t host_path_kind(const uint8_t *, uint64_t);
extern int64_t host_executable(uint8_t *, uint64_t);
extern int64_t host_working_directory(uint8_t *, uint64_t);
extern double host_decimal(const uint8_t *, uint64_t, uint32_t);
extern uint32_t host_scientific(uint8_t *, uint64_t, uint64_t, double, uint32_t);
#endif
