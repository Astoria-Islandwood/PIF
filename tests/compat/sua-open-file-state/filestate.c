/*
 * Observes state that SUA shares between processes through an open file:
 * times, the append flag, set-id bits and removal. Strict C89 plus POSIX.
 * usage: filestate   (run in an empty directory on NTFS)
 *
 * FAULT_GETFL and FAULT_ACCESS build a probe in which one call fails. run.sh uses them to check that a failed call is
 * reported and is not mistaken for a result.
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <utime.h>

#define OLD 1000000000L
#ifndef CALLS
#define CALLS 100000
#endif
#ifdef FAULT_GETFL
#define GETFL_DESCRIPTOR(fd) (-1)
#else
#define GETFL_DESCRIPTOR(fd) (fd)
#endif
#ifdef FAULT_ACCESS
#define GONE "t_append/t_gone" /* t_append is not a directory */
#else
#define GONE "t_gone"
#endif

static void die(const char *what)
{
    printf("SETUP-FAILED %s errno=%d\n", what, errno);
    exit(2);
}

static void put(const char *test, const char *item, const char *value)
{
    printf("OBS %s %s %s\n", test, item, value);
    fflush(stdout);
}

static void put_number(const char *test, const char *item, long value)
{
    printf("OBS %s %s %ld\n", test, item, value);
    fflush(stdout);
}

static const char *error_text(int error)
{
    static char text[40];

    sprintf(text, "error:%d", error);
    return text;
}

static const char *age(time_t t)
{
    static char other[40];
    long now = (long)time(NULL), v = (long)t;

    if (v == OLD) return "old";
    if (v >= now - 60 && v <= now + 60) return "now";
    sprintf(other, "other:%ld", v);
    return other;
}

static void put_times(const char *test, const char *when, const char *path)
{
    struct stat s;
    char item[60];

    if (stat(path, &s) != 0) die("stat");
    sprintf(item, "%s-atime", when);
    put(test, item, age(s.st_atime));
    sprintf(item, "%s-mtime", when);
    put(test, item, age(s.st_mtime));
}

static long size_of(const char *path)
{
    struct stat s;

    if (stat(path, &s) != 0) die("stat size");
    return (long)s.st_size;
}

static void make(const char *path)
{
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0644);

    if (fd < 0 || write(fd, "0123456789", 10) != 10 || close(fd) != 0) die(path);
}

static void make_old(const char *path)
{
    struct utimbuf t;

    t.actime = t.modtime = OLD;
    if (utime(path, &t) != 0) die("utime");
}

static void reap(pid_t child)
{
    int status;

    if (waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0) die("child");
}

/* A child reads through an inherited descriptor. The parent looks at the times. */
static void test_atime(void)
{
    int fd;
    char c;
    pid_t child;

    make("t_atime");
    make_old("t_atime");
    if ((fd = open("t_atime", O_RDONLY)) < 0) die("open");
    put_times("ATIME", "opened", "t_atime");
    if ((child = fork()) < 0) die("fork");
    if (child == 0) _exit(read(fd, &c, 1) == 1 ? 0 : 1);
    reap(child);
    put_times("ATIME", "child-read", "t_atime");
    if (close(fd) != 0) die("close");
    put_times("ATIME", "closed", "t_atime");
}

static const char *append_flag(int fd)
{
    int flags = fcntl(GETFL_DESCRIPTOR(fd), F_GETFL, 0);

    if (flags == -1) return error_text(errno);
    return flags & O_APPEND ? "yes" : "no";
}

/* A child sets O_APPEND. Does the parent's next write append? */
static void test_append(void)
{
    int fd, own, flags;
    pid_t child;

    make("t_append");
    if ((fd = open("t_append", O_RDWR)) < 0 || (own = open("t_append", O_RDWR)) < 0) die("open");
    if ((child = fork()) < 0) die("fork");
    if (child == 0) {
        flags = fcntl(fd, F_GETFL, 0);
        _exit(flags != -1 && fcntl(fd, F_SETFL, flags | O_APPEND) != -1 ? 0 : 1);
    }
    reap(child);
    put("APPEND", "flag-in-parent", append_flag(fd));
    put("APPEND", "flag-in-other-open", append_flag(own));
    if (lseek(fd, 0, SEEK_SET) != 0 || write(fd, "X", 1) != 1) die("write");
    put_number("APPEND", "size-after-parent-write", size_of("t_append"));
    if (write(own, "Y", 1) != 1) die("write own");
    put_number("APPEND", "size-after-other-write", size_of("t_append"));
    close(fd);
    close(own);
}

