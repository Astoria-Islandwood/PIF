/*
 * Observes what SUA does when a C++ exception is not caught, when an exception leaves a function or a destructor that
 * must not throw, and when catch(...) meets a bad memory access. C++98 plus POSIX.
 *
 * usage: ehstate              runs each control in a new process and prints one line for each
 *        ehstate all          the same for all cases
 *        ehstate CASE PIPE    runs one case; it writes each event to the descriptor PIPE
 *
 * STOP_FILE in the environment has to name a file. Once the file exists, no new case starts.
 */
#include <exception>
#include <sys/types.h>
#include <sys/wait.h>
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifndef NO_THROW
#define NO_THROW throw()
#endif
#define EVENTS 16     /* a case that writes more is stopped, so its events always fit into the pipe */
#define OWN_LIMIT 10  /* seconds after which SIGALRM ends a case */
#define LIMIT 20      /* seconds after which the parent ends it */

/* Exit statuses. The number of the case is added, so that each case has its own. */
#define RETURNED 20
#define HANDLER_RAN 40
#define FAULT_HANDLER_RAN 60
#define BROKEN 99

typedef void (*Function)();

static int number, channel, events;

/* The case could not ask its question. The result has to be read as "not valid". */
static void give_up(const char *what)
{
    write(channel, what, strlen(what));
    _exit(BROKEN);
}

static void event(const char *name)
{
    char text[40];

    if (++events > EVENTS) _exit(BROKEN);
    strcpy(text, name);
    strcat(text, "+");
    if (write(channel, text, strlen(text)) != (int)strlen(text)) _exit(BROKEN);
}

static void on_terminate()
{
    event("handler-ran");
#ifdef WRONG_RECORD
    _exit(HANDLER_RAN + number + 1);
#else
    _exit(HANDLER_RAN + number);
#endif
}

/* A signal handler. It uses nothing but write and _exit, and its text and status are ready before the signal. */
static const char fault_text[] = "fault-handler-ran+";
static int fault_status;

extern "C" void on_fault(int)
{
    if (write(channel, fault_text, sizeof fault_text - 1) != (int)sizeof fault_text - 1) _exit(BROKEN);
    _exit(fault_status);
}

static void handle_faults()
{
    struct sigaction action;

    memset(&action, 0, sizeof action);
    action.sa_handler = on_fault;
    fault_status = FAULT_HANDLER_RAN + number;
    if (sigemptyset(&action.sa_mask) != 0 || sigaction(SIGSEGV, &action, 0) != 0) give_up("cannot-set-handler+");
}

struct Guard {
    Guard() {}
    ~Guard()
    {
        event("destroyed");
#ifdef WRONG_RECORD
        event("destroyed");
#endif
    }
};

struct Bomb {
    Bomb() {}
    ~Bomb()
#if __cplusplus >= 201103L
        noexcept(false)
#endif
    {
        event("thrown-again");
        throw 43;
    }
};

static void throw_it()
{
    event("thrown");
    throw 42;
}

static const int *volatile bad_address = (const int *)16;
static volatile int value;

static void read_it()
{
    event("reading");
    value = *bad_address;
    event("was-readable");
}

/* All calls go through volatile pointers. So no compiler can see that a function throws, does not throw, or reads a
   bad address, and none can drop a try block for that reason. */
static Function volatile action = throw_it;

static void call_with_guard()
{
    Guard guard;
    action();
    event("went-on");
}

static Function volatile inner = call_with_guard;

static void call_with_two_guards()
{
    Guard guard;
    inner();
    event("went-on");
}

static void promise_not_to_throw() NO_THROW
{
    inner();
    event("went-on");
}

static void call_with_bomb()
{
    Bomb bomb;
    action();
    event("went-on");
}

static void catch_int(Function volatile function)
{
    try {
        function();
    } catch (int thrown) {
        event(thrown == 42 ? "caught" : "caught-wrong-value");
    }
}

static void catch_all(Function volatile function)
{
    try {
        function();
    } catch (...) {
        event("caught");
    }
}

static Function volatile outer = call_with_two_guards;

static void case_catch_int() { catch_int(outer); }
static void case_catch_all() { catch_all(outer); }

static void case_terminate_handler()
{
    std::set_terminate(on_terminate);
    event("calling");
    std::terminate();
}

static void case_fault()
{
    action = read_it;
    outer();
}

static void case_fault_handler()
{
    handle_faults();
    case_fault();
}

static void case_uncaught_handler()
{
    std::set_terminate(on_terminate);
    outer();
}

static void case_uncaught_default() { outer(); }

extern "C" void *second_thread(void *)
{
    std::set_terminate(on_terminate); /* in some runtimes each thread has a handler of its own */
    outer();
    return 0;
}

static void case_uncaught_thread()
{
    pthread_t thread;

    if (pthread_create(&thread, 0, second_thread, 0) != 0) give_up("cannot-create-thread+");
    if (pthread_join(thread, 0) != 0) give_up("cannot-join-thread+");
}

