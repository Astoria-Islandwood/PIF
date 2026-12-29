/*
 * Observes how SUA creates processes and passes data to its server. Strict C89 plus POSIX.
 * usage: forkstate          records what processes see (run in an empty directory on NTFS)
 *        forkstate hold     creates processes and keeps them until a file named "go" exists, so that they can be
 *                           inspected from outside
 *        forkstate hold exits | dies    the same, but the last waiting process ends with status 1 or by a signal
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define WAITERS 40
#define WITH_ORIGINAL 30 /* this many waiters keep the descriptor from open, the others the one from F_DUPFD */
#ifndef HOLD_WITH
#define HOLD_WITH vfork
#endif

static int variable = 1;
static volatile long counter;
static char order[20];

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

static const char *yes(int condition)
{
    return condition ? "yes" : "no";
}

static int status_of(pid_t child)
{
    int status;

    if (child < 0) die("fork");
    if (waitpid(child, &status, 0) != child) die("waitpid");
    return status;
}

static int make(const char *path, long size)
{
    char block[512];
    int fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0644);

    memset(block, 'x', sizeof block);
    if (fd < 0) die(path);
    for (; size > 0; size -= (long)sizeof block)
        if (write(fd, block, sizeof block) != (int)sizeof block) die("write");
    return fd;
}

/* What the child of fork shares with its parent. */
static void test_fork(void)
{
    int fd = make("t_fork", 512L), high, status;
    pid_t parent = getpid(), child;
    char c;

    if ((high = fcntl(fd, F_DUPFD, 256)) != 256) die("F_DUPFD");
    if (lseek(fd, 100, SEEK_SET) != 100) die("lseek");
    child = fork();
    if (child == 0) {
        variable = 2;
        if (getppid() != parent || getpid() == parent) _exit(1);
        if (lseek(fd, 0, SEEK_CUR) != 100 || read(high, &c, 1) != 1) _exit(2);
        _exit(lseek(fd, 200, SEEK_SET) == 200 ? 0 : 3);
    }
    status = status_of(child);
    put("FORK", "child-checks", yes(status == 0));
    put("FORK", "child-changes-parent-memory", yes(variable != 1));
    put("FORK", "child-moves-parent-offset", yes(lseek(fd, 0, SEEK_CUR) == 200));
    close(fd);
    close(high);
}

static void mark(char c)
{
    size_t n = strlen(order);

    order[n] = c;
    order[n + 1] = '\0';
}

static void prepare1(void) { mark('1'); }
static void prepare2(void) { mark('2'); }
static void parent1(void) { mark('p'); }
static void parent2(void) { mark('q'); }
static void child1(void) { mark('c'); }
static void child2(void) { mark('d'); }

static void *count(void *unused)
{
    for (;;) counter++;
    return unused;
}

/* Threads and pthread_atfork handlers in the child of a program with two threads. */
static void test_threads(void)
{
    pthread_t thread;
    int channel[2], n;
    char text[20];
    long before;
    pid_t child;

    if (pthread_atfork(prepare1, parent1, child1) != 0 || pthread_atfork(prepare2, parent2, child2) != 0) die("atfork");
    if (pipe(channel) != 0) die("pipe");
    if (pthread_create(&thread, NULL, count, NULL) != 0) die("pthread_create");
    while (counter == 0) sleep(1);
    child = fork();
    if (child == 0) {
        before = counter;
        sleep(1);
        mark(counter == before ? 'S' : 'R'); /* the other thread stopped, or runs */
        _exit(write(channel[1], order, strlen(order) + 1) == (int)strlen(order) + 1 ? 0 : 1);
    }
    if (status_of(child) != 0) die("child");
    if ((n = read(channel[0], text, sizeof text)) < 1) die("read");
    put("ATFORK", "order-in-child", text);
    put("ATFORK", "order-in-parent", order);
    if (pthread_cancel(thread) != 0) die("pthread_cancel");
}

/* The child of vfork. */
static void test_vfork(void)
{
    volatile pid_t parent = getpid(), seen = 0;
    int status;
    pid_t child;

    variable = 1;
    child = vfork();
    if (child == 0) {
        variable = 3;
        seen = getpid();
        _exit(getppid() == parent ? 0 : 1);
    }
    status = status_of(child);
    put("VFORK", "child-checks", yes(status == 0));
    put("VFORK", "child-changes-parent-memory", yes(variable == 3));
    put("VFORK", "child-has-own-pid", yes(seen == child && child != parent));
}