/* Does a write move the modification time at once? new_flags is for F_SETFL, or -1 to skip that call. */
static void test_mtime(const char *test, const char *path, int open_flags, int new_flags)
{
    int fd;

    make(path);
    if ((fd = open(path, open_flags)) < 0) die("open");
    if (new_flags != -1 && fcntl(fd, F_SETFL, new_flags) == -1) die("F_SETFL");
    make_old(path);
    put_times(test, "before", path);
    if (write(fd, "Z", 1) != 1) die("write");
    put_times(test, "written", path);
    if (close(fd) != 0) die("close");
    put_times(test, "closed", path);
}

/* Does a write through an open descriptor clear set-id bits that were set later? */
static void test_setid(void)
{
    int fd, i;
    struct stat s;

    make("t_setid");
    if ((fd = open("t_setid", O_RDWR)) < 0) die("open");
    if (chmod("t_setid", 06755) != 0) {
        put_number("SETID", "chmod-errno", (long)errno);
        close(fd);
        return;
    }
    for (i = 0; i < 2; i++) {
        if (stat("t_setid", &s) != 0) die("stat");
        put_number("SETID", i ? "bits-after-write" : "bits-before-write", (long)(s.st_mode & 06000));
        if (write(fd, "S", 1) != 1) die("write");
    }
    close(fd);
}

/* Reading a directory and a file after they were removed. */
static void test_removed(void)
{
    DIR *d;
    struct dirent *e;
    struct stat s;
    char c;
    int fd, n = 0;

    if (mkdir("t_dir", 0755) != 0 || (d = opendir("t_dir")) == NULL) die("directory");
    if (rmdir("t_dir") != 0) {
        put_number("REMOVED", "rmdir-errno", (long)errno);
    } else {
        errno = 0;
        while ((e = readdir(d)) != NULL && n < 10) n++;
        put_number("REMOVED", "dir-entries", (long)n);
        put_number("REMOVED", "dir-errno", (long)errno);
    }
    closedir(d);
    make("t_gone");
    if ((fd = open("t_gone", O_RDWR)) < 0) die("open");
    if (unlink("t_gone") != 0) die("unlink");
    put("REMOVED", "file-name", access(GONE, F_OK) == 0 ? "present" : errno == ENOENT ? "absent" : error_text(errno));
    put("REMOVED", "file-read", read(fd, &c, 1) == 1 && c == '0' ? "ok" : "failed");
    if (fstat(fd, &s) != 0) die("fstat");
    put_number("REMOVED", "file-links", (long)s.st_nlink);
    close(fd);
}

static long now_us(const struct timeval *start)
{
    struct timeval t;

    gettimeofday(&t, NULL);
    return (long)(t.tv_sec - start->tv_sec) * 1000000L + (long)(t.tv_usec - start->tv_usec);
}

/* Time per one-byte call on a low and on a high descriptor of the same open file. */
static void time_calls(int fd, const char *name, int round, int writing)
{
    struct timeval start;
    long us;
    int i;
    char c = 'T';

    if (lseek(fd, 0, SEEK_SET) != 0) die("lseek");
    gettimeofday(&start, NULL);
    for (i = 0; i < CALLS; i++)
        if ((writing ? write(fd, &c, 1) : read(fd, &c, 1)) != 1) die("transfer");
    us = now_us(&start);
    printf("TIME %s %s round %d total-us %ld ns-per-call %ld\n", writing ? "write" : "read", name, round, us, us / (CALLS / 1000));
    fflush(stdout);
}

static void test_speed(void)
{
    int low, high, round;

    make("t_speed");
    if ((low = open("t_speed", O_RDWR)) < 0) die("open");
    if ((high = fcntl(low, F_DUPFD, 256)) < 0) die("F_DUPFD");
    put("SPEED", "low-descriptor-below-256", low < 256 ? "yes" : "no");
    put_number("SPEED", "high-descriptor", (long)high);
    for (round = 0; round < 3; round++) {
        time_calls(low, "low", round, 1);
        time_calls(high, "high", round, 1);
        time_calls(low, "low", round, 0);
        time_calls(high, "high", round, 0);
    }
    close(low);
    close(high);
}

int main(void)
{
    printf("PROBE pointer-bits %d\n", (int)(sizeof(void *) * 8));
    test_atime();
    test_append();
    test_mtime("MTIME", "t_mtime", O_RDWR, -1);
    test_mtime("MTIME-OPEN-APPEND", "t_mtime2", O_RDWR | O_APPEND, -1);
    test_mtime("MTIME-SETFL-NONE", "t_mtime3", O_RDWR, 0);
    test_mtime("MTIME-SETFL-APPEND", "t_mtime4", O_RDWR, O_APPEND);
    test_setid();
    test_removed();
    test_speed();
    printf("PROBE finished\n");
    return 0;
}
