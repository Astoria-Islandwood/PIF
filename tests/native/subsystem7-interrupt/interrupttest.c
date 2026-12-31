/* Starts the program with subsystem 7, waits until its first thread waits, interrupts the wait, and checks what the program reports.
   For the way of SUA, this test has the part of the server. All processes are in a job that ends with the test. */
#include <windows.h>
#include <winternl.h>
#include <bcrypt.h>
#include <stdio.h>
#include "interrupt.h"

#define LIMIT_MS 5000                   /* for each report and each change of a thread */
#define QUIET_MS 200                    /* no report within this time means: the handler does not run now */
#define ROUNDS 50

/* Not documented. See ../subsystem7-launch for the first three. The last has the form that the server of SUA uses. */
NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);
NTSYSAPI NTSTATUS NTAPI NtQueueApcThread(HANDLE thread, PVOID routine, PVOID first, PVOID second, PVOID third);

typedef enum { LIKE_SUA, DIRECT } WAY;

static HANDLE to_program, from_program, event, program, first_thread, helper;
static HANDLE first_thread_in_program;  /* a handle that is valid there */
static DWORD first_thread_id;
static REPORT ready;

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

static BOOL report_arrives(DWORD limit)
{
    ULONGLONG end = GetTickCount64() + limit;
    DWORD waiting;

    for (;;) {
        if (!PeekNamedPipe(from_program, NULL, 0, NULL, &waiting, NULL))
            die("report");
        if (waiting >= sizeof(REPORT))
            return TRUE;
        if (GetTickCount64() >= end)
            return FALSE;
        Sleep(1);
    }
}

static void read_any_report(REPORT *report, const char *what)
{
    DWORD bytes;

    if (!report_arrives(LIMIT_MS)) {
        SetLastError(WAIT_TIMEOUT);
        die(what);
    }
    if (!ReadFile(from_program, report, sizeof *report, &bytes, NULL) || bytes != sizeof *report)
        die(what);
}

static void read_report(REPORT *report, ULONG kind, const char *what)
{
    read_any_report(report, what);
    if (report->kind != kind) {
        printf("%s: a report of kind %lu came instead\n", what, report->kind);
        ExitProcess(1);
    }
}

/* Why the first thread of the program waits, in the numbers of NT. */
enum { SUSPENDED = 5, ON_ITS_OWN_REQUEST = 6 };

static BOOL first_thread_waits(ULONG reason)
{
    static BYTE buffer[4 << 20];
    const SYSTEM_PROCESS_INFORMATION *process = (const SYSTEM_PROCESS_INFORMATION *)buffer;
    const SYSTEM_THREAD_INFORMATION *thread;
    ULONG i;

    if (NtQuerySystemInformation(SystemProcessInformation, buffer, sizeof buffer, NULL) < 0)
        die("list of threads");
    for (;; process = (const SYSTEM_PROCESS_INFORMATION *)((const BYTE *)process + process->NextEntryOffset)) {
        thread = (const SYSTEM_THREAD_INFORMATION *)(process + 1);
        for (i = 0; i < process->NumberOfThreads; i++)
            if ((DWORD)(ULONG_PTR)thread[i].ClientId.UniqueThread == first_thread_id)
                return thread[i].ThreadState == 5 && thread[i].WaitReason == reason;
        if (process->NextEntryOffset == 0)
            die("thread in the list");
    }
}

static void until_first_thread_waits(ULONG reason)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;

    while (!first_thread_waits(reason)) {
        if (GetTickCount64() >= end) {
            SetLastError(WAIT_TIMEOUT);
            die("wait of the first thread");
        }
        Sleep(1);
    }
}

static void send_to_program(const REQUEST *request)
{
    DWORD bytes;

    if (!WriteFile(to_program, request, sizeof *request, &bytes, NULL) || bytes != sizeof *request)
        die("request");
}