/* A transfer with an invalid buffer. The result shows whether this program or somebody else touches the buffer. */
static void bad_buffer(const char *item, int fd, int writing, size_t size)
{
    char *nowhere = (char *)16;
    char text[40];
    int status, n;
    pid_t child = fork();

    if (child == 0) {
        signal(SIGSEGV, SIG_DFL);
        if (lseek(fd, 0, SEEK_SET) != 0) _exit(100);
        errno = 0;
        n = writing ? write(fd, nowhere, size) : read(fd, nowhere, size);
        _exit(n == -1 && errno > 0 && errno < 90 ? errno : 101);
    }
    status = status_of(child);
    if (WIFSIGNALED(status)) sprintf(text, "signal:%d", WTERMSIG(status));
    else sprintf(text, "error:%d", WEXITSTATUS(status));
    put("BUFFER", item, text);
}

static void test_buffers(void)
{
    int low = make("t_buffer", 8192L), high = fcntl(low, F_DUPFD, 256);

    if (high != 256) die("F_DUPFD");
    bad_buffer("server-write-2047", high, 1, 2047);
    bad_buffer("server-write-2048", high, 1, 2048);
    bad_buffer("server-read-2047", high, 0, 2047);
    bad_buffer("server-read-2048", high, 0, 2048);
    bad_buffer("direct-write-2047", low, 1, 2047);
    bad_buffer("direct-read-2047", low, 0, 2047);
    close(low);
    close(high);
}

/* Opens a file whose name tells the observer which descriptor of the test file this process still has. */
static int leave_marker(int number, int file, int copy)
{
    char name[40];
    int has_file = fcntl(file, F_GETFD) != -1, has_copy = fcntl(copy, F_GETFD) != -1;

    if (has_file == has_copy) return -1;
    sprintf(name, "t_keeps_%s_%02d", has_file ? "open" : "dupfd", number);
    return open(name, O_RDWR | O_CREAT | O_EXCL, 0644);
}

/* Processes for an observer outside SUA. Succeeds only if every one of them ends normally with status 0. */
static int hold(const char *fault)
{
    int channel[2], ready[2], file, copy, i, status, bad = 0;
    pid_t child, waiter[WAITERS];
    char c = 'r';

    if (pipe(channel) != 0 || pipe(ready) != 0) die("pipe");
    file = make("t_hold", 512L);
    if ((copy = fcntl(file, F_DUPFD, 0)) < 0) die("F_DUPFD");
    for (i = 0; i < WAITERS; i++) {
        if ((waiter[i] = fork()) < 0) die("fork");
        if (waiter[i] == 0) {
            if (close(channel[1]) != 0 || close(i < WITH_ORIGINAL ? copy : file) != 0) _exit(2);
            if (leave_marker(i, file, copy) < 0) _exit(5);
            if (write(ready[1], &c, 1) != 1) _exit(3);
            if (read(channel[0], &c, 1) != 0) _exit(4); /* blocks until the parent closes its end */
            if (i == WAITERS - 1 && strcmp(fault, "exits") == 0) _exit(1);
            if (i == WAITERS - 1 && strcmp(fault, "dies") == 0) kill(getpid(), SIGKILL);
            _exit(0);
        }
    }
    for (i = 0; i < WAITERS; i++) if (read(ready[0], &c, 1) != 1) die("ready");
    if ((child = HOLD_WITH()) == 0) {
        printf("HOLD waiters %d file %d copy %d\n", WAITERS, file, copy);
        fflush(stdout);
        for (i = 0; i < 400 && access("go", F_OK) != 0; i++) usleep(100000);
        _exit(i < 400 ? 0 : 1);
    }
    if (status_of(child) != 0) die("nobody created go");
    close(channel[1]);
    for (i = 0; i < WAITERS; i++) {
        status = status_of(waiter[i]);
        if (WIFEXITED(status) && WEXITSTATUS(status) == 0) continue;
        if (WIFSIGNALED(status)) printf("HOLD waiter %d ended by signal %d\n", i, WTERMSIG(status));
        else printf("HOLD waiter %d ended with status %d\n", i, WEXITSTATUS(status));
        bad++;
    }
    if (bad != 0) return 1;
    printf("HOLD finished\n");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc >= 2 && strcmp(argv[1], "hold") == 0) return hold(argc > 2 ? argv[2] : "");
    printf("PROBE pointer-bits %d\n", (int)(sizeof(void *) * 8));
    fflush(stdout);
    test_fork();
    test_vfork();
    test_buffers();
    test_threads();
    printf("PROBE finished\n");
    return 0;
}
