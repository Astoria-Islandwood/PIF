/* Starts the program with subsystem 7, lets it fork, and checks what the processes report against what Windows says about them.
   It resumes each new process, as the server of SUA does. All processes are in a job that ends with the test. */
#include <windows.h>
#include <winternl.h>
#include <tlhelp32.h>
#include <bcrypt.h>
#include <stdio.h>
#include "fork.h"

#define LIMIT_MS 5000                   /* for each report and each end of a process */
#define MORE_FORKS 19

NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);

static const char *const memory_names[MEMORY_KINDS] = { "static data", "stack", "pages", "heap", "shared memory" };
static HANDLE to_program, from_program, program;

typedef struct {
    REQUEST request;
    HANDLE child;
    ULONG child_id;
    REPORT from_child;
} ROUND;

static __declspec(noreturn) void die(const char *what)
{
    DWORD error = GetLastError(), code = 0;

    GetExitCodeProcess(program, &code);
    printf("%s failed: error %lu, exit code of the program 0x%lX\n", what, error, code);
    ExitProcess(1);
}

static void random_bytes(void *to, ULONG length)
{
    if (BCryptGenRandom(NULL, to, length, BCRYPT_USE_SYSTEM_PREFERRED_RNG) < 0)
        die("random bytes");
}

static void read_report(REPORT *report, ULONG kind, const char *what)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;
    DWORD waiting, bytes;

    for (;;) {
        if (!PeekNamedPipe(from_program, NULL, 0, NULL, &waiting, NULL))
            die(what);
        if (waiting >= sizeof *report)
            break;
        if (GetTickCount64() >= end) {
            SetLastError(WAIT_TIMEOUT);
            die(what);
        }
        Sleep(1);
    }
    if (!ReadFile(from_program, report, sizeof *report, &bytes, NULL) || bytes != sizeof *report)
        die(what);
    if (report->kind != kind) {
        printf("%s: a report of kind %lu came, status 0x%lX\n", what, report->kind, (ULONG)report->status);
        ExitProcess(1);
    }
}

static void send_to_program(const void *data, DWORD length)
{
    DWORD bytes;

    if (!WriteFile(to_program, data, length, &bytes, NULL) || bytes != length)
        die("request");
}

static HANDLE copy_into(HANDLE process, HANDLE handle)
{
    HANDLE copy;

    if (!DuplicateHandle(GetCurrentProcess(), handle, process, &copy, 0, TRUE, DUPLICATE_SAME_ACCESS | DUPLICATE_CLOSE_SOURCE))
        die("copy of a handle into the program");
    return copy;
}

static HANDLE copy_from(HANDLE process, HANDLE handle)
{
    HANDLE copy;

    if (!DuplicateHandle(process, handle, GetCurrentProcess(), &copy, 0, FALSE, DUPLICATE_SAME_ACCESS))
        die("copy of a handle from the program");
    return copy;
}

static DWORD parent_of(DWORD process_id)
{
    PROCESSENTRY32W entry = { sizeof entry };
    HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    DWORD parent = 0;
    BOOL more;

    for (more = Process32FirstW(all, &entry); more; more = Process32NextW(all, &entry))
        if (entry.th32ProcessID == process_id)
            parent = entry.th32ParentProcessID;
    CloseHandle(all);
    return parent;
}

static DWORD exit_code_of(HANDLE process)
{
    DWORD code;

    if (WaitForSingleObject(process, LIMIT_MS) != WAIT_OBJECT_0) {
        SetLastError(WAIT_TIMEOUT);
        die("end of a process");
    }
    GetExitCodeProcess(process, &code);
    return code;
}

static DWORD handles_of(HANDLE process)
{
    DWORD count;

    if (!GetProcessHandleCount(process, &count))
        die("handle count");
    return count;
}

static const char *whose(ULONGLONG found, ULONGLONG value)
{
    return found == value ? "the old value" : found == (value ^ PARENT_MARK) ? "the change of the parent" :
        found == (value ^ CHILD_MARK) ? "the change of the child" : found == (value ^ PARENT_MARK ^ CHILD_MARK) ? "both changes" : "SOMETHING ELSE";
}

