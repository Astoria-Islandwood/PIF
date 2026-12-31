/*
 * Observes signals, exec, exit and sessions in SUA. Strict C89 plus POSIX.
 * usage: lifestate               records what processes see (run in an empty directory on NTFS)
 *        lifestate deliver       sends signals to a child in several states, for an observer that counts thread switches
 *        lifestate image PROGRAM replaces and ends children, for an observer that looks at the NT processes. PROGRAM is a copy
 *                                of this file with another name
 *        lifestate after ...     what the main mode and "image" start with exec
 */
#include <sys/types.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* not declared for every set of options */
extern int grantpt(int), unlockpt(int);
extern char *ptsname(int);

#define SIGNALS 100 /* for each case of "deliver" */
#define SYSTEM32 "/dev/fs/C/Windows/System32/"

static const char *self; /* absolute path of this program */
static volatile sig_atomic_t caught;
static char order[80];
static sigjmp_buf escape;
static volatile int zero;

struct shared {
    volatile long handled, sent, spins, ready, go, thread;
};

/* The NT thread ID of the caller. The observer needs it to tell this thread from the hidden one. */
#ifdef _M_AMD64
extern unsigned long __readgsqword(unsigned long);
#pragma intrinsic(__readgsqword)
#define THREAD_ID() ((long)__readgsqword(0x48))
#else
extern unsigned long __readfsdword(unsigned long);
#pragma intrinsic(__readfsdword)
#define THREAD_ID() ((long)__readfsdword(0x24))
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

static const char *yes(int condition)
{
    return condition ? "yes" : "no";
}

static void put_status(const char *test, const char *item, int status)
{
    char text[60];

    if (WIFEXITED(status)) sprintf(text, "exit %d", WEXITSTATUS(status));
    else if (WIFSTOPPED(status)) sprintf(text, "stopped by %d", WSTOPSIG(status));
    else sprintf(text, "signal %d%s", WTERMSIG(status), WCOREDUMP(status) ? " with core" : "");
    put(test, item, text);
}

static void put_result(const char *test, const char *item, long result)
{
    char text[60];

    if (result == -1) sprintf(text, "error %d", errno);
    else sprintf(text, "result %ld", result);
    put(test, item, text);
}

static pid_t make_child(void)
{
    pid_t child;

    fflush(stdout);
    if ((child = fork()) < 0) die("fork");
    if (child == 0) alarm(60); /* no child may outlive a failed test for long */
    return child;
}

static int status_of(pid_t child)
{
    int status;

    while (waitpid(child, &status, 0) != child)
        if (errno != EINTR) die("waitpid");
    return status;
}

static void make_pipe(int *channel)
{
    if (pipe(channel) != 0) die("pipe");
}

static void tell(int fd)
{
    if (write(fd, "x", 1) != 1) _exit(99);
}

static void listen_to(int fd)
{
    char c;

    while (read(fd, &c, 1) != 1)
        if (errno != EINTR) _exit(98);
}

static void handler(int number)
{
    caught++;
    sprintf(order + strlen(order), "%s%d", order[0] ? "," : "", number);
}

static void leave(int number)
{
    siglongjmp(escape, number);
}

static void install(int number, void (*function)(int), int flags)
{
    struct sigaction action;

    memset(&action, 0, sizeof action);
    action.sa_handler = function;
    action.sa_flags = flags;
    sigemptyset(&action.sa_mask);
    if (sigaction(number, &action, NULL) != 0) die("sigaction");
}

static void start_over(void)
{
    caught = 0;
    order[0] = '\0';
}

static int is_blocked(int number)
{
    sigset_t set;

    if (sigprocmask(SIG_BLOCK, NULL, &set) != 0) die("sigprocmask");
    return sigismember(&set, number) == 1;
}

static void change_mask(int how, int number)
{
    sigset_t set;

    sigemptyset(&set);
    sigaddset(&set, number);
    if (sigprocmask(how, &set, NULL) != 0) die("sigprocmask");
}

/* ---- signals ---- */

static int blocked_inside;

static void look_at_mask(int number)
{
    caught++;
    blocked_inside = is_blocked(number);
}

