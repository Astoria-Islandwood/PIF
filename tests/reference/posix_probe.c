/*
 * PIF reference probe for the M0.4 calls: uname, getpid, getppid, getuid,
 * getenv, open, read, write, close, pipe and stat.
 *
 * Strict C89, so that the historical SUA compilers accept it.
 * Output is one "name=value" record per line. Values that differ from run to
 * run, or that identify the machine or user, are reduced to a property such as
 * "positive" or a length, so logs can be compared and shared.
 *
 * The probe records behaviour. It does not judge it: only a failure to set up
 * an experiment gives a non-zero exit status.
 *
 * Usage: PIF_PROBE=expected ./posix_probe      (in a writable directory)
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

#define PROBE_FILE "pif_probe.tmp"
#define MISSING_FILE "pif_probe.missing"

static int setup_failures = 0;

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

static void probe_files(void)
{
    static const char text[] = "pif-probe";
    const long length = (long) sizeof(text) - 1;
    char buffer[32];
    struct stat info;
    mode_t old_mask;
    int fd;
    int other;
    long result;

    if (unlink(PROBE_FILE) == -1 && errno != ENOENT) {
        setup_failed("unlink");
        return;
    }

    errno = 0;
    fd = open(MISSING_FILE, O_RDONLY);
    put_result("open.missing", (long) fd, errno);

    old_mask = umask(022);
    fd = open(PROBE_FILE, O_WRONLY | O_CREAT | O_EXCL, 0644);
    umask(old_mask);
    if (fd == -1) {
        setup_failed("create");
        return;
    }
    put_long("open.create.fd", (long) fd);

    errno = 0;
    other = open(PROBE_FILE, O_WRONLY | O_CREAT | O_EXCL, 0644);
    put_result("open.exclusive_existing", (long) other, errno);

    errno = 0;
    result = (long) write(fd, text, (size_t) length);
    put_result("write.file", result, errno);
    errno = 0;
    result = (long) read(fd, buffer, sizeof(buffer));
    put_result("read.write_only_fd", result, errno);
    errno = 0;
    result = (long) close(fd);
    put_result("close.first", result, errno);
    errno = 0;
    result = (long) close(fd);
    put_result("close.second", result, errno);
    errno = 0;
    result = (long) write(fd, text, (size_t) length);
    put_result("write.closed_fd", result, errno);

    fd = open(PROBE_FILE, O_RDONLY);
    if (fd == -1) {
        setup_failed("reopen");
        return;
    }
    errno = 0;
    result = (long) read(fd, buffer, sizeof(buffer));
    put_result("read.file", result, errno);
    put_text("read.file.matches",
             result == length && memcmp(buffer, text, (size_t) length) == 0 ? "yes" : "no");
    errno = 0;
    result = (long) read(fd, buffer, sizeof(buffer));
    put_result("read.end_of_file", result, errno);
    close(fd);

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
    errno = 0;
    result = (long) stat(".", &info);
    put_result("stat.directory", result, errno);
    if (result == 0)
        put_text("stat.directory.is_directory", S_ISDIR(info.st_mode) ? "yes" : "no");
    errno = 0;
    result = (long) stat(MISSING_FILE, &info);
    put_result("stat.missing", result, errno);

    if (unlink(PROBE_FILE) == -1)
        setup_failed("cleanup");
}

static void probe_pipe(void)
{
    char buffer[8];
    int ends[2];
    long result;

    if (pipe(ends) == -1) {
        setup_failed("pipe");
        return;
    }
    put_text("pipe.distinct_fds", ends[0] != ends[1] ? "yes" : "no");
    errno = 0;
    result = (long) write(ends[1], "abc", 3);
    put_result("pipe.write", result, errno);
    errno = 0;
    result = (long) read(ends[0], buffer, sizeof(buffer));
    put_result("pipe.read", result, errno);
    put_text("pipe.read.matches", result == 3 && memcmp(buffer, "abc", 3) == 0 ? "yes" : "no");
    close(ends[1]);
    errno = 0;
    result = (long) read(ends[0], buffer, sizeof(buffer));
    put_result("pipe.read_no_writers", result, errno);
    close(ends[0]);

    if (pipe(ends) == -1 || signal(SIGPIPE, SIG_IGN) == SIG_ERR) {
        setup_failed("broken_pipe");
        return;
    }
    close(ends[0]);
    errno = 0;
    result = (long) write(ends[1], "abc", 3);
    put_result("pipe.write_no_readers", result, errno);
    close(ends[1]);
}

int main(void)
{
    put_text("probe.version", "2");
    probe_types();
    probe_identity();
    probe_files();
    probe_pipe();
    put_long("probe.setup_failures", (long) setup_failures);
    return setup_failures == 0 ? 0 : 1;
}
