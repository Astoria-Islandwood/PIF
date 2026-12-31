/*
 * Repeats one POSIX call at a time, so that an observer outside SUA can see whether the subsystem server works for it.
 * Strict C89 plus POSIX. Run it in an empty directory on NTFS.
 * usage: callroute          records that every call works
 *        callroute steps    before call number N it creates "ready-N" and waits for "go-N". After the last call it creates
 *                           "ready-end" and waits for "go-end"
 */
#include <sys/types.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/times.h>
#include <sys/utsname.h>
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <semaphore.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define CALLS 5000
#define HIGH 256 /* the client keeps no direct handles for descriptors from here on */

static int low_fd, high_fd;
static char byte[1];
static void *page;
static DIR *directory;
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t condition = PTHREAD_COND_INITIALIZER;
static pthread_rwlock_t rwlock;
static pthread_spinlock_t spin;
static pthread_key_t key;
static sem_t semaphore;
static volatile int sink;

static void die(const char *what)
{
    printf("SETUP-FAILED %s errno=%d\n", what, errno);
    exit(2);
}

/* Each function makes one call, or one pair that belongs together, and returns 1 if it worked. */
static int nothing(void) { return 1; }
static int do_getpid(void) { return getpid() > 0; }
static int do_getppid(void) { return getppid() > 0; }
static int do_getuid(void) { sink = (int)getuid(); return 1; }
static int do_getpgrp(void) { return getpgrp() > 0; }
static int do_getcwd(void) { char b[600]; return getcwd(b, sizeof b) != NULL; }
static int do_umask(void) { return umask(022) == 022; }
static int do_isatty(void) { return isatty(low_fd) == 0; }
static int do_sysconf(void) { return sysconf(_SC_PAGESIZE) > 0; }
static int do_times(void) { struct tms t; return times(&t) != (clock_t)-1; }
static int do_getrusage(void) { struct rusage r; return getrusage(RUSAGE_SELF, &r) == 0; }
static int do_stat(void) { struct stat s; return stat("t_file", &s) == 0; }
static int do_fstat(void) { struct stat s; return fstat(low_fd, &s) == 0; }
static int do_access(void) { return access("t_file", F_OK) == 0; }
static int do_access_device(void) { return access("/dev/null", F_OK) == 0; }
static int do_access_proc(void) { return access("/proc", F_OK) == 0; }
static int do_getfl(void) { return fcntl(low_fd, F_GETFL) != -1; }
static int do_sigprocmask(void) { sigset_t s; return sigprocmask(SIG_BLOCK, NULL, &s) == 0; }
static int do_sigaction(void) { struct sigaction a; return sigaction(SIGUSR1, NULL, &a) == 0; }
static int do_sigpending(void) { sigset_t s; return sigpending(&s) == 0; }
static int do_thread_sigmask(void) { sigset_t s; return pthread_sigmask(SIG_BLOCK, NULL, &s) == 0; }
static int do_cancelstate(void) { int old; return pthread_setcancelstate(PTHREAD_CANCEL_ENABLE, &old) == 0; }
static int do_pread(void) { return pread(low_fd, byte, 1, 0) == 1; }
static int do_seek_high(void) { return lseek(high_fd, 0, SEEK_SET) == 0; }
static int do_write_high(void) { return write(high_fd, "x", 1) == 1; }
static int do_read_high(void) { return read(high_fd, byte, 1) == 1; }

static int do_open_close(void)
{
    int fd = open("t_file", O_RDONLY);

    return fd >= 0 && close(fd) == 0;
}

static int do_seek_low(void) { return lseek(low_fd, 0, SEEK_SET) == 0; }
static int do_write_low(void) { return write(low_fd, "x", 1) == 1; }
static int do_read_low(void) { return read(low_fd, byte, 1) == 1; }
static int do_readdir(void) { rewinddir(directory); return readdir(directory) != NULL; }
static int do_time(void) { return time(NULL) != (time_t)-1; }
static int do_gettimeofday(void) { struct timeval t; return gettimeofday(&t, NULL) == 0; }
static int do_uname(void) { struct utsname u; return uname(&u) >= 0; }
static int do_sched_yield(void) { return sched_yield() == 0; }
static int do_getenv(void) { return getenv("PATH") != NULL; }
static int do_character(void) { wchar_t w; return isalpha('a') && toupper('a') == 'A' && mbtowc(&w, "a", 1) == 1; }
static int do_mprotect(void) { return mprotect(page, 4096, PROT_READ | PROT_WRITE) == 0; }
static int do_sigaddset(void) { sigset_t s; return sigemptyset(&s) == 0 && sigaddset(&s, SIGUSR1) == 0; }
static int do_thread_self(void) { return pthread_equal(pthread_self(), pthread_self()); }
static int do_specific(void) { return pthread_setspecific(key, byte) == 0 && pthread_getspecific(key) == (void *)byte; }
static int do_mutex(void) { return pthread_mutex_lock(&mutex) == 0 && pthread_mutex_unlock(&mutex) == 0; }
static int do_condition(void) { return pthread_cond_signal(&condition) == 0; }
static int do_rwlock(void) { return pthread_rwlock_rdlock(&rwlock) == 0 && pthread_rwlock_unlock(&rwlock) == 0; }
static int do_spin(void) { return pthread_spin_lock(&spin) == 0 && pthread_spin_unlock(&spin) == 0; }
static int do_semaphore(void) { return sem_post(&semaphore) == 0 && sem_wait(&semaphore) == 0; }
static int do_semaphore_try(void) { return sem_post(&semaphore) == 0 && sem_trywait(&semaphore) == 0; }