static void interrupted_read(const char *item, int flags)
{
    int channel[2], result;
    char c;
    pid_t parent = getpid(), child;

    make_pipe(channel);
    start_over();
    install(SIGUSR1, handler, flags);
    if ((child = make_child()) == 0) {
        sleep(1);
        kill(parent, SIGUSR1);
        sleep(1);
        tell(channel[1]);
        _exit(0);
    }
    result = (int)read(channel[0], &c, 1);
    put_result("SIGNAL", item, (long)result);
    if (caught != 1) die("the signal did not arrive");
    status_of(child);
    close(channel[0]);
    close(channel[1]);
}

static void test_signals(void)
{
    static const int several[] = { SIGALRM, SIGHUP, SIGUSR1, SIGTERM };
    struct sigaction action;
    int i, status;
    pid_t child;

    install(SIGUSR1, handler, 0);
    start_over();
    if (kill(getpid(), SIGUSR1) != 0) die("kill");
    put("SIGNAL", "to-itself-handled-before-kill-returns", yes(caught == 1));

    install(SIGUSR1, look_at_mask, 0);
    kill(getpid(), SIGUSR1);
    put("SIGNAL", "blocked-in-its-own-handler", yes(blocked_inside));
    install(SIGUSR1, look_at_mask, SA_RESETHAND);
    kill(getpid(), SIGUSR1);
    put("SIGNAL", "blocked-in-its-own-handler-with-SA_RESETHAND", yes(blocked_inside));
    if (sigaction(SIGUSR1, NULL, &action) != 0) die("sigaction");
    put("SIGNAL", "default-after-SA_RESETHAND", yes(action.sa_handler == SIG_DFL));

    install(SIGUSR1, handler, 0);
    start_over();
    change_mask(SIG_BLOCK, SIGUSR1);
    for (i = 0; i < 3; i++) kill(getpid(), SIGUSR1);
    if (caught != 0) die("a blocked signal arrived");
    change_mask(SIG_UNBLOCK, SIGUSR1);
    put_result("SIGNAL", "handler-runs-for-3-blocked-signals", (long)caught);

    start_over();
    for (i = 0; i < 4; i++) {
        install(several[i], handler, 0);
        change_mask(SIG_BLOCK, several[i]);
    }
    for (i = 0; i < 4; i++) kill(getpid(), several[i]);
    {
        sigset_t none;

        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);
    }
    put("SIGNAL", "order-of-14,1,16,15-after-unblocking", order);
    /* The same with one signal for the thread and one for the process. */
    start_over();
    change_mask(SIG_BLOCK, SIGUSR1);
    change_mask(SIG_BLOCK, SIGALRM);
    if (pthread_kill(pthread_self(), SIGUSR1) != 0 || kill(getpid(), SIGALRM) != 0) die("pthread_kill");
    {
        sigset_t none;

        sigemptyset(&none);
        sigprocmask(SIG_SETMASK, &none, NULL);
    }
    put("SIGNAL", "order-of-16-to-the-thread-and-14-to-the-process", order);
    for (i = 0; i < 4; i++) install(several[i], SIG_DFL, 0);

    interrupted_read("read-interrupted", 0);
    interrupted_read("read-interrupted-with-SA_RESTART", SA_RESTART);

    install(SIGSEGV, leave, 0);
    install(SIGFPE, leave, 0);
    if ((i = sigsetjmp(escape, 1)) == 0) *(volatile int *)zero = 1;
    put_result("SIGNAL", "write-to-address-0", (long)i);
    if ((i = sigsetjmp(escape, 1)) == 0) i = 1 / zero;
    put_result("SIGNAL", "division-by-0", (long)i);
    install(SIGSEGV, SIG_DFL, 0);
    install(SIGFPE, SIG_DFL, 0);

    put_result("SIGNAL", "kill-with-32", (long)kill(getpid(), 32));
    put_result("SIGNAL", "kill-with-33", (long)kill(getpid(), 33));

    /* A process that makes no calls. */
    if ((child = make_child()) == 0) {
        alarm(0);
        for (;;) zero = 0;
    }
    sleep(1);
    kill(child, SIGTERM);
    put_status("SIGNAL", "default-action-while-computing", status_of(child));
    if ((child = make_child()) == 0) {
        *(volatile int *)zero = 1;
        _exit(0);
    }
    status = status_of(child);
    put_status("SIGNAL", "default-action-after-a-fault", status);
}

/* ---- exec ---- */

