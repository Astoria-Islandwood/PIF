/* The program with subsystem 7. It uses only ntdll.dll and no C runtime.
   Its first thread computes, makes short system calls or waits, as the test asks. Its second thread, the helper, only waits for work, as the
   hidden signal thread of SUA does. The test interrupts the first thread, and the handler runs on that thread. */
#include <windows.h>
#include <winternl.h>
#include <intrin.h>
#include "compute.h"

extern IMAGE_DOS_HEADER __ImageBase;

/* Windows wants a cookie, because the linker writes subsystem version 19.90. See ../subsystem7-launch. */
UINT_PTR __security_cookie = 0x00002B992DDFA232;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
    .SecurityCookie = (ULONGLONG)&__security_cookie
};

/* Not documented under these names. The forms are those that SUA uses. The first four are behind documented Windows functions:
   GetThreadContext, SetThreadContext, ResumeThread and CreateRemoteThread. */
NTSYSAPI NTSTATUS NTAPI NtGetContextThread(HANDLE thread, CONTEXT *context);
NTSYSAPI NTSTATUS NTAPI NtSetContextThread(HANDLE thread, const CONTEXT *context);
NTSYSAPI NTSTATUS NTAPI NtResumeThread(HANDLE thread, ULONG *suspended);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserThread(HANDLE process, PVOID security, BOOLEAN suspended, ULONG zero_bits, SIZE_T reserve, SIZE_T commit,
    PVOID start, PVOID parameter, HANDLE *thread, CLIENT_ID *id);
NTSYSAPI NTSTATUS NTAPI NtAlertThread(HANDLE thread);

/* Not documented. ReleaseSemaphore is the documented function for it. */
NTSYSAPI NTSTATUS NTAPI NtReleaseSemaphore(HANDLE semaphore, LONG count, LONG *before);

/* Documented for drivers, some of them with Zw in place of Nt. */
NTSYSAPI NTSTATUS NTAPI NtReadFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtWriteFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtSetEvent(HANDLE event, LONG *before);
NTSYSAPI NTSTATUS NTAPI NtTerminateProcess(HANDLE process, NTSTATUS status);

void compute(void);
__declspec(noreturn) void go_back(CONTEXT *context);
void direct_routine(void);

#define THIS_PROCESS ((HANDLE)(LONG_PTR)-1)
#define THIS_THREAD ((HANDLE)(LONG_PTR)-2)

/* Exit codes from 0x100 on are failures of the program itself. */
#define FAIL(code) NtTerminateProcess(THIS_PROCESS, 0x100 + (code))

static HANDLE input, output, event, semaphore;
static PVOID helper_teb;
static volatile ULONG handled;
static ULONGLONG number_for_handler;    /* the test interrupts only once at a time */
static CONTEXT saved;
static ULONG64 saved_rip, saved_rax;
static volatile WRONG_CALLS wrong;

/* compute.asm uses these. */
REGISTERS put, found;
volatile LONG stop;
volatile ULONGLONG progress;

/* The command line ends with four handles, each a blank and 16 hexadecimal digits. */
static HANDLE handle_from(const UNICODE_STRING *command, int from_end)
{
    const WCHAR *digit = command->Buffer + command->Length / sizeof(WCHAR) - 17 * from_end + 1;
    ULONG_PTR value = 0;
    int i;

    for (i = 0; i < 16; i++)
        value = value << 4 | (ULONG_PTR)(digit[i] <= L'9' ? digit[i] - L'0' : digit[i] - L'a' + 10);
    return (HANDLE)value;
}

static void write_report(const REPORT *report, int code)
{
    IO_STATUS_BLOCK io;

    if (NtWriteFile(output, NULL, NULL, NULL, &io, (PVOID)report, sizeof *report, NULL, NULL) < 0 || io.Information != sizeof *report)
        FAIL(code);
}

static void report_handler(ULONGLONG number, PVOID helper_thread)
{
    static REPORT report;               /* static, because a large one on the stack would need memset */

    handled++;
    report.kind = HANDLER;
    report.thread = NtCurrentTeb();
    report.helper_thread = helper_thread;
    report.number = number;
    report.at = progress;
    report.saved_rip = helper_thread ? saved_rip : 0;
    report.saved_rax = helper_thread ? saved_rax : 0;
    report.wrong = wrong;
    write_report(&report, 1);
}

/* For an APC to the first thread. Runs on that thread. */
void direct_handler(ULONGLONG number)
{
    report_handler(number, NULL);
}

