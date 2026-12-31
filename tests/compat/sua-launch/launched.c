/*
 * Shows how a SUA program looks from inside when Windows starts it. Strict C89 plus POSIX.
 * usage: launched                          records two facts that do not depend on the start
 *        launched DIRECTORY NAME END ...   started by the observer. Writes DIRECTORY/NAME.txt and waits for DIRECTORY/NAME.go.
 *                                          END is "exit" (status 7) or "signal" (SIGTERM). The rest are test arguments
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PAUSES 1500 /* of 20 ms: how long the program waits for the observer */

static const char *yes(int condition)
{
    return condition ? "yes" : "no";
}

static int is_file(const char *directory, const char *name, const char *end)
{
    char path[1100];
    struct stat s;

    sprintf(path, "%s/%s%s", directory, name, end);
    return stat(path, &s) == 0;
}

static int launched(int argc, char **argv)
{
    char path[1100], done[1100], cwd[1100];
    struct stat here, there;
    FILE *f;
    int i;

    if (strlen(argv[1]) + strlen(argv[2]) > 1000)
        return 90;
    sprintf(path, "%s/%s.new", argv[1], argv[2]);
    sprintf(done, "%s/%s.txt", argv[1], argv[2]);
    f = fopen(path, "w");
    if (!f)
        return 91;
    fprintf(f, "OBS standard input is a terminal: %s\n", yes(isatty(0)));
    fprintf(f, "OBS leads its process group: %s\n", yes(getpgrp() == getpid()));
    fprintf(f, "OBS process ID is odd: %s\n", yes(getpid() % 2 == 1));
    fprintf(f, "OBS parent ID: %s\n", getppid() == 1 ? "1" : "another");
    if (!getcwd(cwd, sizeof cwd) || stat(".", &here) != 0 || stat(argv[1], &there) != 0)
        fprintf(f, "OBS directory: errno %d\n", errno);
    else
        fprintf(f, "OBS starts in the directory of the caller: %s\n", yes(here.st_ino == there.st_ino && here.st_dev == there.st_dev));
    fprintf(f, "OBS test arguments: %d", argc - 4);
    for (i = 4; i < argc; i++)
        fprintf(f, " [%s]", argv[i]);
    fprintf(f, "\n");
    if (fclose(f) != 0 || rename(path, done) != 0)
        return 92;
    for (i = 0; !is_file(argv[1], argv[2], ".go"); i++) {
        if (i == PAUSES)
            return 93;
        usleep(20000);
    }
    if (strcmp(argv[3], "signal") == 0) {
        signal(SIGTERM, SIG_DFL);
        kill(getpid(), SIGTERM);
        return 94;
    }
    return 7;
}

int main(int argc, char **argv)
{
    if (argc > 3)
        return launched(argc, argv);
    printf("PROBE pointer-bits %d\n", (int)sizeof(void *) * 8);
    printf("OBS process ID is odd: %s\n", yes(getpid() % 2 == 1));
    printf("OBS leads its process group: %s\n", yes(getpgrp() == getpid()));
    printf("PROBE finished\n");
    return 0;
}
