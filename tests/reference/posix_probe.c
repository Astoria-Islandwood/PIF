/*
 * PIF reference probe for the M0.4 calls: uname, getpid, getppid, getuid,
 * getenv, open, read, write, close, pipe and stat.
 *
 * Strict C89, so that the historical SUA compilers accept it.
 * Output is one "name=value" record per line. Values that differ from run to
 * run, or that identify the machine or user, are reduced to a property such as
 * "positive" or a length, so logs can be compared and shared.
 *
 * The probe records behaviour. It does not judge it: exit status 0 means that
 * every experiment could be set up, not that every result was as expected.
 * Compare the output with the files in expected/.
 *
 *   exit 0  all observations were made
 *   exit 1  an experiment could not be set up; see the "setup." records
 *   exit 2  the watchdog ended a call that blocked; see "probe.timeout"
 *
 * File experiments run in a new directory that the probe creates below the
 * current one. Only that directory and the file made in it are ever removed.
 *
 * Usage: PIF_PROBE=expected ./posix_probe      (in a writable NTFS directory)
 *
 * PIF_PROBE_FAULT=name injects one fault to test the probe itself. The names
 * are listed at the calls to fault(). Such a run always prints "probe.fault",
 * so its output cannot be mistaken for a reference result.
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Identifies the set of records. Change it only when the records change. */
#define RECORD_VERSION "2"

#define PROBE_FILE "probe.tmp"
#define MISSING_FILE "missing"
#define TIME_LIMIT_SECONDS 20
#define FAULT_TIME_LIMIT_SECONDS 3

static int setup_failures = 0;
static const char *fault_name = NULL;
static char private_directory[64];

/* Read by the watchdog handler to decide what it may remove. */
static volatile sig_atomic_t inside_directory = 0;
static volatile sig_atomic_t file_created = 0;

static void put_long(const char *name, long value)
{
    printf("%s=%ld\n", name, value);
}

static void put_text(const char *name, const char *value)
{
    printf("%s=%s\n", name, value);
}

/*
 * Records a call's result, and errno only when the call failed.
 * Make the call in an earlier statement: C does not define whether an errno
 * argument would be read before or after a call in the same argument list.
 */
static void put_result(const char *name, long result, int error)
{
    if (result == -1)
        printf("%s=-1 errno=%d (%s)\n", name, error, strerror(error));
    else
        printf("%s=%ld\n", name, result);
}

static void setup_failed(const char *what)
{
    printf("setup.%s=failed errno=%d\n", what, errno);
    ++setup_failures;
}

/* The named observations were not made, because a prerequisite failed. */
static void not_observed(const char *what)
{
    printf("setup.%s=not observed\n", what);
    ++setup_failures;
}

static int fault(const char *name)
{
    return fault_name != NULL && strcmp(fault_name, name) == 0;
}

/* Uses only functions that POSIX allows in a signal handler. */
static void on_timeout(int signal_number)
{
    static const char message[] = "probe.timeout=a call blocked\n";
    long ignored;

    (void) signal_number;
    ignored = (long) write(STDOUT_FILENO, message, sizeof(message) - 1);
    (void) ignored;
    if (inside_directory) {
        if (file_created)
            unlink(PROBE_FILE);
        if (chdir("..") == 0)
            rmdir(private_directory);
    }
    _exit(2);
}

static int enter_private_directory(void)
{
    int attempt;

    for (attempt = 0; attempt < 100; ++attempt) {
        sprintf(private_directory, "pif_probe.%ld.%d", (long) getpid(), attempt);
        if (mkdir(private_directory, 0700) == 0) {
            if (chdir(private_directory) == 0) {
                inside_directory = 1;
                return 1;
            }
            setup_failed("enter_directory");
            rmdir(private_directory);
            return 0;
        }
        if (errno != EEXIST)
            break;
    }
    setup_failed("create_directory");
    return 0;
}

static void leave_private_directory(void)
{
    if (file_created) {
        if (unlink(PROBE_FILE) == -1)
            setup_failed("remove_file");
        file_created = 0;
    }
    inside_directory = 0;
    if (chdir("..") == -1 || rmdir(private_directory) == -1)
        setup_failed("remove_directory");
}

static void probe_types(void)
{
    put_long("sizeof.int", (long) sizeof(int));
    put_long("sizeof.long", (long) sizeof(long));
    put_long("sizeof.pointer", (long) sizeof(void *));
    put_long("sizeof.size_t", (long) sizeof(size_t));
    put_long("sizeof.pid_t", (long) sizeof(pid_t));
    put_long("sizeof.uid_t", (long) sizeof(uid_t));
    put_long("sizeof.mode_t", (long) sizeof(mode_t));
    put_long("sizeof.off_t", (long) sizeof(off_t));
    put_long("sizeof.ino_t", (long) sizeof(ino_t));
    put_long("sizeof.struct_stat", (long) sizeof(struct stat));
    put_long("errno.ENOENT", (long) ENOENT);
    put_long("errno.EBADF", (long) EBADF);
    put_long("errno.EEXIST", (long) EEXIST);
    put_long("errno.EPIPE", (long) EPIPE);
}