/* One fork, up to the report of the new process. If "show" is set, every result is printed, else only the wrong ones. */
static BOOL start_fork(HANDLE caller, ULONG kind, BOOL show, ROUND *round)
{
    REQUEST *request = &round->request;
    HANDLE pipe[4], memory, thread;
    REPORT forked;
    DWORD suspended, parent;
    BOOL right;

    memset(round, 0, sizeof *round);
    request->kind = kind;
    random_bytes(&request->value, sizeof request->value);
    random_bytes(&request->message, sizeof request->message);
    request->exit_code = CODE_FROM(request->message);
    memory = CreateFileMappingW(INVALID_HANDLE_VALUE, NULL, PAGE_READWRITE, 0, 4096, NULL);
    if (!memory || !CreatePipe(&pipe[0], &pipe[1], NULL, 0) || !CreatePipe(&pipe[2], &pipe[3], NULL, 0))
        die("pipes and memory");
    request->read_down = copy_into(caller, pipe[0]);
    request->write_down = copy_into(caller, pipe[1]);
    request->read_up = copy_into(caller, pipe[2]);
    request->write_up = copy_into(caller, pipe[3]);
    request->memory = copy_into(caller, memory);
    send_to_program(request, sizeof *request);

    read_report(&forked, FORKED, "report about the fork");
    if (forked.status < 0) {
        printf("fork: the call returned 0x%lX\n", (ULONG)forked.status);
        ExitProcess(1);
    }
    round->child = copy_from(caller, forked.process);
    thread = copy_from(caller, forked.thread);
    round->child_id = GetProcessId(round->child);
    parent = parent_of(round->child_id);
    suspended = ResumeThread(thread);
    CloseHandle(thread);
    read_report(&round->from_child, FROM_CHILD, "report of the new process");

    right = forked.status == 0 && round->from_child.status == 0x129;
    if (show || !right)
        printf("the call returned 0x%lX in the parent and 0x%lX in the child\n", (ULONG)forked.status, (ULONG)round->from_child.status);
    if (show || forked.subsystem != 7 || suspended != 1) {
        printf("Windows says: subsystem %lu, suspended %lu time\n", forked.subsystem, suspended);
        right = right && forked.subsystem == 7 && suspended == 1;
    }
    if (show || parent != GetProcessId(caller) || round->from_child.process_id != round->child_id || forked.process_id != parent) {
        printf("the new process is %s, its parent is %s\n", round->from_child.process_id == round->child_id &&
            round->child_id != forked.process_id ? "another one" : "WRONG", parent == GetProcessId(caller) && forked.process_id == parent ?
            "the caller" : "WRONG");
        right = right && parent == GetProcessId(caller) && round->from_child.process_id == round->child_id && forked.process_id == parent;
    }
    if (show || round->from_child.message != request->message) {
        printf("message from parent to child: %s\n", round->from_child.message == request->message ? "arrived" : "WRONG");
        right = right && round->from_child.message == request->message;
    }
    return right;
}

/* The rest of a fork. "from_parent" is NULL if the caller did not wait for the new process. */
static BOOL end_fork(ROUND *round, const REPORT *from_parent, BOOL show)
{
    const REPORT *child = &round->from_child;
    ULONGLONG value = round->request.value;
    DWORD code = exit_code_of(round->child);
    BOOL right = code == round->request.exit_code && (!from_parent || from_parent->child_exit_code == code), good;
    int i;

    for (i = 0; i < MEMORY_KINDS; i++) {
        /* The parent makes its change while the child is still suspended. So the child finds it only in shared memory. */
        good = i == SHARED ?
            child->before[i] == (value ^ PARENT_MARK) && child->after[i] == (value ^ PARENT_MARK ^ CHILD_MARK) &&
                (!from_parent || from_parent->after[i] == (value ^ PARENT_MARK ^ CHILD_MARK)) :
            child->before[i] == value && child->after[i] == (value ^ CHILD_MARK) &&
                (!from_parent || from_parent->after[i] == (value ^ PARENT_MARK));
        if (show || !good) {
            printf("%s: the child finds %s, later has %s", memory_names[i], whose(child->before[i], value), whose(child->after[i], value));
            if (from_parent)
                printf("; the parent has %s", whose(from_parent->after[i], value));
            printf("\n");
        }
        right = right && good;
    }
    if (show || code != round->request.exit_code || (from_parent && from_parent->child_exit_code != code))
        printf("exit code of the child: %s for the test, %s for the parent\n", code == round->request.exit_code ? "right" : "WRONG",
            !from_parent ? "not asked" : from_parent->child_exit_code == code ? "right" : "WRONG");
    CloseHandle(round->child);
    return right;
}

static BOOL whole_fork(HANDLE caller, BOOL show)
{
    ROUND round;
    REPORT from_parent;
    BOOL right = start_fork(caller, FORK, show, &round);

    read_report(&from_parent, FROM_PARENT, "report of the parent");
    return end_fork(&round, &from_parent, show) && right;
}