/* What a program finds after exec: after check PID KEPT CLOSED */
static int check_after(char **argument)
{
    struct sigaction action;
    sigset_t pending;
    int kept = atoi(argument[1]), closed = atoi(argument[2]);

    put("EXEC", "same-process-ID", yes(atol(argument[0]) == (long)getpid()));
    sigaction(SIGUSR1, NULL, &action);
    put("EXEC", "caught-signal-is-default", yes(action.sa_handler == SIG_DFL));
    sigaction(SIGUSR2, NULL, &action);
    put("EXEC", "ignored-signal-is-ignored", yes(action.sa_handler == SIG_IGN));
    put("EXEC", "blocked-signal-is-blocked", yes(is_blocked(SIGTERM)));
    sigpending(&pending);
    put("EXEC", "pending-signal-is-pending", yes(sigismember(&pending, SIGTERM) == 1));
    put("EXEC", "alarm-is-kept", yes(alarm(0) > 0));
    put_result("EXEC", "offset-of-inherited-descriptor", (long)lseek(kept, 0, SEEK_CUR));
    put_result("EXEC", "descriptor-with-FD_CLOEXEC", (long)lseek(closed, 0, SEEK_CUR));
    return 0;
}

static int make_file(const char *path, const char *text, int mode)
{
    int fd = open(path, O_RDWR | O_CREAT | O_EXCL, mode);

    if (fd < 0 || write(fd, text, strlen(text)) != (int)strlen(text) || chmod(path, mode) != 0) die(path);
    return fd;
}

static int status_of_program(const char *path, const char *first, const char *second)
{
    pid_t child;

    if ((child = make_child()) == 0) {
        execl(path, path, first, second, (char *)NULL);
        _exit(100 + errno);
    }
    return status_of(child);
}

static void test_exec(void)
{
    char pid[20], a[20], b[20], script[400];
    int kept = make_file("t_kept", "0123456789", 0644), closed = make_file("t_closed", "0123456789", 0644);
    pid_t child;

    if ((child = make_child()) == 0) {
        install(SIGUSR1, handler, 0);
        install(SIGUSR2, SIG_IGN, 0);
        change_mask(SIG_BLOCK, SIGTERM);
        kill(getpid(), SIGTERM);
        fcntl(closed, F_SETFD, FD_CLOEXEC);
        sprintf(pid, "%ld", (long)getpid());
        sprintf(a, "%d", kept);
        sprintf(b, "%d", closed);
        execl(self, self, "after", "check", pid, a, b, (char *)NULL);
        _exit(1);
    }
    if (status_of(child) != 0) die("exec");
    close(kept);
    close(closed);

    sprintf(script, "#!%s after\nignored\n", self);
    close(make_file("t_script", script, 0755));
    close(make_file("t_text", "just some text\n", 0755));
    close(make_file("t_noexec", script, 0644));
    put_status("EXEC", "script-gives-its-path-to-the-interpreter", status_of_program("t_script", "one", "two"));
    put_status("EXEC", "text-without-interpreter-100+errno", status_of_program("t_text", "", ""));
    put_status("EXEC", "file-without-execute-permission-100+errno", status_of_program("t_noexec", "", ""));
    put_status("EXEC", "missing-file-100+errno", status_of_program("t_missing", "", ""));
    put_status("EXEC", "win32-program-exit-7", status_of_program(SYSTEM32 "cmd.exe", "/c", "exit 7"));
    put_status("EXEC", "win32-program-exit-263", status_of_program(SYSTEM32 "cmd.exe", "/c", "exit 263"));
    put_status("EXEC", "win32-program-exit-300", status_of_program(SYSTEM32 "cmd.exe", "/c", "exit 300"));
    put_status("EXEC", "win32-program-exit-0x4099FF0F", status_of_program(SYSTEM32 "cmd.exe", "/c", "exit 1083834127"));
}

/* ---- exit and wait ---- */

static void *exit_from_thread(void *unused)
{
    exit(5);
    return unused;
}