/* A wait with new random numbers in the registers. */
static void make_request(REQUEST *request, BOOL alertable)
{
    memset(request, 0, sizeof *request);
    request->kind = WAIT;
    request->alertable = alertable;
    random_bytes(&request->put, sizeof request->put);
}

static void start_wait(REQUEST *request, BOOL alertable)
{
    make_request(request, alertable);
    send_to_program(request);
    until_first_thread_waits(ON_ITS_OWN_REQUEST);
}

static ULONGLONG interrupt(WAY way)
{
    ULONGLONG number;
    NTSTATUS status;

    random_bytes(&number, sizeof number);
    if (way == DIRECT) {
        status = NtQueueApcThread(first_thread, ready.direct_routine, (PVOID)number, NULL, NULL);
    } else {
        if (SuspendThread(first_thread) == (DWORD)-1)
            die("suspension");
        status = NtQueueApcThread(helper, ready.helper_routine, first_thread_in_program, (PVOID)number, NULL);
    }
    if (status < 0) {
        printf("interruption: status 0x%lX\n", (ULONG)status);
        ExitProcess(1);
    }
    return number;
}

static BOOL right_handler(const REPORT *handler, WAY way, ULONGLONG number)
{
    return handler->thread == ready.thread && handler->number == number &&
        handler->helper_thread == (way == LIKE_SUA ? ready.helper_thread : NULL);
}

static BOOL same_registers(const REPORT *ended, const REQUEST *request)
{
    return !memcmp(&ended->found, &request->put, sizeof request->put);
}

static BOOL event_is_set(void)
{
    return WaitForSingleObject(event, 0) == WAIT_OBJECT_0;
}

/* Interrupts one wait that an alert or an APC can end. Returns TRUE if everything but the result of the wait is right. */
static BOOL one_interruption(WAY way, LONG *status, ULONGLONG *number, BOOL show)
{
    REQUEST request;
    REPORT handler, ended;
    BOOL good_handler, good_registers;

    start_wait(&request, TRUE);
    *number = interrupt(way);
    read_report(&handler, HANDLER, "report of the handler");
    read_report(&ended, WAIT_ENDED, "end of the wait");
    good_handler = right_handler(&handler, way, *number) && ended.handled == 1;
    good_registers = same_registers(&ended, &request);
    if (show || !good_handler || !good_registers)
        printf("the handler ran once on the waiting thread, with the right number: %s\nregisters after the wait: %s\n",
            good_handler ? "yes" : "NO", good_registers ? "same" : "OTHER");
    if (show)
        printf("the wait returned 0x%lX\n", (ULONG)ended.status);
    if (show && way == LIKE_SUA)
        printf("the registers that were saved before the alert already hold this value: %s\n", (ULONG)handler.saved_result == (ULONG)ended.status ?
            "yes" : "NO");
    *status = ended.status;
    return good_handler && good_registers;
}

static ULONGLONG interruptions(WAY way)
{
    LONG first, status;
    ULONGLONG number;
    ULONG i, right = 0, same = 0;

    one_interruption(way, &first, &number, TRUE);
    for (i = 0; i < ROUNDS; i++) {
        right += one_interruption(way, &status, &number, FALSE);
        same += status == first;
    }
    printf("%lu of %d more right, %lu with the same result of the wait\n", right, ROUNDS, same);
    return number;
}

/* What the program says about its handlers has to fit the reports: one with the right thread and number, or none at all. */
static const char *handler_result(const REPORT *handler, const REPORT *ended, WAY way, ULONGLONG number)
{
    if (handler->kind != HANDLER)
        return ended->handled == 0 ? "none" : "WRONG";
    return right_handler(handler, way, number) && ended->handled == 1 ? "right" : "WRONG";
}

/* Reads the end of a wait, and before it the report of a handler, if there is one. */
static void read_end(REPORT *handler, REPORT *ended, const char *what)
{
    memset(handler, 0, sizeof *handler);
    read_any_report(ended, what);
    if (ended->kind == HANDLER) {
        *handler = *ended;
        read_any_report(ended, what);
    }
    if (ended->kind != WAIT_ENDED) {
        printf("%s: a report of kind %lu came instead\n", what, ended->kind);
        ExitProcess(1);
    }
}