static void start_program(void)
{
    WCHAR path[MAX_PATH], native[MAX_PATH + 8], line[MAX_PATH + 64];
    UNICODE_STRING image, dos_image, command;
    HANDLE input, output;
    CREATED created = { 0 };
    PVOID parameters;
    REPORT ready;
    NTSTATUS status;

    if (!CreatePipe(&input, &to_program, NULL, 0) || !CreatePipe(&from_program, &output, NULL, 0) ||
        !SetHandleInformation(input, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) ||
        !SetHandleInformation(output, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) || !GetModuleFileNameW(NULL, path, MAX_PATH))
        die("start");
    wcscpy_s(wcsrchr(path, L'\\') + 1, 20, L"program.exe");
    swprintf_s(native, ARRAYSIZE(native), L"\\??\\%ls", path);
    swprintf_s(line, ARRAYSIZE(line), L"\"%ls\" %016llx %016llx", path, (ULONGLONG)(ULONG_PTR)input, (ULONGLONG)(ULONG_PTR)output);
    RtlInitUnicodeString(&image, native);
    RtlInitUnicodeString(&dos_image, path);
    RtlInitUnicodeString(&command, line);
    status = RtlCreateProcessParameters(&parameters, &dos_image, NULL, NULL, &command, NULL, NULL, NULL, NULL, NULL);
    if (status >= 0)
        status = RtlCreateUserProcess(&image, 0, parameters, NULL, NULL, NULL, TRUE, NULL, NULL, &created);
    if (status < 0) {
        printf("program: not started, status 0x%lX\n", (ULONG)status);
        ExitProcess(1);
    }
    program = created.process;
    CloseHandle(input);
    CloseHandle(output);
    ResumeThread(created.thread);
    CloseHandle(created.thread);
    read_report(&ready, READY, "first report of the program");
    printf("program: Windows says subsystem %lu. The program says subsystem %lu, version %lu.%lu\n", created.subsystem, ready.subsystem,
        ready.major, ready.minor);
}

int main(void)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION in_job;
    HANDLE job = CreateJobObjectW(NULL, NULL);
    REQUEST end = { END };
    ROUND outer, inner, last;
    REPORT inner_parent, outer_parent, orphan;
    ULONGLONG number;
    DWORD handles, i, right = 0;
    BOOL good, alive, returned;

    setvbuf(stdout, NULL, _IONBF, 0);
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS;
    limits.BasicLimitInformation.ActiveProcessLimit = 4;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()))
        die("job");
    start_program();
    handles = handles_of(program);

    printf("\n1. one fork\n");
    whole_fork(program, TRUE);
    printf("handles of the program: %ld more than before\n", (long)(handles_of(program) - handles));

    printf("\n2. more forks of the same program\n");
    for (i = 0; i < MORE_FORKS; i++)
        right += whole_fork(program, FALSE) && handles_of(program) == handles;
    printf("%lu of %d right, with as many handles as before the first\n", right, MORE_FORKS);

    printf("\n3. the new process forks too\n");
    good = start_fork(program, FORK_AND_STAY, FALSE, &outer);
    good = start_fork(outer.child, FORK, FALSE, &inner) && good;
    read_report(&inner_parent, FROM_PARENT, "report of the process between");
    good = end_fork(&inner, &inner_parent, FALSE) && good;
    good = inner_parent.process_id == outer.child_id && good;
    end.exit_code = outer.request.exit_code;
    send_to_program(&end, sizeof end);
    read_report(&outer_parent, FROM_PARENT, "report of the first process");
    good = end_fork(&outer, &outer_parent, FALSE) && good;
    printf("three generations: %s\n", good ? "right" : "WRONG");

    printf("\n4. the parent ends first\n");
    good = start_fork(program, FORK_AND_LEAVE, FALSE, &last);
    good = exit_code_of(program) == 0 && good;
    /* From here on, the parent has ended. The child gets a number that did not exist before. So whatever it does with it, it does alone. */
    alive = WaitForSingleObject(last.child, 0) == WAIT_TIMEOUT;
    printf("the parent has ended, the child is %s\n", alive ? "still running" : "NOT RUNNING");
    random_bytes(&number, sizeof number);
    send_to_program(&number, sizeof number);
    read_report(&orphan, FROM_ORPHAN, "report of the child without a parent");
    returned = orphan.message == number && orphan.process_id == last.child_id;
    printf("the child returns a number that was sent after that: %s\n", returned ? "right" : "WRONG");
    last.request.exit_code = CODE_FROM(number);
    good = end_fork(&last, NULL, FALSE) && good;
    printf("memory, and an exit code from the new number: %s\n\n", good ? "right" : "WRONG");

    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &in_job, sizeof in_job, NULL))
        die("job query");
    printf("%lu processes created, %lu left besides the test\ndone\n", in_job.TotalProcesses - 1, in_job.ActiveProcesses - 1);
    return 0;
}