/* The way of SUA, second half. The first thread comes here in place of its next instruction. */
static __declspec(noreturn) void redirected_handler(void)
{
    report_handler(number_for_handler, helper_teb);
    go_back(&saved);
}

/* The way of SUA, first half. Runs on the helper. The test has suspended the first thread. */
static void NTAPI helper_routine(HANDLE thread, ULONGLONG number, PVOID not_used)
{
    static CONTEXT changed;

    (void)not_used;
    helper_teb = NtCurrentTeb();
    number_for_handler = number;
    saved.ContextFlags = CONTEXT_FULL;  /* as SUA. It has no place for the upper halves of the vector registers */
    if (NtGetContextThread(thread, &saved) < 0)
        FAIL(2);
    saved_rip = saved.Rip;
    saved_rax = saved.Rax;
    changed = saved;
    /* As after a call, below everything that the thread has on its stack. */
    changed.Rsp = ((saved.Rsp - 128) & ~(ULONG64)15) - 8;
    changed.Rip = (ULONG64)redirected_handler;
    if (NtAlertThread(thread) < 0)
        FAIL(3);
    if (NtSetContextThread(thread, &changed) < 0)
        FAIL(4);
    if (NtResumeThread(thread, NULL) < 0)
        FAIL(5);
}

/* The helper waits for itself, so only an interruption ends the wait. */
static ULONG NTAPI helper(PVOID not_used)
{
    (void)not_used;
    helper_teb = NtCurrentTeb();
    NtSetEvent(event, NULL);
    for (;;)
        NtWaitForSingleObject(THIS_THREAD, TRUE, NULL);
}

/* Short system calls, one after the other. Each releases a semaphore that the test has too, so the test can count them. The right result is always 0.
   "progress" is the number of calls that are done. */
static void make_calls(REPORT *report)
{
    NTSTATUS status;

    wrong.count = wrong.last = 0;
    wrong.result = 0;
    while (!stop) {
        status = NtReleaseSemaphore(semaphore, 1, NULL);
        if (status != 0) {
            wrong.last = progress;
            wrong.result = status;
            wrong.count++;
        }
        progress++;
    }
    report->calls = progress;
    report->wrong = wrong;
}

void entry(void)
{
    const IMAGE_NT_HEADERS *header = (const IMAGE_NT_HEADERS *)((const char *)&__ImageBase + __ImageBase.e_lfanew);
    const UNICODE_STRING *command = &NtCurrentTeb()->ProcessEnvironmentBlock->ProcessParameters->CommandLine;
    static REPORT report;
    static REQUEST request;
    IO_STATUS_BLOCK io;

    if (command->Length < 68 * sizeof(WCHAR))
        FAIL(6);
    input = handle_from(command, 4);
    output = handle_from(command, 3);
    event = handle_from(command, 2);
    semaphore = handle_from(command, 1);
    if (RtlCreateUserThread(THIS_PROCESS, NULL, FALSE, 0, 0, 0, (PVOID)(ULONG_PTR)helper, NULL, &report.helper, NULL) < 0 ||
        NtWaitForSingleObject(event, FALSE, NULL) != 0)
        FAIL(7);
    report.kind = READY;
    report.subsystem = header->OptionalHeader.Subsystem;
    report.major = header->OptionalHeader.MajorSubsystemVersion;
    report.minor = header->OptionalHeader.MinorSubsystemVersion;
    report.thread = NtCurrentTeb();
    report.helper_thread = helper_teb;
    report.helper_routine = (PVOID)(ULONG_PTR)helper_routine;
    report.direct_routine = (PVOID)(ULONG_PTR)direct_routine;
    report.stop = &stop;
    report.progress = &progress;
    write_report(&report, 8);
    for (;;) {
        if (NtReadFile(input, NULL, NULL, NULL, &io, &request, sizeof request, NULL, NULL) < 0 || io.Information != sizeof request)
            FAIL(9);
        if (request.kind == END)
            NtTerminateProcess(THIS_PROCESS, request.exit_code);
        handled = 0;
        report.kind = ENDED;
        if (request.kind == COMPUTE) {
            __movsb((BYTE *)&put, (const BYTE *)&request.put, sizeof put);
            compute();
            __movsb((BYTE *)&report.found, (const BYTE *)&found, sizeof found);
        } else if (request.kind == CALLS) {
            make_calls(&report);
        } else {
            report.status = NtWaitForSingleObject(event, TRUE, NULL);
        }
        report.handled = handled;
        progress = 0;
        stop = 0;
        write_report(&report, 10);
    }
}