static void test_exit(void)
{
    int up[2], status, number;
    pid_t child, parent;
    volatile pid_t inner;

    if ((child = make_child()) == 0) _exit(263);
    put_status("EXIT", "_exit-263", status_of(child));
    if ((child = make_child()) == 0) {
        pthread_t thread;

        if (pthread_create(&thread, NULL, exit_from_thread, NULL) != 0) _exit(1);
        sleep(30);
        _exit(1);
    }
    put_status("EXIT", "exit-5-in-another-thread", status_of(child));

    if ((child = make_child()) == 0) _exit(0);
    sleep(1);
    put_result("EXIT", "kill-0-before-wait", (long)kill(child, 0));
    status_of(child);
    put_result("EXIT", "kill-0-after-wait", (long)kill(child, 0));

    install(SIGCHLD, SIG_IGN, 0);
    if ((child = make_child()) == 0) _exit(0);
    sleep(1);
    put_result("EXIT", "SIGCHLD-ignored-wait-after-the-end", (long)waitpid(child, &status, 0));
    if ((child = make_child()) == 0) {
        sleep(1);
        _exit(0);
    }
    put("EXIT", "SIGCHLD-ignored-wait-before-the-end", waitpid(child, &status, 0) == child ? "process ID" : "other");
    install(SIGCHLD, SIG_DFL, 0);

    if ((child = make_child()) == 0) for (;;) pause();
    sleep(1);
    kill(child, SIGSTOP);
    if (waitpid(child, &status, WUNTRACED) != child) die("WUNTRACED");
    put_status("EXIT", "wait-for-SIGSTOP", status);
    put_result("EXIT", "stop-is-reported-again", (long)waitpid(child, &status, WUNTRACED | WNOHANG));
    kill(child, SIGTERM);
    sleep(1);
    put_result("EXIT", "SIGTERM-while-stopped", (long)waitpid(child, &status, WNOHANG));
    kill(child, SIGCONT);
    put_status("EXIT", "after-SIGCONT", status_of(child));
    put_result("EXIT", "wait-with-option-4", (long)waitpid(-1, &status, 4));

    make_pipe(up);
    if ((child = make_child()) == 0) {
        if (make_child() == 0) {
            sleep(1);
            parent = getppid();
            _exit(write(up[1], (char *)&parent, sizeof parent) == (int)sizeof parent ? 0 : 1);
        }
        _exit(0);
    }
    status_of(child);
    if (read(up[0], (char *)&parent, sizeof parent) != (int)sizeof parent) die("orphan");
    put_result("EXIT", "parent-ID-of-an-orphan", (long)parent);

    /* A child of vfork that is killed while it runs in the process of its parent. */
    if ((child = make_child()) == 0) {
        if (read(up[0], (char *)&inner, sizeof inner) != (int)sizeof inner) _exit(1);
        sleep(1);
        _exit(kill(inner, SIGKILL) == 0 ? 0 : 1);
    }
    inner = vfork();
    if (inner == 0) {
        inner = getpid();
        if (write(up[1], (char *)&inner, sizeof inner) != (int)sizeof inner) _exit(1);
        for (;;) pause();
    }
    if (inner < 0) die("vfork");
    number = 0;
    if (waitpid(inner, &number, 0) != inner) die("vfork child");
    put_status("EXIT", "SIGKILL-to-a-vfork-child", number);
    if (status_of(child) != 0) die("killer");
    close(up[0]);
    close(up[1]);
}

/* ---- sessions and process groups ---- */

/* Sends SIGTSTP to itself. Exit status: number of handler runs, or 50 after the default action. */
static int stop_request(int with_handler)
{
    start_over();
    install(SIGTSTP, with_handler ? handler : SIG_DFL, 0);
    if (kill(getpid(), SIGTSTP) != 0) return 60;
    return with_handler ? (int)caught : 50;
}

enum { MEMBER, SESSION_LEADER, GROUP_LEADER, GROUP_LEADER_WITH_PARENT };

/* stop_request in a new session, by a process with this role. The group is orphaned, except for GROUP_LEADER_WITH_PARENT. */
static int stop_status(int role, int with_handler)
{
    pid_t child, inner;
    int result[2], status;
    char c;

    if ((child = make_child()) != 0) return status_of(child);
    if (setsid() != getpid()) _exit(61);
    if (role == SESSION_LEADER) _exit(stop_request(with_handler));
    make_pipe(result);
    if ((inner = make_child()) == 0) {
        if (role == GROUP_LEADER && make_child() != 0) _exit(0); /* the parent ends, so the new group becomes orphaned */
        if (role != MEMBER && (setpgid(0, 0) != 0 || getpgrp() != getpid())) _exit(65);
        while (role == GROUP_LEADER && getppid() != 1) usleep(10000);
        c = (char)stop_request(with_handler);
        _exit(write(result[1], &c, 1) == 1 ? 0 : 66);
    }
    if (role != GROUP_LEADER) {
        if (waitpid(inner, &status, WUNTRACED) != inner) _exit(62);
        if (WIFSTOPPED(status)) {
            kill(inner, SIGKILL);
            _exit(63);
        }
        if (status != 0) _exit(64);
    } else if (status_of(inner) != 0) _exit(64);
    close(result[1]);
    _exit(read(result[0], &c, 1) == 1 ? c : 67); /* 67: the process ended without a result */
    return 0;
}