static void probe_identity(void)
{
    struct utsname names;
    pid_t child;
    pid_t parent = getpid();
    const char *value;
    int result;
    int status = 0;

    errno = 0;
    result = uname(&names);
    put_result("uname.negative", result < 0 ? -1L : 0L, errno);
    if (result >= 0) {
        put_text("uname.sysname", names.sysname);
        put_text("uname.release", names.release);
        put_text("uname.version", names.version);
        put_text("uname.machine", names.machine);
        put_long("uname.nodename.length", (long) strlen(names.nodename));
    }

    put_text("getpid.positive", parent > 0 ? "yes" : "no");
    put_text("getpid.stable", parent == getpid() ? "yes" : "no");
    put_text("getppid.positive", getppid() > 0 ? "yes" : "no");
    put_text("getuid.zero", getuid() == 0 ? "yes" : "no");
    put_text("getuid.equals_geteuid", getuid() == geteuid() ? "yes" : "no");

    value = getenv("PIF_PROBE");
    put_text("getenv.PIF_PROBE", value ? value : "(null)");
    value = getenv("PIF_PROBE_NEVER_SET");
    put_text("getenv.unset", value ? value : "(null)");

    /* The child reports only through its exit status, so output is not duplicated. */
    fflush(stdout);
    child = fork();
    if (child == 0)
        _exit((getppid() == parent ? 1 : 0) | (getpid() != parent ? 2 : 0));
    if (child == -1 || waitpid(child, &status, 0) != child) {
        setup_failed("fork");
        return;
    }
    put_text("fork.exited", WIFEXITED(status) ? "yes" : "no");
    if (WIFEXITED(status)) {
        put_text("fork.child_getppid_is_parent", (WEXITSTATUS(status) & 1) ? "yes" : "no");
        put_text("fork.child_getpid_differs", (WEXITSTATUS(status) & 2) ? "yes" : "no");
    }
}

/* Creates and writes the test file. Returns 1 if it holds the expected text. */
static int probe_new_file(const char *text, long length)
{
    char buffer[32];
    mode_t old_mask;
    int fd;
    int other;
    long result;
    long written;

    old_mask = umask(022);
    fd = open(PROBE_FILE, O_WRONLY | O_CREAT | O_EXCL, 0644);
    umask(old_mask);
    if (fd == -1) {
        setup_failed("create_file");
        return 0;
    }
    file_created = 1;
    put_long("open.create.fd", (long) fd);

    errno = 0;
    other = open(PROBE_FILE, O_WRONLY | O_CREAT | O_EXCL, 0644);
    put_result("open.exclusive_existing", (long) other, errno);
    if (other != -1)
        close(other);

    errno = 0;
    written = (long) write(fd, text, (size_t) length);
    put_result("write.file", written, errno);
    errno = 0;
    result = (long) read(fd, buffer, sizeof(buffer));
    put_result("read.write_only_fd", result, errno);

    errno = 0;
    result = (long) close(fd);
    put_result("close.first", result, errno);
    if (result == -1) {
        not_observed("closed_descriptor");
        return written == length;
    }
    errno = 0;
    result = (long) close(fd);
    put_result("close.second", result, errno);
    errno = 0;
    result = (long) write(fd, text, (size_t) length);
    put_result("write.closed_fd", result, errno);
    return written == length;
}

static void probe_read_back(const char *text, long length)
{
    char buffer[32];
    int fd;
    long result;

    fd = open(PROBE_FILE, O_RDONLY);
    if (fd == -1) {
        setup_failed("reopen_file");
        return;
    }
    errno = 0;
    result = (long) read(fd, buffer, sizeof(buffer));
    put_result("read.file", result, errno);
    put_text("read.file.matches",
             result == length && memcmp(buffer, text, (size_t) length) == 0 ? "yes" : "no");
    if (result == length) {
        errno = 0;
        result = (long) read(fd, buffer, sizeof(buffer));
        put_result("read.end_of_file", result, errno);
    } else {
        not_observed("end_of_file");
    }
    if (close(fd) == -1)
        setup_failed("close_file");
}

