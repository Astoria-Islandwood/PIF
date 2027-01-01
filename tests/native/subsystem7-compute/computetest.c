/* Starts the program with subsystem 7, lets its first thread compute, interrupts it, and checks what the program reports.
   For the way of SUA, this test has the part of the server. All processes are in a job that ends with the test. */
#include <windows.h>
#include <winternl.h>
#include <bcrypt.h>
#include <stdio.h>
#include <intrin.h>
#include "compute.h"

#define LIMIT_MS 5000                   /* for each report and each change of a thread */
#define LATE_MS 30000                   /* how long the test looks at a program that did not end in time */
#define QUIET_MS 200                    /* no report within this time means: the handler does not run now */
#define ROUNDS 50
#define CALL_ROUNDS 2000                /* interruptions of a thread that makes system calls */

/* Not documented. See ../subsystem7-launch for the first three. NtQueueApcThread has the form that the server of SUA uses. */
NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);
NTSYSAPI NTSTATUS NTAPI NtReleaseSemaphore(HANDLE semaphore, LONG count, LONG *before);   /* only its code is read here */
NTSYSAPI NTSTATUS NTAPI NtQueueApcThread(HANDLE thread, PVOID routine, PVOID first, PVOID second, PVOID third);

typedef enum { LIKE_SUA, SPECIAL, ORDINARY } WAY;

static HANDLE to_program, from_program, event, semaphore, program, first_thread, helper;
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
    ULONG tries = 0;

    for (;;) {
        if (!PeekNamedPipe(from_program, NULL, 0, NULL, &waiting, NULL))
            die("report");
        if (waiting >= sizeof(REPORT))
            return TRUE;
        if (GetTickCount64() >= end)
            return FALSE;
        if (++tries > 5000)             /* many reports come at once, and Sleep can take 16 ms */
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

/* In the numbers of NT: the state of a thread that waits, and why it waits. */
enum { WAITING = 5, ON_ITS_OWN_REQUEST = 6 };

/* The program in the list of NT. Its threads come right after this. NULL if it is not there. */
static const SYSTEM_PROCESS_INFORMATION *program_in_list(void)
{
    static BYTE buffer[4 << 20];
    const SYSTEM_PROCESS_INFORMATION *process = (const SYSTEM_PROCESS_INFORMATION *)buffer;

    if (NtQuerySystemInformation(SystemProcessInformation, buffer, sizeof buffer, NULL) < 0)
        die("list of processes");
    while ((DWORD)(ULONG_PTR)process->UniqueProcessId != GetProcessId(program)) {
        if (process->NextEntryOffset == 0)
            return NULL;
        process = (const SYSTEM_PROCESS_INFORMATION *)((const BYTE *)process + process->NextEntryOffset);
    }
    return process;
}

static SYSTEM_THREAD_INFORMATION first_thread_state(void)
{
    const SYSTEM_PROCESS_INFORMATION *process = program_in_list();
    const SYSTEM_THREAD_INFORMATION *thread = (const SYSTEM_THREAD_INFORMATION *)(process + 1);
    ULONG i;

    for (i = 0; process && i < process->NumberOfThreads; i++)
        if ((DWORD)(ULONG_PTR)thread[i].ClientId.UniqueThread == first_thread_id)
            return thread[i];
    SetLastError(ERROR_NOT_FOUND);
    die("thread in the list");
}

static BOOL first_thread_waits(void)
{
    SYSTEM_THREAD_INFORMATION thread = first_thread_state();

    return thread.ThreadState == WAITING && thread.WaitReason == ON_ITS_OWN_REQUEST;
}

static void until_first_thread_waits(void)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;

    while (!first_thread_waits()) {
        if (GetTickCount64() >= end) {
            SetLastError(WAIT_TIMEOUT);
            die("wait of the first thread");
        }
        Sleep(1);
    }
}

static ULONGLONG progress(void)
{
    ULONGLONG steps;

    if (!ReadProcessMemory(program, (PVOID)ready.progress, &steps, sizeof steps, NULL))
        die("progress");
    return steps;
}

/* The first thread has gone on after this number of steps. */
static void until_steps_after(ULONGLONG steps)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;

    while (progress() <= steps) {
        if (GetTickCount64() >= end) {
            SetLastError(WAIT_TIMEOUT);
            die("progress of the first thread");
        }
        SwitchToThread();
    }
}