static void test_sessions(void)
{
    int down[2], up[2], fd, status;
    pid_t child;
    char text[80];

    if ((child = make_child()) == 0) {
        put("SESSION", "setsid-returns-the-process-ID", yes(setsid() == getpid()));
        put("SESSION", "group-ID-after-setsid", getpgrp() == getpid() ? "process ID" : "other");
        put_result("SESSION", "setsid-again", (long)setsid());
        put_result("SESSION", "setpgid-of-the-session-leader", (long)setpgid(0, 0));
        fd = open("/dev/tty", O_RDWR);
        put_result("SESSION", "open-dev-tty-without-terminal", (long)fd);
        _exit(0);
    }
    if (status_of(child) != 0) die("setsid");

    make_pipe(down);
    make_pipe(up);
    if ((child = make_child()) == 0) {
        close(up[0]);
        dup2(down[0], 0);
        dup2(up[1], 1);
        execl(self, self, "after", "wait", (char *)NULL);
        _exit(1);
    }
    listen_to(up[0]);
    put_result("SESSION", "setpgid-of-a-child-after-exec", (long)setpgid(child, child));
    tell(down[1]);
    status_of(child);

    if ((child = make_child()) == 0) {
        if (setsid() == -1) _exit(1);
        tell(up[1]);
        listen_to(down[0]);
        _exit(0);
    }
    listen_to(up[0]);
    put_result("SESSION", "setpgid-of-a-child-in-another-session", (long)setpgid(child, 0));
    put_result("SESSION", "setpgid-into-another-session", (long)setpgid(0, child));
    tell(down[1]);
    status_of(child);

    /* A stopped process whose group becomes orphaned when its parent ends. */
    if ((child = make_child()) == 0) {
        pid_t inner;

        if (setsid() == -1) _exit(1);
        if ((inner = make_child()) == 0) {
            if (setpgid(0, 0) != 0) _exit(1);
            start_over();
            install(SIGHUP, handler, 0);
            install(SIGCONT, handler, 0);
            kill(getpid(), SIGSTOP);
            while (caught < 2) sleep(1);
            _exit(write(up[1], order, strlen(order) + 1) > 0 ? 0 : 1);
        }
        if (waitpid(inner, &status, WUNTRACED) != inner || !WIFSTOPPED(status)) _exit(1);
        _exit(0);
    }
    if (status_of(child) != 0) die("orphaned group");
    if (read(up[0], text, sizeof text) < 1) die("orphaned group");
    put("SESSION", "stopped-orphaned-group-gets", text);

    put_status("SESSION", "SIGTSTP-default-in-orphaned-group", stop_status(MEMBER, 0));
    put_status("SESSION", "SIGTSTP-handler-runs-in-other-member", stop_status(MEMBER, 1));
    put_status("SESSION", "SIGTSTP-handler-runs-in-session-leader", stop_status(SESSION_LEADER, 1));
    put_status("SESSION", "SIGTSTP-handler-runs-in-orphaned-group-leader", stop_status(GROUP_LEADER, 1));
    put_status("SESSION", "SIGTSTP-handler-runs-in-other-group-leader", stop_status(GROUP_LEADER_WITH_PARENT, 1));
}

/* A reader in its own process group, in the background of the terminal. Reports what it reads and the signal after that. */
static void background_reader(int terminal, int report)
{
    char c = '-';

    start_over();
    install(SIGHUP, handler, 0);
    if (setpgid(0, 0) != 0) _exit(1);
    put_result("TERMINAL", "read-after-moving-to-foreground", (long)read(terminal, &c, 1));
    tell(report);
    while (caught == 0) pause();
    put("TERMINAL", "signals-after-the-session-leader-ends", order);
    tell(report);
    _exit(0);
}