static void case_terminate_default()
{
    event("calling");
    std::terminate();
}

static void case_throw_spec()
{
    std::set_terminate(on_terminate);
    catch_int(promise_not_to_throw);
}

static void case_throw_in_destructor()
{
    std::set_terminate(on_terminate);
    catch_int(call_with_bomb);
}

static void case_fault_catch_all()
{
    action = read_it;
    catch_all(outer);
}

static void case_fault_catch_all_handler()
{
    handle_faults();
    case_fault_catch_all();
}

static const struct Case {
    const char *kind, *name; /* a wrong control makes the whole measurement invalid */
    Function run;
} cases[] = {
    { "control", "catch-int", case_catch_int },
    { "control", "catch-all", case_catch_all },
    { "control", "terminate-handler", case_terminate_handler },
    { "control", "fault", case_fault },
    { "control", "fault-handler", case_fault_handler },
    { "question", "uncaught-handler", case_uncaught_handler },
    { "question", "uncaught-default", case_uncaught_default },
    { "question", "uncaught-thread", case_uncaught_thread },
    { "question", "terminate-default", case_terminate_default },
    { "question", "throw-spec", case_throw_spec },
    { "question", "throw-in-destructor", case_throw_in_destructor },
    { "question", "fault-catch-all", case_fault_catch_all },
    { "question", "fault-catch-all-handler", case_fault_catch_all_handler }
};
static const int CASES = (int)(sizeof cases / sizeof cases[0]);

static void die(const char *what)
{
    printf("SETUP-FAILED %s errno=%d\n", what, errno);
    exit(2);
}

static void print_end(int which, int status, bool hung)
{
    if (hung)
        printf("hung\n");
    else if (WIFSIGNALED(status))
        printf("signal:%d\n", WTERMSIG(status));
    else if (!WIFEXITED(status))
        printf("unknown-status:%d\n", status);
    else if (WEXITSTATUS(status) == RETURNED + which)
        printf("exit:returned\n");
    else if (WEXITSTATUS(status) == HANDLER_RAN + which)
        printf("exit:handler-ran\n");
    else if (WEXITSTATUS(status) == FAULT_HANDLER_RAN + which)
        printf("exit:fault-handler-ran\n");
    else
        printf("exit:%d\n", (int)WEXITSTATUS(status));
}

static void observe(const char *program, int which)
{
    int ends[2], status = 0, waited, used = 0, count;
    bool hung = false;
    char name[12], descriptor[12], text[1024];
    pid_t child, ended;

    if (pipe(ends) != 0) die("pipe");
    fflush(stdout);
    child = fork();
    if (child < 0) die("fork");
    if (child == 0) {
        close(ends[0]);
        sprintf(name, "%d", which);
        sprintf(descriptor, "%d", ends[1]);
        execl(program, program, name, descriptor, (char *)0);
        channel = ends[1];
        give_up("cannot-start+");
    }
    close(ends[1]);
    for (waited = 0; (ended = waitpid(child, &status, WNOHANG)) == 0; waited++) {
        if (waited == LIMIT * 10) {
            hung = true;
            kill(child, SIGKILL);
            if (waitpid(child, &status, 0) != child) die("waitpid after kill");
            break;
        }
        usleep(100000);
    }
    if (ended < 0) die("waitpid");
    while ((count = (int)read(ends[0], text + used, sizeof text - 1 - used)) > 0) used += count;
    if (count < 0) die("read");
    close(ends[0]);
    text[used > 0 ? used - 1 : 0] = '\0'; /* without the last "+" */
    printf("OBS %s %s %s ", cases[which].kind, cases[which].name, used > 0 ? text : "nothing");
    print_end(which, status, hung);
}

int main(int count, char **arguments)
{
    const char *stop = getenv("STOP_FILE");
    const bool all = count == 2 && strcmp(arguments[1], "all") == 0;

    if (count == 3) {
        number = atoi(arguments[1]);
        channel = atoi(arguments[2]);
        if (number < 0 || number >= CASES) return BROKEN;
        alarm(OWN_LIMIT);
        cases[number].run();
        _exit(RETURNED + number);
    }
    if (!stop || !(count == 1 || all)) {
        printf("USAGE: ehstate [all], with STOP_FILE in the environment\n");
        return 2;
    }
    printf("PROBE pointer-bits %d\n", (int)(sizeof(void *) * 8));
    printf("PROBE long-bits %d\n", (int)(sizeof(long) * 8));
#ifdef _CPPUNWIND
    printf("PROBE unwinding on\n");
#else
    printf("PROBE unwinding off\n");
#endif
    for (int which = 0; which < CASES; which++) {
        if (!all && strcmp(cases[which].kind, "control") != 0) continue;
        if (access(stop, F_OK) == 0) {
            printf("STOPPED before %s\n", cases[which].name);
            return 3;
        }
        observe(arguments[0], which);
    }
    printf("PROBE finished\n");
    return 0;
}
