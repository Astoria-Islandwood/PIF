/*
 * Second struct stat probe. Every call prints its own return value, errno and
 * changed bytes, for each fill pattern separately. Usage:
 *   stat2 cases NAME...     stat, lstat, fstat on each object, then known failures
 *   stat2 edge NAME...      destination that ends at an inaccessible page
 *   stat2 names             the SDK's errno names used in the report
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define BEFORE 256
#define ROOM   488
#define PAGE   65536
static union { double align[8]; unsigned char bytes[BEFORE + ROOM]; } area;
static const unsigned char pattern[] = { 0x00, 0xFF, 0xA5, 0x5A };
static const char *const names[] = { "stat", "lstat", "fstat" };

static int call(int how, const char *path, int fd, void *to)
{
    errno = 0;
    return how == 0 ? stat(path, (struct stat *) to) : how == 1 ? lstat(path, (struct stat *) to)
                                                                : fstat(fd, (struct stat *) to);
}
/* Ranges of bytes that differ from the fill, relative to the destination. */
static void changed(const unsigned char *p, int from, int to, int fill)
{
    int at, end, any = 0;
    printf(" changed");
    for (at = from; at < to; at = end) {
        for (end = at; end < to && (p[end] != fill) == (p[at] != fill); ++end) ;
        if (p[at] != fill) { printf(" %d-%d", at, end - 1); any = 1; }
    }
    if (!any) printf(" none");
}
static void values(const unsigned char *p)
{
    struct stat s;
    memcpy(&s, p, sizeof(s));
    printf(" mode %x ino %lx dev %x rdev %x nlink %u uid %u gid %u size %ld atime %d mtime %d ctime %d blksize %ld blocks %ld"
           " attrs %x info %x", (unsigned) s.st_mode, (unsigned long) s.st_ino, (unsigned) s.st_dev, (unsigned) s.st_rdev,
           (unsigned) s.st_nlink, (unsigned) s.st_uid, (unsigned) s.st_gid, (long) s.st_size, (int) s.st_atime,
           (int) s.st_mtime, (int) s.st_ctime, (long) s.st_blksize, (long) s.st_blocks, (unsigned) s.st_attrs,
           (unsigned) s.st_info);
}
static void show(int how, const char *label, const char *path, int fd)
{
    int i, result, error;
    for (i = 0; i < (int) sizeof(pattern); ++i) {
        memset(area.bytes, pattern[i], sizeof(area.bytes));
        result = call(how, path, fd, area.bytes + BEFORE);
        error = errno;
        printf("CASE %s|%s|%02x| result %d errno %d", names[how], label, pattern[i], result, error);
        changed(area.bytes + BEFORE, -BEFORE, ROOM, pattern[i]);
        if (result == 0) values(area.bytes + BEFORE);
        printf("\n");
    }
}
static void cases(int count, char **list)
{
    static char longname[5000];
    int i, fd;
    for (i = 0; i < count; ++i) {
        show(0, list[i], list[i], -1);
        show(1, list[i], list[i], -1);
        if ((fd = open(list[i], O_RDONLY)) < 0) { printf("NOTOPEN %s errno %d\n", list[i], errno); continue; }
        show(2, list[i], NULL, fd);
        close(fd);
    }
    memset(longname, 'a', sizeof(longname) - 1);
    for (i = 0; i < 2; ++i) {
        show(i, "missing", "missing", -1);
        show(i, "file/below", "f21/below", -1);
        show(i, "null path", NULL, -1);
        show(i, "empty path", "", -1);
        show(i, "long path", longname, -1);
    }
    show(2, "descriptor -1", NULL, -1);
    show(2, "descriptor 200", NULL, 200);
    fd = open("f21", O_RDONLY);
    for (i = 0; i < 3; ++i) {
        int result = call(i, "f21", fd, NULL);
        printf("NULLBUF %s result %d errno %d\n", names[i], result, errno);
    }
    close(fd);
}

/* A child touches one byte; the parent reports the signal that ended it, or 0. */
static int touch(volatile unsigned char *p, int write_it)
{
    int status;
    pid_t child;
    fflush(stdout);
    child = fork();
    if (child == 0) { if (write_it) *p = 1; else (void) *p; _exit(0); }
    if (child < 0 || waitpid(child, &status, 0) != child) return -1;
    return WIFSIGNALED(status) ? WTERMSIG(status) : 0;
}
static void edge(const char *path)
{
    static const int more[] = { 96, 128, 160, 200, 224, 228, 231, 232 };
    int fd = open(path, O_RDONLY), pages = open("pages", O_RDWR | O_CREAT, 0600), n, limit, how, fill;
    unsigned char *map, *guard;
    lseek(pages, 4 * PAGE - 1, SEEK_SET);
    write(pages, "", 1);
    map = (unsigned char *) mmap(0, 4 * PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE, pages, 0);
    if (fd < 0 || map == (unsigned char *) MAP_FAILED) { printf("EDGEFAIL %s errno %d\n", path, errno); return; }
    guard = map + 2 * PAGE;
    if (mprotect(guard, 2 * PAGE, PROT_NONE) != 0) { printf("EDGEFAIL %s mprotect errno %d\n", path, errno); return; }
    printf("PROTECT %s before: read signal %d write signal %d; after: read signal %d write signal %d\n", path,
           touch(guard - 1, 0), touch(guard - 1, 1), touch(guard, 0), touch(guard, 1));
    for (n = 0; n <= 22 + (int) (sizeof(more) / sizeof(more[0])); ++n) {
        limit = n <= 22 ? 4 * n : more[n - 23];
        for (how = 0; how < 3; ++how)
            for (fill = 0xA5; fill >= 0x5A; fill -= 0x4B) {
                unsigned char *to = guard - limit;
                int result, error;
                memset(map, fill, 2 * PAGE);
                result = call(how, path, fd, to);
                error = errno;
                printf("EDGE %s|%s|%d|%02x| align8 %d result %d errno %d", names[how], path, limit, fill,
                       limit % 8 == 0, result, error);
                changed(to, -BEFORE, limit, fill);
                printf("\n");
            }
    }
    munmap(map, 4 * PAGE);
    close(fd);
    close(pages);
}

int main(int argc, char **argv)
{
    int i;
    if (argc > 2 && strcmp(argv[1], "cases") == 0) {
        printf("PROGRAM sizeof long %d struct stat %d\n", (int) sizeof(long), (int) sizeof(struct stat));
        cases(argc - 2, argv + 2);
    } else if (argc > 2 && strcmp(argv[1], "edge") == 0) {
        for (i = 2; i < argc; ++i) edge(argv[i]);
    } else {
        printf("NAMES ENOENT %d EBADF %d EFAULT %d ENOTDIR %d ENAMETOOLONG %d ELOOP %d EOVERFLOW ", ENOENT, EBADF, EFAULT,
               ENOTDIR, ENAMETOOLONG, ELOOP);
#ifdef EOVERFLOW
        printf("%d\n", EOVERFLOW);
#else
        printf("undefined\n");
#endif
    }
    puts("PROGRAM finished");
    return 0;
}
