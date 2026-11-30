#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#else
#define _DEFAULT_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/stat.h>
#ifdef __APPLE__
#include <sys/random.h>
#else
#include <unistd.h>
#endif

#include "blake3/blake3.h"

void
jolt_guile_fence_release(void)
{
    atomic_thread_fence(memory_order_release);
}

void
jolt_guile_fence_acquire(void)
{
    atomic_thread_fence(memory_order_acquire);
}

int
jolt_guile_stat_mtime(const char *path, int64_t *out_sec, int64_t *out_nsec)
{
    struct stat st;

    if (path == NULL || out_sec == NULL || out_nsec == NULL) {
        errno = EINVAL;
        return -1;
    }
    if (stat(path, &st) != 0) {
        return -1;
    }
#ifdef __APPLE__
    *out_sec = (int64_t)st.st_mtimespec.tv_sec;
    *out_nsec = (int64_t)st.st_mtimespec.tv_nsec;
#else
    *out_sec = (int64_t)st.st_mtim.tv_sec;
    *out_nsec = (int64_t)st.st_mtim.tv_nsec;
#endif
    return 0;
}

size_t
jolt_guile_sizeof_int32(void)
{
    return sizeof(int32_t);
}

void
jolt_guile_blake3(const uint8_t *input, size_t len, uint8_t digest[32])
{
    blake3_hasher hasher;
    blake3_hasher_init(&hasher);
    blake3_hasher_update(&hasher, input, len);
    blake3_hasher_finalize(&hasher, digest, 32);
}

int
jolt_guile_random(uint8_t *output, size_t len)
{
    while (len > 0) {
        size_t chunk = len > 256 ? 256 : len;
        if (getentropy(output, chunk) != 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        output += chunk;
        len -= chunk;
    }
    return 0;
}

int
jolt_guile_ioctl_int_pointer(int fd, unsigned long request, int *value)
{
    switch (request) {
    case FIONBIO:
    case FIONREAD:
        return ioctl(fd, request, value);
    default:
        errno = EINVAL;
        return -1;
    }
}

int
jolt_guile_fcntl_int(int fd, int command, int value)
{
    switch (command) {
    case F_GETFD:
    case F_GETFL:
        return fcntl(fd, command);
    case F_SETFD:
    case F_SETFL:
        return fcntl(fd, command, value);
    default:
        errno = EINVAL;
        return -1;
    }
}

int
jolt_guile_lock_file(int fd)
{
    struct flock lock = {0};

    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    return fcntl(fd, F_SETLK, &lock);
}