static void probe_files(void)
{
    static const char text[] = "pif-probe";
    const long length = (long) sizeof(text) - 1;
    struct stat info;
    int fd;
    long result;

    errno = 0;
    fd = open(MISSING_FILE, O_RDONLY);
    put_result("open.missing", (long) fd, errno);
    if (fd != -1)
        close(fd);

    if (probe_new_file(text, length))
        probe_read_back(text, length);
    else
        not_observed("read_back");

    if (file_created) {
        errno = 0;
        result = (long) stat(PROBE_FILE, &info);
        put_result("stat.file", result, errno);
        if (result == 0) {
            printf("stat.file.permissions=%04lo\n", (unsigned long) (info.st_mode & 07777));
            put_text("stat.file.is_regular", S_ISREG(info.st_mode) ? "yes" : "no");
            put_long("stat.file.size", (long) info.st_size);
            put_long("stat.file.links", (long) info.st_nlink);
            put_text("stat.file.inode_nonzero", info.st_ino != 0 ? "yes" : "no");
            put_text("stat.file.owner_is_caller", info.st_uid == getuid() ? "yes" : "no");
        }
    }
    errno = 0;
    result = (long) stat(".", &info);
    put_result("stat.directory", result, errno);
    if (result == 0)
        put_text("stat.directory.is_directory", S_ISDIR(info.st_mode) ? "yes" : "no");
    errno = 0;
    result = (long) stat(MISSING_FILE, &info);
    put_result("stat.missing", result, errno);
}

/* write() and close() for the pipe experiments, with the injectable faults. */
static long pipe_write(int fd, const char *data, long length)
{
    if (fault("pipe-write-fails")) {
        errno = EBADF;
        return -1;
    }
    if (fault("pipe-write-zero"))
        return 0;
    return (long) write(fd, data, (size_t) length);
}

static int pipe_close(int fd, const char *fault_to_inject)
{
    if (fault(fault_to_inject)) {
        errno = EIO;
        return -1;
    }
    return close(fd);
}

static void close_open_ends(const int *ends)
{
    if (ends[0] != -1)
        close(ends[0]);
    if (ends[1] != -1)
        close(ends[1]);
}

/*
 * A read from an empty pipe blocks while any writer is open, including our
 * own. So each step runs only if the one before it left the pipe in the state
 * that it needs.
 */
static void probe_pipe_transfer(void)
{
    char buffer[8];
    int ends[2];
    long result;

    if (pipe(ends) == -1) {
        setup_failed("pipe");
        return;
    }
    put_text("pipe.distinct_fds", ends[0] != ends[1] ? "yes" : "no");
    if (fault("stall"))
        result = (long) read(ends[0], buffer, sizeof(buffer));

    errno = 0;
    result = pipe_write(ends[1], "abc", 3);
    put_result("pipe.write", result, errno);
    if (result != 3) {
        not_observed("pipe_read");
        close_open_ends(ends);
        return;
    }
    errno = 0;
    result = (long) read(ends[0], buffer, sizeof(buffer));
    put_result("pipe.read", result, errno);
    put_text("pipe.read.matches", result == 3 && memcmp(buffer, "abc", 3) == 0 ? "yes" : "no");

    if (pipe_close(ends[1], "pipe-close-writer-fails") == -1) {
        setup_failed("close_writer");
        not_observed("pipe_read_no_writers");
        close_open_ends(ends);
        return;
    }
    ends[1] = -1;
    errno = 0;
    result = (long) read(ends[0], buffer, sizeof(buffer));
    put_result("pipe.read_no_writers", result, errno);
    close_open_ends(ends);
}

static void probe_broken_pipe(void)
{
    void (*old_handler)(int);
    int ends[2];
    long result;

    old_handler = signal(SIGPIPE, SIG_IGN);
    if (old_handler == SIG_ERR) {
        setup_failed("ignore_sigpipe");
        return;
    }
    if (pipe(ends) == -1) {
        setup_failed("broken_pipe");
    } else {
        if (pipe_close(ends[0], "pipe-close-reader-fails") == -1) {
            setup_failed("close_reader");
            not_observed("pipe_write_no_readers");
        } else {
            ends[0] = -1;
            errno = 0;
            result = (long) write(ends[1], "abc", 3);
            put_result("pipe.write_no_readers", result, errno);
        }
        close_open_ends(ends);
    }
    signal(SIGPIPE, old_handler);
}

int main(void)
{
    /* Unbuffered, so that no record is lost if the watchdog ends the run. */
    setvbuf(stdout, NULL, _IONBF, 0);
    fault_name = getenv("PIF_PROBE_FAULT");

    put_text("probe.version", RECORD_VERSION);
    if (fault_name != NULL)
        put_text("probe.fault", fault_name);
    if (signal(SIGALRM, on_timeout) == SIG_ERR) {
        setup_failed("watchdog");
        return 1;
    }
    alarm(fault_name != NULL ? FAULT_TIME_LIMIT_SECONDS : TIME_LIMIT_SECONDS);

    probe_types();
    probe_identity();
    if (enter_private_directory()) {
        probe_files();
        leave_private_directory();
    } else {
        not_observed("files");
    }
    probe_pipe_transfer();
    probe_broken_pipe();

    alarm(0);
    put_long("probe.setup_failures", (long) setup_failures);
    return setup_failures == 0 ? 0 : 1;
}