static void stop_work(void)
{
    static const LONG one = 1;

    if (!WriteProcessMemory(program, (PVOID)ready.stop, &one, sizeof one, NULL))
        die("stop");
}

static void send_to_program(REQUEST *request, ULONG kind)
{
    DWORD bytes;

    request->kind = kind;
    if (!WriteFile(to_program, request, sizeof *request, &bytes, NULL) || bytes != sizeof *request)
        die("request");
}

/* New random numbers in all registers. The rounding mode is never the usual one. */
static void start_computation(REQUEST *request)
{
    memset(request, 0, sizeof *request);
    random_bytes(&request->put, sizeof request->put);
    request->put.control = 0x1F80 | (1 + request->put.control % 3) << 13;
    send_to_program(request, COMPUTE);
    until_steps_after(0);
}

static ULONGLONG interrupt(WAY way)
{
    ULONGLONG number;
    NTSTATUS status = 0;

    random_bytes(&number, sizeof number);
    if (way == SPECIAL) {
        if (!QueueUserAPC2((PAPCFUNC)ready.direct_routine, first_thread, number, QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC))
            die("special APC");
    } else if (way == ORDINARY) {
        if (!QueueUserAPC((PAPCFUNC)ready.direct_routine, first_thread, number))
            die("ordinary APC");
    } else {
        if (SuspendThread(first_thread) != 0)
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

/* Does the computation again, without an interruption, for as many steps as the program did. */
static BOOL right_result(const REGISTERS *put, const REGISTERS *found)
{
    ULONGLONG a = put->a, d = put->d, i;
    BYTE carry = 0;

    for (i = 0; i < found->steps; i++) {
        carry = _addcarry_u64(carry, a, put->fixed[0], &a);
        carry = _addcarry_u64(carry, d, a, &d);
    }
    return found->steps != 0 && a == found->a && d == found->d && carry == found->carry;
}

typedef struct {
    BOOL result, registers;
    ULONG upper;                        /* one bit for each vector register whose upper half is another one */
} COMPARISON;

static COMPARISON compare(const REGISTERS *put, const REGISTERS *found)
{
    COMPARISON same = { right_result(put, found), TRUE, 0 };
    int i;

    same.registers = !memcmp(put->fixed, found->fixed, sizeof put->fixed) && found->stack_moved == 0 && found->control == put->control;
    for (i = 0; i < 16; i++) {
        same.registers &= !memcmp(put->vector[i], found->vector[i], 16);
        same.upper |= (ULONG)(memcmp(put->vector[i] + 2, found->vector[i] + 2, 16) != 0) << i;
    }
    return same;
}

static void print_comparison(COMPARISON same)
{
    printf("result: %s, registers: %s, upper halves of the vector registers: ", same.result ? "right" : "WRONG", same.registers ? "same" : "OTHER");
    if (same.upper)
        printf("OTHER in %lu of 16", __popcnt(same.upper));
    else
        printf("same");
}

static void computation(void)
{
    static REQUEST request;
    static REPORT ended;

    start_computation(&request);
    stop_work();
    read_report(&ended, ENDED, "end of the computation");
    print_comparison(compare(&request.put, &ended.found));
    printf(", handlers: %lu\n", ended.handled);
}

/* What one interruption of a computation shows. */
typedef struct {
    BOOL computes, handler;
    COMPARISON same;
} FINDINGS;

static FINDINGS one_interruption(WAY way, ULONGLONG *number)
{
    static REQUEST request;
    static REPORT handler, ended;
    FINDINGS findings;
    ULONGLONG before, after;

    start_computation(&request);
    before = progress();
    findings.computes = first_thread_state().ThreadState != WAITING;
    *number = interrupt(way);
    read_report(&handler, HANDLER, "report of the handler");
    after = progress();
    until_steps_after(after + 1);       /* it goes on after the handler, although nobody has told it to stop */
    stop_work();
    read_report(&ended, ENDED, "end of the computation");
    findings.handler = right_handler(&handler, way, *number) && ended.handled == 1 &&
        handler.at >= before && handler.at <= after && ended.found.steps > after;
    findings.same = compare(&request.put, &ended.found);
    return findings;
}

static ULONGLONG interruptions(WAY way)
{
    FINDINGS first, more;
    ULONGLONG number;
    ULONG i, same = 0;

    first = one_interruption(way, &number);
    printf("the thread does not wait: %s\nthe handler ran once, on the computing thread, in the middle, with the right number: %s\n",
        first.computes ? "yes" : "NO", first.handler ? "yes" : "NO");
    print_comparison(first.same);
    printf("\n");
    for (i = 0; i < ROUNDS; i++) {
        more = one_interruption(way, &number);
        if (!memcmp(&more, &first, sizeof more)) {
            same++;
        } else {
            printf("no. %lu is different: the thread does not wait: %s, the handler is right: %s, ", i + 1, more.computes ? "yes" : "NO", more.handler ? "yes" : "NO");
            print_comparison(more.same);
            printf("\n");
        }
    }
    printf("%lu of %d more with the same findings\n", same, ROUNDS);
    return number;
}

/* How often the program has released the semaphore. The only way to ask is to release it once more. */
static LONG released_by_program(void)
{
    static LONG by_test;
    LONG before;

    if (!ReleaseSemaphore(semaphore, 1, &before))
        die("semaphore");
    return before - by_test++;
}

/* The program has released the semaphore at least this often. Here the test asks the semaphore, not the program. */
static LONG until_released(LONG releases)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;
    LONG now;

    while ((now = released_by_program()) < releases) {
        if (GetTickCount64() >= end) {
            SetLastError(WAIT_TIMEOUT);
            die("new calls");
        }
        SwitchToThread();
    }
    return now;
}

/* The system call in NtReleaseSemaphore: its number, and the address after it. ntdll.dll has the same address in all processes. */
static ULONG call_number;
static ULONGLONG call_return;

static void find_call(void)
{
    const BYTE *code = (const BYTE *)(ULONG_PTR)NtReleaseSemaphore;
    int i;

    for (i = 8; i < 32 && !(code[i] == 0x0F && code[i + 1] == 0x05); i++)       /* syscall */
        ;
    if (code[3] != 0xB8 || i == 32)     /* mov eax, number */
        die("search for the system call");
    call_number = *(const ULONG UNALIGNED *)(code + 4);
    call_return = (ULONGLONG)(code + i + 2);
}

/* Interrupts a thread that spends most of its time in short system calls. After each interruption, the thread has to make a whole new call.
   "due" is what the program has to report about wrong results: in SUA's way, one for each call that was interrupted inside. */
static ULONGLONG calls(WAY way)
{
    static REQUEST request;
    static REPORT handler, ended;
    WRONG_CALLS due = { 0 };
    ULONGLONG number = 0;
    LONG at_start = released_by_program(), before, after;
    ULONG i, right = 0, in_order = 0, fits = 0, others = 0;

    find_call();
    send_to_program(&request, CALLS);
    before = until_released(at_start + 1);
    for (i = 0; i < CALL_ROUNDS; i++) {
        number = interrupt(way);
        read_report(&handler, HANDLER, "report of the handler");
        after = released_by_program();
        right += right_handler(&handler, way, number);
        fits += !memcmp(&handler.wrong, &due, sizeof due);      /* all interruptions before this one */
        others += handler.wrong.count != 0 && handler.wrong.result != (LONG)call_number;
        /* After the call, rax holds its result, 0. If it still holds the number, the call has not ended. */
        if (way == LIKE_SUA && handler.saved_rip == call_return && handler.saved_rax == call_number) {
            due.count++;
            due.last = handler.at;
            due.result = (LONG)call_number;
        }
        /* The program counts a call just after its release. So its count is at most one behind what the semaphore said before the interruption. */
        in_order += handler.at + 1 >= (ULONGLONG)(before - at_start) && handler.at <= (ULONGLONG)(after - at_start);
        before = until_released(after + 2);     /* the call that was interrupted, and a whole new one */
    }
    stop_work();
    read_report(&ended, ENDED, "end of the calls");
    fits += !memcmp(&ended.wrong, &due, sizeof due);
    others += ended.wrong.count != 0 && ended.wrong.result != (LONG)call_number;
    printf("%lu of %d handlers right, new calls after each: %s\n", right, CALL_ROUNDS,
        ended.handled == CALL_ROUNDS && in_order == CALL_ROUNDS ? "yes" : "NO");
    printf("calls counted by the program and by the semaphore: %s\n",
        ended.calls == (ULONGLONG)(released_by_program() - at_start) ? "same number" : "OTHER numbers");
    if (way == LIKE_SUA)
        printf("wrong results: %s\nthe wrong ones are exactly the calls that were interrupted inside: %s\n",
            ended.wrong.count == 0 ? "none" : others == 0 ? "yes, always the number of the system call" : "yes, OTHERS",
            fits == CALL_ROUNDS + 1 && due.count ? "yes" : "NO");
    else
        printf("wrong results: %s\n", fits == CALL_ROUNDS + 1 ? "none, after each interruption and at the end" : "YES");
    if (way == LIKE_SUA)
        fprintf(stderr, "as in SUA: %llu calls, %llu interruptions inside a call, %llu wrong results, number of the call 0x%lX\n", ended.calls, due.count,
            ended.wrong.count, call_number);
    else
        fprintf(stderr, "special APC: %llu calls, interruptions inside a call: not measured, %llu wrong results\n", ended.calls, ended.wrong.count);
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
    if (ended->kind != ENDED) {
        printf("%s: a report of kind %lu came instead\n", what, ended->kind);
        ExitProcess(1);
    }
}

/* What an interruption leaves behind: an alertable wait goes on until the event, or something ends it at once. "number" came with the interruption. */
static void next_wait(WAY way, ULONGLONG number)
{
    static REQUEST request;
    static REPORT handler, ended;
    BOOL at_once;

    send_to_program(&request, WAIT);
    at_once = report_arrives(QUIET_MS);
    if (!at_once) {
        until_first_thread_waits();
        SetEvent(event);
    }
    read_end(&handler, &ended, "end of the next wait");
    printf("next wait: %s, returned 0x%lX, handler: %s\n", at_once ? "ended at once" : "normal", (ULONG)ended.status,
        handler_result(&handler, &ended, way, number));
}

/* The sender cannot know whether the thread computes or waits. So the way that does not need a wait also has to work for one. */
static ULONGLONG interrupted_wait(WAY way)
{
    static REQUEST request;
    static REPORT handler, ended;
    ULONGLONG number;

    send_to_program(&request, WAIT);
    until_first_thread_waits();
    number = interrupt(way);
    read_end(&handler, &ended, "end of the wait");
    printf("handler: %s, the wait returned 0x%lX\n", handler_result(&handler, &ended, way, number), (ULONG)ended.status);
    return number;
}

static ULONGLONG ordinary_apc(void)
{
    static REQUEST request;
    static REPORT ended;
    ULONGLONG number, before;
    BOOL ran;

    start_computation(&request);
    number = interrupt(ORDINARY);
    ran = report_arrives(QUIET_MS);
    before = progress();
    until_steps_after(before);
    printf("handler during the computation: %s, the computation goes on: yes\n", ran ? "YES" : "no");
    stop_work();
    read_report(&ended, ENDED, "end of the computation");
    print_comparison(compare(&request.put, &ended.found));
    printf(", handlers: %lu\n", ended.handled);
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
    WCHAR path[MAX_PATH], native[MAX_PATH + 8], line[MAX_PATH + 100];
    UNICODE_STRING image, dos_image, command;
    HANDLE input, output, inherited_event, inherited_semaphore;
    CREATED created = { 0 };
    PVOID parameters;
    NTSTATUS status;

    event = CreateEventW(NULL, FALSE, FALSE, NULL);
    semaphore = CreateSemaphoreW(NULL, 0, MAXLONG, NULL);
    if (!event || !semaphore || !CreatePipe(&input, &to_program, NULL, 0) || !CreatePipe(&from_program, &output, NULL, 0) ||
        !DuplicateHandle(GetCurrentProcess(), event, GetCurrentProcess(), &inherited_event, 0, TRUE, DUPLICATE_SAME_ACCESS) ||
        !DuplicateHandle(GetCurrentProcess(), semaphore, GetCurrentProcess(), &inherited_semaphore, 0, TRUE, DUPLICATE_SAME_ACCESS) ||
        !SetHandleInformation(input, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) ||
        !SetHandleInformation(output, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT) || !GetModuleFileNameW(NULL, path, MAX_PATH))
        die("start");
    wcscpy_s(wcsrchr(path, L'\\') + 1, 20, L"program.exe");
    swprintf_s(native, ARRAYSIZE(native), L"\\??\\%ls", path);
    swprintf_s(line, ARRAYSIZE(line), L"\"%ls\" %016llx %016llx %016llx %016llx", path, (ULONGLONG)(ULONG_PTR)input, (ULONGLONG)(ULONG_PTR)output,
        (ULONGLONG)(ULONG_PTR)inherited_event, (ULONGLONG)(ULONG_PTR)inherited_semaphore);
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
    CloseHandle(inherited_semaphore);
    if (!DuplicateHandle(GetCurrentProcess(), first_thread, program, &first_thread_in_program, 0, FALSE, DUPLICATE_SAME_ACCESS))
        die("handle of the first thread");
    ResumeThread(first_thread);
    read_report(&ready, READY, "first report of the program");
    helper = copy_from_program(ready.helper);
    printf("program: Windows says subsystem %lu. The program says subsystem %lu, version %lu.%lu, and has a second thread: %s\n",
        created.subsystem, ready.subsystem, ready.major, ready.minor, ready.thread != ready.helper_thread ? "yes" : "NO");
}

/* The program did not end in time. That stays a failure. This shows how far its end has come, and whether it comes later. */
static __declspec(noreturn) void late_end(DWORD requested)
{
    const SYSTEM_PROCESS_INFORMATION *process;
    const SYSTEM_THREAD_INFORMATION *thread;
    DWORD code = 0, handles = 0, bytes = 0;
    ULONGLONG began = GetTickCount64();
    ULONG i;

    GetExitCodeProcess(program, &code);
    GetProcessHandleCount(program, &handles);
    printf("the program did not end within %d ms\nrequested exit code 0x%lX, present exit code 0x%lX, handles %lu, unread report: %s\n", LIMIT_MS, requested,
        code, handles, PeekNamedPipe(from_program, NULL, 0, NULL, &bytes, NULL) && bytes ? "yes" : "no");
    process = program_in_list();
    thread = (const SYSTEM_THREAD_INFORMATION *)(process + 1);
    for (i = 0; process && i < process->NumberOfThreads; i++)
        printf("%s thread: state %lu, wait reason %lu\n", (DWORD)(ULONG_PTR)thread[i].ClientId.UniqueThread == first_thread_id ? "first" : "other",
            thread[i].ThreadState, thread[i].WaitReason);
    if (WaitForSingleObject(program, LATE_MS) == WAIT_OBJECT_0) {
        GetExitCodeProcess(program, &code);
        printf("it ended later, with the %s exit code\n%llu ms later\n", code == requested ? "right" : "WRONG", GetTickCount64() - began);
    } else {
        printf("it did not end in %d ms more\n", LATE_MS);
    }
    ExitProcess(1);
}

int main(void)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION in_job;
    HANDLE job = CreateJobObjectW(NULL, NULL);
    static REQUEST request;
    DWORD code = 0, result, bytes = 0;
    BYTE random;
    WAY way;
    static const char *const names[] = { "as in SUA", "with a special APC" };

    setvbuf(stdout, NULL, _IONBF, 0);
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS;
    limits.BasicLimitInformation.ActiveProcessLimit = 2;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()))
        die("job");
    if (!IsProcessorFeaturePresent(PF_AVX_INSTRUCTIONS_AVAILABLE)) {
        printf("this test needs a processor with AVX\n");
        ExitProcess(1);
    }
    start_program();

    printf("\n1. a computation without an interruption\n");
    computation();
    for (way = LIKE_SUA; way <= SPECIAL; way++) {
        printf("\n2. a thread that computes, interrupted %s\n", names[way]);
        next_wait(way, interruptions(way));
        printf("\n3. a thread that makes short system calls, interrupted %s\n", names[way]);
        next_wait(way, calls(way));
    }
    printf("\n4. an alertable wait, interrupted with a special APC\n");
    next_wait(SPECIAL, interrupted_wait(SPECIAL));
    printf("\n5. a thread that computes, and an ordinary APC\n");
    next_wait(ORDINARY, ordinary_apc());

    memset(&request, 0, sizeof request);
    random_bytes(&random, 1);
    request.exit_code = 1 + random % 255;
    send_to_program(&request, END);
    result = WaitForSingleObject(program, LIMIT_MS);
    if (result == WAIT_TIMEOUT)
        late_end(request.exit_code);
    if (result != WAIT_OBJECT_0)
        die("wait for the end of the program");
    GetExitCodeProcess(program, &code);
    printf("\nexit code of the program: %s, a report that nobody read: %s\n", code == request.exit_code ? "right" : "WRONG",
        PeekNamedPipe(from_program, NULL, 0, NULL, &bytes, NULL) && bytes ? "YES" : "none");
    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &in_job, sizeof in_job, NULL))
        die("job query");
    printf("%lu process created, %lu left besides the test\ndone\n", in_job.TotalProcesses - 1, in_job.ActiveProcesses - 1);
    return 0;
}