/* What an interruption leaves behind: a new wait goes on until the event, or something ends it at once. "number" came with the interruption. */
static void next_wait(WAY way, ULONGLONG number)
{
    REQUEST request;
    REPORT handler, ended;
    BOOL at_once;

    make_request(&request, TRUE);
    send_to_program(&request);
    at_once = report_arrives(QUIET_MS);
    if (!at_once) {
        until_first_thread_waits(ON_ITS_OWN_REQUEST);
        SetEvent(event);
    }
    read_end(&handler, &ended, "end of the next wait");
    printf("next wait: %s, returned 0x%lX, handler: %s, registers: %s\n", at_once ? "ended at once" : "normal", (ULONG)ended.status,
        handler_result(&handler, &ended, way, number), same_registers(&ended, &request) ? "same" : "OTHER");
}

/* The end of a wait that the event could end too. The handler may have run or not. */
static void end_with_event(const REQUEST *request, WAY way, ULONGLONG number)
{
    REPORT handler, ended;

    read_end(&handler, &ended, "end of the wait");
    printf("handler before the program goes on: %s, the wait returned 0x%lX, the event was taken: %s, registers: %s\n",
        handler_result(&handler, &ended, way, number), (ULONG)ended.status,
        event_is_set() ? "no" : "yes", same_registers(&ended, request) ? "same" : "OTHER");
}

/* A wait that is not alertable, so neither an alert nor an APC can end it. */
static ULONGLONG plain_wait(WAY way)
{
    REQUEST request;
    ULONGLONG number;
    BOOL ran;

    start_wait(&request, FALSE);
    number = interrupt(way);
    ran = report_arrives(QUIET_MS);
    printf("handler during the wait: %s, the thread still waits: %s\n", ran ? "YES" : "no",
        first_thread_waits(ON_ITS_OWN_REQUEST) ? "yes" : "NO");
    SetEvent(event);
    end_with_event(&request, way, number);
    return number;
}

/* The event and the interruption arrive while the waiting thread is suspended. So it finds both when it goes on. */
static ULONGLONG both_together(WAY way)
{
    REQUEST request;
    ULONGLONG number;

    start_wait(&request, TRUE);
    if (SuspendThread(first_thread) != 0)
        die("suspension");
    until_first_thread_waits(SUSPENDED);
    SetEvent(event);
    number = interrupt(way);
    ResumeThread(first_thread);
    end_with_event(&request, way, number);
    return number;
}

static HANDLE copy_from_program(HANDLE handle)
{
    HANDLE copy;

    if (!DuplicateHandle(program, handle, GetCurrentProcess(), &copy, 0, FALSE, DUPLICATE_SAME_ACCESS))
        die("copy of a handle from the program");
    return copy;
}