static const struct { const char *name; int (*call)(void); } calls[] = {
    { "nothing", nothing },
    { "getpid", do_getpid },
    { "getppid", do_getppid },
    { "getuid", do_getuid },
    { "getpgrp", do_getpgrp },
    { "getcwd", do_getcwd },
    { "umask", do_umask },
    { "isatty", do_isatty },
    { "sysconf", do_sysconf },
    { "times", do_times },
    { "getrusage", do_getrusage },
    { "stat", do_stat },
    { "fstat", do_fstat },
    { "access-file", do_access },
    { "access-device", do_access_device },
    { "access-proc", do_access_proc },
    { "fcntl-F_GETFL", do_getfl },
    { "sigprocmask", do_sigprocmask },
    { "sigaction", do_sigaction },
    { "sigpending", do_sigpending },
    { "pthread_sigmask", do_thread_sigmask },
    { "pthread_setcancelstate", do_cancelstate },
    { "open-close", do_open_close },
    { "pread", do_pread },
    { "lseek-high", do_seek_high },
    { "write-high", do_write_high },
    { "lseek-low", do_seek_low },
    { "read-high", do_read_high },
    { "write-low", do_write_low },
    { "lseek-low-again", do_seek_low },
    { "read-low", do_read_low },
    { "readdir", do_readdir },
    { "time", do_time },
    { "gettimeofday", do_gettimeofday },
    { "uname", do_uname },
    { "sched_yield", do_sched_yield },
    { "getenv", do_getenv },
    { "isalpha-toupper-mbtowc", do_character },
    { "mprotect", do_mprotect },
    { "sigaddset", do_sigaddset },
    { "pthread_self", do_thread_self },
    { "pthread_getspecific", do_specific },
    { "pthread_mutex", do_mutex },
    { "pthread_cond_signal", do_condition },
    { "pthread_rwlock", do_rwlock },
    { "pthread_spin", do_spin },
    { "sem_post-sem_trywait", do_semaphore_try },
    { "sem_post-sem_wait", do_semaphore }
};
#define COUNT ((int)(sizeof calls / sizeof calls[0]))

static void prepare(void)
{
    static char block[4 * CALLS];

    memset(block, 'x', sizeof block);
    low_fd = open("t_file", O_RDWR | O_CREAT | O_EXCL, 0644);
    if (low_fd < 0 || low_fd >= HIGH) die("open");
    if (write(low_fd, block, sizeof block) != (int)sizeof block) die("write");
    high_fd = fcntl(low_fd, F_DUPFD, HIGH);
    if (high_fd < HIGH) die("F_DUPFD");
    page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE, low_fd, 0);
    if (page == MAP_FAILED) die("mmap");
    directory = opendir(".");
    if (directory == NULL) die("opendir");
    umask(022);
    if (putenv("PATH=/bin") != 0) die("putenv");
    if (pthread_rwlock_init(&rwlock, NULL) != 0 || pthread_spin_init(&spin, PTHREAD_PROCESS_PRIVATE) != 0 ||
        pthread_key_create(&key, NULL) != 0 || sem_init(&semaphore, 0, 0) != 0) die("pthread");
}

/* Tells the observer that this point is reached, and waits for it, but not forever. */
static void step(const char *name)
{
    char file[40];
    int fd, i;

    sprintf(file, "ready-%s", name);
    fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 0644);
    if (fd < 0 || close(fd) != 0) die(file);
    sprintf(file, "go-%s", name);
    for (i = 0; access(file, F_OK) != 0; i++) {
        if (i == 1500) die(file);
        usleep(20000);
    }
}

int main(int argc, char **argv)
{
    int steps = argc == 2 && strcmp(argv[1], "steps") == 0;
    int i, k;
    long worked;
    char number[20];

    if (argc != 1 && !steps) die("arguments");
    printf("PROBE pointer-bits %d\n", (int)(8 * sizeof(void *)));
    prepare();
    for (i = 0; i < COUNT; i++) {
        if (steps) {
            sprintf(number, "%d", i);
            step(number);
        }
        worked = 0;
        for (k = 0; k < CALLS; k++) worked += calls[i].call();
        printf("OBS CALL %s %s\n", calls[i].name, worked == CALLS ? "works" : "FAILS");
        fflush(stdout);
    }
    if (steps) step("end");
    printf("PROBE finished\n");
    return 0;
}