static void session_leader(const char *name, int report)
{
    int terminal, status;
    pid_t reader;

    if (setsid() == -1) _exit(1);
    if ((terminal = open(name, O_RDWR)) < 0) _exit(1);
    put("TERMINAL", "first-terminal-opened-gets-this-foreground-group",
        tcgetpgrp(terminal) == getpid() ? "process ID of the leader" : "other");
    put("TERMINAL", "dev-tty-opens", yes(open("/dev/tty", O_RDWR) >= 0));
    start_over();
    install(SIGINT, handler, 0);
    tell(report);
    while (caught == 0) pause();
    put("TERMINAL", "signals-after-control-C", order);

    if ((reader = make_child()) == 0) background_reader(terminal, report);
    if (waitpid(reader, &status, WUNTRACED) != reader) _exit(1);
    put_status("TERMINAL", "background-read", status);
    put_result("TERMINAL", "tcsetpgrp", (long)tcsetpgrp(terminal, reader));
    put("TERMINAL", "foreground-group-is-the-reader", yes(tcgetpgrp(terminal) == reader));
    kill(reader, SIGCONT);
    tell(report);
    sleep(3); /* until the reader has read */
    _exit(0);
}

static void test_terminal(void)
{
    int control, up[2], text;
    char *name;
    pid_t child;

    make_pipe(up);
    control = open("/dev/ptmx", O_RDWR | O_NOCTTY);
    if (control < 0 || grantpt(control) != 0 || unlockpt(control) != 0 || (name = ptsname(control)) == NULL) die("terminal");
    if ((child = make_child()) == 0) {
        close(control);
        session_leader(name, up[1]);
    }
    for (text = 0; text < 2; text++) {
        listen_to(up[0]);
        if (write(control, text ? "a\n" : "\003", text ? 2 : 1) < 1) die("write to the terminal");
    }
    listen_to(up[0]);
    if (status_of(child) != 0) die("session leader");
    listen_to(up[0]);
    close(control);
    close(up[0]);
    close(up[1]);
}

/* ---- for the observers ---- */

static void create(const char *name, int number)
{
    char path[40];
    int fd;

    sprintf(path, "%s-%d", name, number);
    if ((fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0666)) < 0) die(path);
    close(fd);
}

static void report_thread(int number, long thread)
{
    char path[40], text[20];
    int fd;

    sprintf(path, "thread-%d", number);
    sprintf(text, "%ld", thread);
    if ((fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0666)) < 0 || write(fd, text, strlen(text)) < 1) die(path);
    close(fd);
}

static void await(const char *name, int number)
{
    struct stat information;
    char path[40];
    int i;

    sprintf(path, "%s-%d", name, number);
    for (i = 0; stat(path, &information) != 0; i++) {
        if (i == 3000) die(path);
        usleep(10000);
    }
}

static struct shared *share(const char *path)
{
    static const char empty[512];
    int fd = open(path, O_RDWR | O_CREAT, 0666);
    void *address;