static void start_program(void)
{
    WCHAR path[MAX_PATH], native[MAX_PATH + 8], line[MAX_PATH + 80];
    UNICODE_STRING image, dos_image, command;
    HANDLE input, output, inherited_event;
    CREATED created = { 0 };
    PVOID parameters;
    NTSTATUS status;

    event = CreateEventW(NULL, FALSE, FALSE, NULL);
    if (!event || !CreatePipe(&input, &to_program, NULL, 0) || !CreatePipe(&from_program, &output, NULL, 0) ||
        !DuplicateHandle(GetCurrentProcess(), event, GetCurrentProcess(), &inherited_event, 0, TRUE, DUPLICATE_SAME_ACCESS) ||
        !SetHandleInformation(input, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) ||
        !SetHandleInformation(output, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) || !GetModuleFileNameW(NULL, path, MAX_PATH))
        die("start");
    wcscpy_s(wcsrchr(path, L'\\') + 1, 20, L"program.exe");
    swprintf_s(native, ARRAYSIZE(native), L"\\??\\%ls", path);
    swprintf_s(line, ARRAYSIZE(line), L"\"%ls\" %016llx %016llx %016llx", path, (ULONGLONG)(ULONG_PTR)input, (ULONGLONG)(ULONG_PTR)output,
        (ULONGLONG)(ULONG_PTR)inherited_event);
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
    first_thread = created.thread;
    first_thread_id = GetThreadId(first_thread);
    CloseHandle(input);
    CloseHandle(output);
    CloseHandle(inherited_event);
    if (!DuplicateHandle(GetCurrentProcess(), first_thread, program, &first_thread_in_program, 0, FALSE, DUPLICATE_SAME_ACCESS))
        die("handle of the first thread");
    ResumeThread(first_thread);
    read_report(&ready, READY, "first report of the program");
    helper = copy_from_program(ready.helper);
    printf("program: Windows says subsystem %lu. The program says subsystem %lu, version %lu.%lu, and has a second thread: %s\n",
        created.subsystem, ready.subsystem, ready.major, ready.minor, ready.thread != ready.helper_thread ? "yes" : "NO");
}

int main(void)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION in_job;
    HANDLE job = CreateJobObjectW(NULL, NULL);
    REQUEST request;
    REPORT ended;
    DWORD code = 0, result, bytes = 0, handles = 0;
    ULONGLONG began;
    BYTE random;
    WAY way;
    static const char *const names[] = { "as in SUA", "directly" };

    setvbuf(stdout, NULL, _IONBF, 0);
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS;
    limits.BasicLimitInformation.ActiveProcessLimit = 2;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()))
        die("job");
    start_program();

    printf("\n1. a wait without an interruption\n");
    start_wait(&request, TRUE);
    SetEvent(event);
    read_report(&ended, WAIT_ENDED, "end of the wait");
    printf("the wait returned 0x%lX, handlers: %lu, registers: %s\n", (ULONG)ended.status, ended.handled,
        same_registers(&ended, &request) ? "same" : "OTHER");

    for (way = LIKE_SUA; way <= DIRECT; way++) {
        printf("\n2. an alertable wait, interrupted %s\n", names[way]);
        next_wait(way, interruptions(way));
        printf("\n3. a wait that is not alertable, interrupted %s\n", names[way]);
        next_wait(way, plain_wait(way));
        printf("\n4. an alertable wait, the event and the interruption together, %s\n", names[way]);
        next_wait(way, both_together(way));
    }

    memset(&request, 0, sizeof request);
    random_bytes(&random, 1);
    request.kind = END;
    request.exit_code = 1 + random % 255;
    send_to_program(&request);
    began = GetTickCount64();
    result = WaitForSingleObject(program, LIMIT_MS);
    if (result != WAIT_OBJECT_0) {
        code = GetLastError();
        printf("end of the program: the wait of the test returned 0x%lX after %llu ms", result, GetTickCount64() - began);
        if (result == WAIT_FAILED)
            printf(", error %lu", code);
        GetExitCodeProcess(program, &code);
        printf(", exit code 0x%lX, unread report: %s, handles %lu\n", code, PeekNamedPipe(from_program, NULL, 0, NULL, &bytes, NULL) && bytes ?
            "yes" : "no", GetProcessHandleCount(program, &handles) ? handles : 0);
        ExitProcess(1);
    }
    GetExitCodeProcess(program, &code);
    printf("\nexit code of the program: %s, a report that nobody read: %s\n", code == request.exit_code ? "right" : "WRONG",
        PeekNamedPipe(from_program, NULL, 0, NULL, &bytes, NULL) && bytes ? "YES" : "none");
    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &in_job, sizeof in_job, NULL))
        die("job query");
    printf("%lu process created, %lu left besides the test\ndone\n", in_job.TotalProcesses - 1, in_job.ActiveProcesses - 1);
    return 0;
}
