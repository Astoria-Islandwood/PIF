/* The program with subsystem 7. It uses only ntdll.dll and no C runtime.
   It makes a fault when the test asks for it. The test has the part of the server. It hears of the fault in one of two ways: a handler in this program
   asks it, or it is the debugger of this program. */
#include <windows.h>
#include <winternl.h>
#include <intrin.h>
#include "fault.h"

extern IMAGE_DOS_HEADER __ImageBase;

/* Windows wants a cookie, because the linker writes subsystem version 19.90. See ../subsystem7-launch. */
UINT_PTR __security_cookie = 0x00002B992DDFA232;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
    .SecurityCookie = (ULONGLONG)&__security_cookie
};

/* RtlAddVectoredExceptionHandler is behind the documented AddVectoredExceptionHandler. The others are documented for drivers, or only in parts. */
NTSYSAPI PVOID NTAPI RtlAddVectoredExceptionHandler(ULONG first, PVECTORED_EXCEPTION_HANDLER handler);
NTSYSAPI NTSTATUS NTAPI NtReadFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtWriteFile(HANDLE file, HANDLE event, PIO_APC_ROUTINE apc, PVOID context, PIO_STATUS_BLOCK status,
    PVOID buffer, ULONG length, PLARGE_INTEGER offset, PULONG key);
NTSYSAPI NTSTATUS NTAPI NtTerminateProcess(HANDLE process, NTSTATUS status);

void fail_access(void), fail_divide(void), fail_instruction(void), fail_stack(void);
extern const BYTE access_at[], divide_at[], instruction_at[], stack_at[];
extern const BYTE access_after[], divide_after[], instruction_after[], stack_after[];
void destroy_volatile(void);
__declspec(noreturn) void go_back(CONTEXT *context);

#define THIS_PROCESS ((HANDLE)(LONG_PTR)-1)

/* Exit codes from 0x100 on are failures of the program itself. */
#define FAIL(code) NtTerminateProcess(THIS_PROCESS, 0x100 + (code))

static HANDLE input, output;
static PVOID first_thread;
static volatile ULONG handling, handled, by_itself;
static REQUEST request;
static volatile ULONGLONG cell;
static __declspec(align(16)) BYTE other_stack[16384];

/* The test writes these as debugger. */
static CONTEXT saved;
static ULONGLONG number_for_handler;

/* fault.asm uses these. */
REGISTERS put, found;
ULONGLONG own_stack, bad_address;

/* The command line ends with two handles, each a blank and 16 hexadecimal digits. */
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

static void read_from_test(void *to, ULONG length, int code)
{
    IO_STATUS_BLOCK io;

    if (NtReadFile(input, NULL, NULL, NULL, &io, to, length, NULL, NULL) < 0 || io.Information != length)
        FAIL(code);
}

/* The part of a handler for a signal that removes the cause. The bad access gets a good address and is repeated. The others are left out. */
static void repair(CONTEXT *context)
{
    const BYTE *const after[KINDS] = { access_after, divide_after, instruction_after, stack_after };

    if (request.fault == ACCESS)
        context->Rcx = (ULONG64)&cell;
    else
        context->Rip = (ULONG64)after[request.fault];
    if (request.fault == BROKEN_STACK)
        context->Rsp = own_stack;
}

static void signal_handler(ULONGLONG number, CONTEXT *context)
{
    static REPORT report;               /* static, because a large one on the stack would need memset */

    handled++;
    report.kind = HANDLER;
    report.thread = NtCurrentTeb();
    report.number = number;
    write_report(&report, 1);
    repair(context);
}

/* The thread comes here in place of the instruction that failed, if the test is the debugger. */
static __declspec(noreturn) void redirected_handler(void)
{
    signal_handler(number_for_handler, &saved);
    go_back(&saved);
}

/* Windows calls this in the thread that failed, before any other handler in the program. */
static LONG NTAPI own_handler(EXCEPTION_POINTERS *pointers)
{
    static REPORT report;
    static ANSWER answer;
    ULONG now = handling;

    if (NtCurrentTeb() != first_thread || now == NOBODY)
        return EXCEPTION_CONTINUE_SEARCH;
    handling = NOBODY;                  /* only one fault for each request */
    if (now == ITSELF) {
        by_itself++;
        repair(pointers->ContextRecord);
    } else {
        report.kind = ASKED;
        report.thread = NtCurrentTeb();
        __movsb((BYTE *)&report.fault, (const BYTE *)pointers->ExceptionRecord, sizeof report.fault);
        write_report(&report, 2);
        read_from_test(&answer, sizeof answer, 3);
        signal_handler(answer.number, pointers->ContextRecord);
    }
    destroy_volatile();
    return EXCEPTION_CONTINUE_EXECUTION;
}

void entry(void)
{
    const IMAGE_NT_HEADERS *header = (const IMAGE_NT_HEADERS *)((const char *)&__ImageBase + __ImageBase.e_lfanew);
    const UNICODE_STRING *command = &NtCurrentTeb()->ProcessEnvironmentBlock->ProcessParameters->CommandLine;
    void (*const faults[KINDS])(void) = { fail_access, fail_divide, fail_instruction, fail_stack };
    static REPORT report;

    if (command->Length < 34 * sizeof(WCHAR))
        FAIL(4);
    input = handle_from(command, 2);
    output = handle_from(command, 1);
    first_thread = NtCurrentTeb();
    if (!RtlAddVectoredExceptionHandler(1, own_handler))
        FAIL(5);
    report.kind = READY;
    report.subsystem = header->OptionalHeader.Subsystem;
    report.major = header->OptionalHeader.MajorSubsystemVersion;
    report.minor = header->OptionalHeader.MinorSubsystemVersion;
    report.thread = first_thread;
    report.at[ACCESS] = (PVOID)access_at;
    report.at[DIVIDE] = (PVOID)divide_at;
    report.at[INSTRUCTION] = (PVOID)instruction_at;
    report.at[BROKEN_STACK] = (PVOID)stack_at;
    report.redirected_handler = (PVOID)(ULONG_PTR)redirected_handler;
    report.saved = &saved;
    report.number_for_handler = &number_for_handler;
    report.other_stack = other_stack + sizeof other_stack;
    report.own_stack = &own_stack;
    write_report(&report, 6);
    for (;;) {
        read_from_test(&request, sizeof request, 7);
        if (request.kind == END)
            NtTerminateProcess(THIS_PROCESS, request.exit_code);
        __movsb((BYTE *)&put, (const BYTE *)&request.put, sizeof put);
        bad_address = request.address;
        cell = 0;
        handled = by_itself = 0;
        handling = request.handling;
        faults[request.fault]();
        report.kind = WENT_ON;
        report.handled = handled;
        report.by_itself = by_itself;
        report.cell = cell;
        __movsb((BYTE *)&report.found, (const BYTE *)&found, sizeof found);
        write_report(&report, 8);
    }
}
