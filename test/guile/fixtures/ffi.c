#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdint.h>
#include <sys/ioctl.h>
#include <time.h>

#ifndef FIXTURE_VALUE
#define FIXTURE_VALUE 11
#endif

int32_t fixture_collision(void) { return FIXTURE_VALUE; }
int8_t fixture_i8(int8_t n) { return n; }
int16_t fixture_i16(int16_t n) { return n; }
int64_t fixture_i64(int64_t n) { return n; }
uint64_t fixture_u64(uint64_t n) { return n; }
double fixture_float_double(float a, double b) { return a + b; }
bool fixture_bool(bool value) { return !value; }
void *fixture_pointer(void *address) { return address; }
int32_t fixture_same_thread(int32_t (*fn)(int32_t)) { return fn(17); }

int32_t
fixture_errno(int32_t code)
{
    errno = code;
    return -1;
}

static atomic_int in_call;

int32_t fixture_in_call(void) { return atomic_load(&in_call); }

int32_t
fixture_block(void)
{
    struct timespec wait = {2, 0};
    atomic_store(&in_call, 1);
    while (nanosleep(&wait, &wait) && errno == EINTR)
        ;
    atomic_store(&in_call, 0);
    return fixture_errno(37);
}

static pthread_t workers[2];
static int32_t (*entry)(int32_t);
static int32_t answers[2];
static atomic_int ready;
static atomic_int returned;
static atomic_int proceed;
static atomic_int drain;

static void *
worker(void *arg)
{
    const int index = *(int *)arg;
    int32_t (*fn)(int32_t) = entry;
    atomic_fetch_add(&ready, 1);
    while (!atomic_load(&proceed))
        sched_yield();
    answers[index] = fn(40 + index);
    atomic_fetch_add(&returned, 1);
    while (!atomic_load(&drain))
        sched_yield();
    return NULL;
}

int32_t
fixture_start(int32_t (*fn)(int32_t))
{
    static int indices[] = {0, 1};
    entry = fn;
    for (int i = 0; i < 2; i++) {
        int rc = pthread_create(&workers[i], NULL, worker, &indices[i]);
        if (rc != 0) {
            atomic_store(&proceed, 1);
            atomic_store(&drain, 1);
            while (i > 0)
                pthread_join(workers[--i], NULL);
            return rc;
        }
    }
    while (atomic_load(&ready) != 2)
        sched_yield();
    return 0;
}

void fixture_run(void) { atomic_store(&proceed, 1); }
int32_t fixture_returned(void) { return atomic_load(&returned); }

void
fixture_detach(void)
{
    /* Both workers have already copied the address. */
    entry = NULL;
}

void fixture_drain(void) { atomic_store(&drain, 1); }

int32_t
fixture_join(void)
{
    for (int i = 0; i < 2; i++)
        if (pthread_join(workers[i], NULL))
            return -1;
    return answers[0] * 1000 + answers[1];
}

unsigned long fixture_fionread(void) { return FIONREAD; }
int fixture_f_getfd(void) { return F_GETFD; }
int fixture_f_setfd(void) { return F_SETFD; }
int fixture_fd_cloexec(void) { return FD_CLOEXEC; }