    if (fd < 0 || write(fd, empty, sizeof empty) != (int)sizeof empty) die(path);
    address = mmap(NULL, sizeof(struct shared), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (address == (void *)-1) die("mmap");
    close(fd);
    return (struct shared *)address;
}

static struct shared *common;
static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t condition = PTHREAD_COND_INITIALIZER;

static void count(int number)
{
    common->handled++;
    (void)number;
}

static void child_for(int kind)
{
    int channel[2], i;
    char c;

    make_pipe(channel);
    install(SIGUSR1, count, 0);
    common->thread = THREAD_ID();
    common->ready = 1;
    switch (kind) {
    case 0: /* computes, makes no calls */
        for (;;) common->spins++;
    case 1: /* waits in NT, not in the server */
        pthread_mutex_lock(&mutex);
        for (;;) pthread_cond_wait(&condition, &mutex);
    case 2: /* waits in the server */
        for (;;) {
            common->spins++;
            if (read(channel[0], &c, 1) != -1 || errno != EINTR) _exit(1);
        }
    default: /* sends the signals to itself */
        while (!common->go) usleep(10000);
        for (i = 0; i < SIGNALS; i++)
            if (kill(getpid(), SIGUSR1) == 0) common->sent++;
        common->ready = 2;
        for (;;) pause();
    }
}

static void wait_until(volatile long *value, long wanted)
{
    int i;

    for (i = 0; *value < wanted; i++) {
        if (i == 3000) die("no progress");
        usleep(1000);
    }
}

static int deliver(void)
{
    static const char *const names[] = { "computing", "waiting-in-NT", "waiting-in-the-server", "sending-to-itself" };
    int kind, status;
    long i, spins;
    pid_t child;
    char text[80];

    for (kind = 0; kind < 4; kind++) {
        common = share("t_shared");
        fflush(stdout);
        if ((child = make_child()) == 0) child_for(kind);
        wait_until(&common->ready, 1);
        usleep(200000);
        report_thread(kind, common->thread);
        create("ready", kind);
        await("go", kind);
        if (kind == 3) {
            common->go = 1;
            wait_until(&common->ready, 2);
        } else for (i = 1; i <= SIGNALS; i++) {
            if (kill(child, SIGUSR1) != 0) die("kill");
            common->sent++;
            wait_until(&common->handled, i);
            spins = common->spins;
            if (kind == 0) wait_until(&common->spins, spins + 1000);
            else usleep(20000); /* time to wait again */
        }
        create("done", kind);
        await("seen", kind);
        if (kill(child, SIGKILL) != 0) die("SIGKILL");
        status = status_of(child);
        sprintf(text, "sent %ld handled %ld ended by signal %d", common->sent, common->handled,
                WIFSIGNALED(status) ? WTERMSIG(status) : 0);
        put("DELIVER", names[kind], text);
        munmap((void *)common, sizeof(struct shared));
        unlink("t_shared");
    }
    return 0;
}

/* One child for each case. The observer opens it, lets it go on and reads its NT exit code. */
static int image(const char *program)
{
    static const char *const names[] = { "exec-then-exit-7", "SIGTERM", "SIGKILL", "fault", "ended-from-outside", "win32-SIGTERM",
                                         "exit-15" };
    char pid[20], parent[20];
    int kind, down[2];
    pid_t child;
    char c;

    for (kind = 0; kind < 7; kind++) {
        make_pipe(down);
        if ((child = make_child()) == 0) {
            close(down[1]);
            if (kind == 5) {
                execl(SYSTEM32 "PING.EXE", "ping", "-n", "30", "127.0.0.1", (char *)NULL);
                _exit(1);
            }
            if (kind == 0 || kind == 3 || kind == 6)
                while (read(down[0], &c, 1) == -1 && errno == EINTR) ;
            if (kind == 0) {
                sprintf(pid, "%ld", (long)getpid());
                sprintf(parent, "%ld", (long)getppid());
                execl(program, program, "after", "replaced", pid, parent, (char *)NULL);
                _exit(1);
            }
            if (kind == 3) *(volatile int *)zero = 1;
            if (kind == 6) exit(15);
            for (;;) pause();
        }
        close(down[0]);
        usleep(500000);
        create("ready", kind);
        await("go", kind);
        if (kind == 0 || kind == 3 || kind == 6) tell(down[1]);
        if (kind == 1 || kind == 5) kill(child, SIGTERM);
        if (kind == 2) kill(child, SIGKILL);
        put_status("IMAGE", names[kind], status_of(child));
        create("done", kind);
        await("seen", kind);
        close(down[1]);
    }
    return 0;
}

static int after(int count_of, char **argument)
{
    if (count_of == 4 && strcmp(argument[0], "check") == 0) return check_after(argument + 1);
    if (count_of == 1 && strcmp(argument[0], "wait") == 0) {
        tell(1);
        listen_to(0);
        return 0;
    }
    if (count_of == 3 && strcmp(argument[0], "replaced") == 0) {
        create("replaced", 0);
        await("end", 0);
        return atol(argument[1]) == (long)getpid() && atol(argument[2]) == (long)getppid() ? 7 : 8;
    }
    if (count_of == 3 && strcmp(argument[0], "t_script") == 0 && strcmp(argument[1], "one") == 0 &&
        strcmp(argument[2], "two") == 0) return 9;
    return 3;
}

int main(int argc, char **argv)
{
    static char path[1024];

    if (argc > 1 && strcmp(argv[1], "after") == 0) return after(argc - 2, argv + 2);
    if (argc == 2 && strcmp(argv[1], "deliver") == 0) return deliver();
    if (argc == 3 && strcmp(argv[1], "image") == 0) return image(argv[2]);
    if (argv[0][0] == '/') strcpy(path, argv[0]);
    else {
        if (getcwd(path, 700) == NULL) die("getcwd");
        strcat(path, "/");
        strcat(path, argv[0]);
    }
    self = path;
    printf("PROBE pointer-bits %d\n", (int)(8 * sizeof(void *)));
    test_signals();
    test_exec();
    test_exit();
    test_sessions();
    test_terminal();
    printf("PROBE finished\n");
    return 0;
}
