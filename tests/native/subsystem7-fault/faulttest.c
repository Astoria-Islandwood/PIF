/* Starts programs with subsystem 7, lets them fail, and checks what the server hears of it and how the program goes on.
   This test has the part of the server. All processes are in a job that ends with the test. */
#include <windows.h>
#include <winternl.h>
#include <bcrypt.h>
#include <stdio.h>
#include "fault.h"

#define LIMIT_MS 5000                   /* for each answer of the program or of Windows */
#define LATE_MS 30000                   /* how long the test looks at a program that did not end in time */
#define QUIET_MS 200                    /* nothing within this time means: the program waits */
#define ROUNDS 60
#define BROKEN_RSP 0x1000               /* as in fault.asm */

/* Not documented. See ../subsystem7-launch for the first three. NtCreatePort has the form that the server of SUA uses. */
NTSYSAPI NTSTATUS NTAPI RtlCreateProcessParameters(PVOID *parameters, PUNICODE_STRING image, PUNICODE_STRING dll_path,
    PUNICODE_STRING directory, PUNICODE_STRING command, PVOID environment, PUNICODE_STRING title, PUNICODE_STRING desktop,
    PUNICODE_STRING shell, PUNICODE_STRING runtime);
NTSYSAPI NTSTATUS NTAPI RtlDestroyProcessParameters(PVOID parameters);
NTSYSAPI NTSTATUS NTAPI RtlCreateUserProcess(PUNICODE_STRING image, ULONG not_used, PVOID parameters, PVOID process_security,
    PVOID thread_security, HANDLE parent, BOOLEAN inherit, HANDLE debug, HANDLE token, CREATED *created);
NTSYSAPI NTSTATUS NTAPI NtCreatePort(HANDLE *port, POBJECT_ATTRIBUTES attributes, ULONG connection, ULONG message, ULONG pool);
NTSYSAPI NTSTATUS NTAPI NtSetInformationProcess(HANDLE process, ULONG what, PVOID value, ULONG length);
#define EXCEPTION_PORT 8                /* ProcessExceptionPort */

typedef enum { HANDLER_INSIDE, DEBUGGER } WAY;

static HANDLE to_program, from_program, program, first_thread;
static DWORD program_id, first_thread_id;
static REPORT ready;
static BOOL debugging, break_in_seen;
static DEBUG_EVENT pending;             /* a fault of the first thread, which stands still until the test goes on */
static ULONG right_programs;

static const DWORD codes[KINDS] = { EXCEPTION_ACCESS_VIOLATION, EXCEPTION_INT_DIVIDE_BY_ZERO, EXCEPTION_ILLEGAL_INSTRUCTION, EXCEPTION_INT_DIVIDE_BY_ZERO };
static const char *const names[KINDS] = { "bad memory access", "division by zero", "illegal instruction", "the server is the debugger" };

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

static void continue_program(const DEBUG_EVENT *event, DWORD how)
{
    if (!ContinueDebugEvent(event->dwProcessId, event->dwThreadId, how))
        die("end of a debug event");
}

/* As debugger, the test gets other events too, for example for each DLL. It lets them go on. TRUE if the first thread has a fault. */
static BOOL fault_event(DWORD limit)
{
    DWORD how = DBG_CONTINUE;

    if (!WaitForDebugEvent(&pending, limit))
        return FALSE;
    if (pending.dwDebugEventCode == EXCEPTION_DEBUG_EVENT) {
        if (pending.dwThreadId == first_thread_id)
            return TRUE;
        /* Windows starts a thread with a breakpoint in the program when a debugger comes. */
        if (break_in_seen || pending.u.Exception.ExceptionRecord.ExceptionCode != EXCEPTION_BREAKPOINT)
            how = DBG_EXCEPTION_NOT_HANDLED;
        break_in_seen = TRUE;
    } else if (pending.dwDebugEventCode == CREATE_PROCESS_DEBUG_EVENT) {
        CloseHandle(pending.u.CreateProcessInfo.hFile);
    } else if (pending.dwDebugEventCode == LOAD_DLL_DEBUG_EVENT) {
        CloseHandle(pending.u.LoadDll.hFile);
    }
    continue_program(&pending, how);
    return FALSE;
}

static BOOL report_is_there(void)
{
    DWORD bytes;

    return PeekNamedPipe(from_program, NULL, 0, NULL, &bytes, NULL) && bytes >= sizeof(REPORT);
}

static BOOL program_ended(void)
{
    return WaitForSingleObject(program, 0) == WAIT_OBJECT_0;
}

enum { NOTHING, A_REPORT, A_FAULT, THE_END };

/* What comes next. A fault is only seen here if the test is the debugger. */
static int next(DWORD limit)
{
    ULONGLONG end = GetTickCount64() + limit;

    for (;;) {
        if (report_is_there())
            return A_REPORT;
        if (program_ended() && !report_is_there())
            return THE_END;
        if (debugging) {
            if (fault_event(1))
                return A_FAULT;
        } else {
            Sleep(1);
        }
        if (GetTickCount64() >= end)
            return NOTHING;
    }
}

static void print_fault(void)
{
    const EXCEPTION_RECORD *record = &pending.u.Exception.ExceptionRecord;
    static CONTEXT context;

    context.ContextFlags = CONTEXT_FULL;
    GetThreadContext(first_thread, &context);
    printf("fault 0x%lX at %p, first news: %lu, information 0x%llX 0x%llX, rip 0x%llX, rsp 0x%llX, rcx 0x%llX\n", record->ExceptionCode, record->ExceptionAddress,
        pending.u.Exception.dwFirstChance, (ULONGLONG)record->ExceptionInformation[0], (ULONGLONG)record->ExceptionInformation[1],
        (ULONGLONG)context.Rip, (ULONGLONG)context.Rsp, (ULONGLONG)context.Rcx);
}

static void expect(int what, const char *name)
{
    static const char *const came[] = { "nothing", "a report", "a fault", "the end of the program" };
    int now = next(LIMIT_MS);

    if (now != what) {
        printf("%s: %s came instead\n", name, came[now]);
        if (now == A_FAULT)
            print_fault();
        ExitProcess(1);
    }
}

static void read_report(REPORT *report, ULONG kind, const char *name)
{
    DWORD bytes;

    expect(A_REPORT, name);
    if (!ReadFile(from_program, report, sizeof *report, &bytes, NULL) || bytes != sizeof *report)
        die(name);
    if (report->kind != kind) {
        printf("%s: a report of kind %lu came instead\n", name, report->kind);
        ExitProcess(1);
    }
}

static void write_to_program(const void *from, DWORD length)
{
    DWORD bytes;

    if (!WriteFile(to_program, from, length, &bytes, NULL) || bytes != length)
        die("request");
}

static void make_fault(REQUEST *request, ULONG fault, ULONG handling)
{
    memset(request, 0, sizeof *request);
    random_bytes(&request->put, sizeof request->put);
    random_bytes(&request->address, sizeof request->address);
    request->address = 0x1000 + request->address % 0xE000;      /* Windows never puts anything into the first 64 KB */
    request->kind = FAULT;
    request->fault = fault;
    request->handling = handling;
    write_to_program(request, sizeof *request);
}

static BOOL right_record(const EXCEPTION_RECORD *record, const REQUEST *request)
{
    return record->ExceptionCode == codes[request->fault] && record->ExceptionAddress == ready.at[request->fault] && (request->fault != ACCESS ||
        record->NumberParameters == 2 && record->ExceptionInformation[0] == 1 && record->ExceptionInformation[1] == request->address);
}

/* What the program reports after the fault. The parts stay separate, so that one that is expected to be wrong cannot hide another one. */
typedef struct {
    ULONGLONG wrong, changed;           /* one bit for each name in "registers" */
    ULONG handled, by_itself;
    BOOL memory;
    ULONG unused;
} AFTER;

typedef struct {
    ULONGLONG wrong;                    /* at the fault, one bit for each name in "registers" */
    BOOL knows, stopped, waits, handler;
    AFTER after;
} FINDINGS;
C_ASSERT(sizeof(FINDINGS) == 56);       /* no gaps, because memcmp compares them */

#define GENERAL 17

/* The first ones are in the order of CONTEXT. */
static const char *const registers[GENERAL + 16] = { "rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15",
    "rip", "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7", "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15" };
enum { RCX_ = 1, RSP_ = 4, RIP_ = 16 };

/* Values in the order of "registers". */
typedef struct {
    DWORD64 general[GENERAL];
    ULONGLONG xmm[16][2];
} VALUES;

static VALUES at_fault;                 /* as debugger: what the server read while the thread stood at the last fault */

static VALUES values(const REGISTERS *from, DWORD64 rcx, DWORD64 rsp, DWORD64 rip)
{
    VALUES to;

    to.general[0] = from->general[0];
    to.general[RCX_] = rcx;
    memcpy(&to.general[2], &from->general[1], 2 * sizeof to.general[0]);
    to.general[RSP_] = rsp;
    memcpy(&to.general[5], &from->general[3], 11 * sizeof to.general[0]);
    to.general[RIP_] = rip;
    memcpy(to.xmm, from->xmm, sizeof to.xmm);
    return to;
}

static ULONGLONG differences(const VALUES *one, const VALUES *other)
{
    ULONGLONG result = 0;
    ULONG i;

    for (i = 0; i < GENERAL; i++)
        result |= (ULONGLONG)(one->general[i] != other->general[i]) << i;
    for (i = 0; i < 16; i++)
        result |= (ULONGLONG)(memcmp(one->xmm[i], other->xmm[i], sizeof one->xmm[i]) != 0) << (GENERAL + i);
    return result;
}

/* As debugger: the server reads the registers of the thread that failed. */
static ULONGLONG wrong_at_fault(const REQUEST *request)
{
    static CONTEXT context;
    DWORD64 rsp = BROKEN_RSP;
    VALUES right;

    context.ContextFlags = CONTEXT_FULL;
    if (!GetThreadContext(first_thread, &context) ||
        request->fault != BROKEN_STACK && !ReadProcessMemory(program, ready.own_stack, &rsp, sizeof rsp, NULL))
        die("registers at the fault");
    memcpy(at_fault.general, &context.Rax, sizeof at_fault.general);
    memcpy(at_fault.xmm, &context.Xmm0, sizeof at_fault.xmm);
    right = values(&request->put, request->fault == ACCESS ? request->address : 0, rsp, (DWORD64)ready.at[request->fault]);
    return differences(&at_fault, &right);
}

/* The program does not report rcx and rip afterwards. It reports how far rsp has moved. "changed" has a meaning only if the test is the debugger. */
static AFTER after_fault(const REPORT *went_on, const REQUEST *request)
{
    AFTER after = { 0 };
    VALUES found = values(&went_on->found, 0, went_on->found.stack_moved, 0), right = values(&request->put, 0, 0, 0);

    after.wrong = differences(&found, &right);
    found = values(&went_on->found, at_fault.general[RCX_], at_fault.general[RSP_] + went_on->found.stack_moved, at_fault.general[RIP_]);
    if (debugging)
        after.changed = differences(&found, &at_fault);
    after.handled = went_on->handled;
    after.by_itself = went_on->by_itself;
    after.memory = went_on->cell == (request->fault == ACCESS ? request->put.general[0] : 0);
    return after;
}

/* A program without kernel32.dll has only the last handler of ntdll.dll. If it has a debugger, this handler writes messages for the debugger and then
   stops at a breakpoint of its own. ntdll.dll has the same address in every process. */
static BOOL breakpoint_of_ntdll(void)
{
    const EXCEPTION_RECORD *record = &pending.u.Exception.ExceptionRecord;
    HMODULE module;

    return pending.u.Exception.dwFirstChance && record->ExceptionCode == EXCEPTION_BREAKPOINT &&
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCWSTR)record->ExceptionAddress, &module) &&
        module == GetModuleHandleW(L"ntdll.dll");
}

/* As debugger: Windows tells of a fault twice, before and after the handlers in the program. Only the second time is for the server. */
static void fault_from_windows(const REQUEST *request, FINDINGS *findings)
{
    BOOL right;

    expect(A_FAULT, "first news of the fault");
    right = pending.u.Exception.dwFirstChance && right_record(&pending.u.Exception.ExceptionRecord, request);
    continue_program(&pending, DBG_EXCEPTION_NOT_HANDLED);
    expect(A_FAULT, "second news of the fault");
    findings->stopped = breakpoint_of_ntdll();
    if (findings->stopped) {
        continue_program(&pending, DBG_CONTINUE);
        expect(A_FAULT, "second news of the fault");
    }
    findings->knows = right && !pending.u.Exception.dwFirstChance && right_record(&pending.u.Exception.ExceptionRecord, request);
    findings->wrong = wrong_at_fault(request);
}

static BOOL fault_from_program(const REQUEST *request)
{
    static REPORT asked;

    read_report(&asked, ASKED, "question of the program");
    return asked.thread == ready.thread && right_record(&asked.fault, request);
}

static FINDINGS hear_of_fault(WAY way, const REQUEST *request)
{
    FINDINGS findings = { 0 };

    if (way == DEBUGGER)
        fault_from_windows(request, &findings);
    else
        findings.knows = fault_from_program(request);
    return findings;
}

static void print_registers(ULONGLONG which, const char *some, const char *none)
{
    ULONG i;

    printf("%s", which ? some : none);
    for (i = 0; i < ARRAYSIZE(registers); i++)
        if (which >> i & 1)
            printf(" %s", registers[i]);
}

static void print_fault_findings(WAY way, const char *name, const FINDINGS *findings)
{
    printf("%s: the server knows the fault: %s", name, findings->knows ? "yes" : "NO");
    if (way == HANDLER_INSIDE)
        return;
    printf(" (%s a breakpoint of ntdll), its registers: ", findings->stopped ? "after" : "without");
    print_registers(findings->wrong, "WRONG", "right");
}

static void print_after(const AFTER *after)
{
    printf(", handled for the server: %lu, by itself: %lu, then memory: %s, registers: ", after->handled, after->by_itself, after->memory ? "right" : "WRONG");
    print_registers(after->wrong, "WRONG", "right");
}

/* As debugger: sends the thread to the handler in place of the instruction that failed, as SUA does for a signal. */
static void redirect(ULONG fault, ULONGLONG number)
{
    static CONTEXT context;

    context.ContextFlags = CONTEXT_FULL;
    if (!GetThreadContext(first_thread, &context) || !WriteProcessMemory(program, ready.saved, &context, sizeof context, NULL) ||
        !WriteProcessMemory(program, ready.number_for_handler, &number, sizeof number, NULL))
        die("registers of the program");
    context.Rsp = (fault == BROKEN_STACK ? (DWORD64)ready.other_stack : (context.Rsp - 128) & ~(DWORD64)15) - 8;
    context.Rip = (DWORD64)ready.redirected_handler;
    if (!SetThreadContext(first_thread, &context))
        die("redirection");
    continue_program(&pending, DBG_CONTINUE);
}

static FINDINGS one_fault(WAY way, ULONG fault, DWORD quiet)
{
    static REQUEST request;
    static REPORT handler, went_on;
    FINDINGS findings;
    ANSWER answer;

    random_bytes(&answer, sizeof answer);
    make_fault(&request, fault, way == DEBUGGER ? NOBODY : ASK_SERVER);
    findings = hear_of_fault(way, &request);
    Sleep(quiet);
    findings.waits = !report_is_there() && !program_ended();
    if (way == DEBUGGER)
        redirect(fault, answer.number);
    else
        write_to_program(&answer, sizeof answer);
    read_report(&handler, HANDLER, "report of the handler");
    findings.handler = handler.thread == ready.thread && handler.number == answer.number;
    read_report(&went_on, WENT_ON, "report after the fault");
    findings.after = after_fault(&went_on, &request);
    return findings;
}

static void print_findings(WAY way, const char *name, FINDINGS findings)
{
    print_fault_findings(way, name, &findings);
    printf(", the program waits for the server: %s, handler: %s", findings.waits ? "yes" : "NO", findings.handler ? "right" : "WRONG");
    print_after(&findings.after);
    if (way == DEBUGGER)
        print_registers(findings.after.changed, ", changed since the fault:", ", changed since the fault: none");
    printf("\n");
}

static void faults(WAY way)
{
    FINDINGS first[BROKEN_STACK], more;
    ULONG i, same = 0;

    for (i = 0; i < BROKEN_STACK; i++) {
        first[i] = one_fault(way, i, QUIET_MS);
        print_findings(way, names[i], first[i]);
    }
    for (i = 0; i < ROUNDS; i++) {
        more = one_fault(way, i % BROKEN_STACK, 0);
        if (!memcmp(&more, &first[i % BROKEN_STACK], sizeof more)) {
            same++;
        } else {
            printf("no. %lu is different: ", i + 1);
            print_findings(way, names[i % BROKEN_STACK], more);
        }
    }
    printf("%lu of %d more with the same findings\n", same, ROUNDS);
}

/* The threads that the program still has, in the numbers of NT. */
static void print_threads(void)
{
    static BYTE buffer[4 << 20];
    const SYSTEM_PROCESS_INFORMATION *process = (const SYSTEM_PROCESS_INFORMATION *)buffer;
    const SYSTEM_THREAD_INFORMATION *thread;
    ULONG i;

    if (NtQuerySystemInformation(SystemProcessInformation, buffer, sizeof buffer, NULL) < 0)
        die("list of processes");
    while ((DWORD)(ULONG_PTR)process->UniqueProcessId != program_id) {
        if (process->NextEntryOffset == 0) {
            printf("it is not in the list of processes\n");
            return;
        }
        process = (const SYSTEM_PROCESS_INFORMATION *)((const BYTE *)process + process->NextEntryOffset);
    }
    thread = (const SYSTEM_THREAD_INFORMATION *)(process + 1);
    printf("it has %lu thread(s)\n", process->NumberOfThreads);
    for (i = 0; i < process->NumberOfThreads; i++)
        printf("state %lu, wait reason %lu\n", thread[i].ThreadState, thread[i].WaitReason);
}

/* A late end stays a failure. What is printed then shows how far the end has come, and whether it comes later. */
static void wait_for_end(DWORD requested)
{
    ULONGLONG began = GetTickCount64();
    DWORD code = 0;
    int now = next(LIMIT_MS);

    if (now == THE_END)
        return;
    GetExitCodeProcess(program, &code);
    printf("the program did not end: %s, requested exit code 0x%lX, present exit code 0x%lX\n",
        now == A_REPORT ? "a report came" : now == A_FAULT ? "a fault came" : "nothing came in time", requested, code);
    if (now == NOTHING) {
        print_threads();
        printf("%s\n", next(LATE_MS) == THE_END ? "it ended later" : "it did not end later");
        printf("%llu ms after the request\n", GetTickCount64() - began);
    }
    ExitProcess(1);
}

static DWORD exit_code(void)
{
    DWORD code = 0;

    if (!GetExitCodeProcess(program, &code))
        die("exit code");
    return code;
}

/* The signal has no handler, so the server ends the program. SUA gives the number of the signal as exit code, 11 for a bad memory access. */
static void default_action(WAY way)
{
    static REQUEST request;
    FINDINGS findings;

    make_fault(&request, ACCESS, way == DEBUGGER ? NOBODY : ASK_SERVER);
    findings = hear_of_fault(way, &request);
    if (!TerminateProcess(program, 11))
        die("end of the program by the server");
    if (way == DEBUGGER)
        continue_program(&pending, DBG_EXCEPTION_NOT_HANDLED);
    wait_for_end(11);
    print_fault_findings(way, "no handler for the signal", &findings);
    printf(", it ends the program with code 11: %s, the program went on: %s\n", exit_code() == 11 ? "yes" : "NO", report_is_there() ? "YES" : "no");
}

/* The program has its own handler for the fault, so the server must not act. */
static void handled_by_program(void)
{
    static REQUEST request;
    static REPORT went_on;
    AFTER after;
    BOOL first, asked;

    make_fault(&request, INSTRUCTION, ITSELF);
    expect(A_FAULT, "first news of the fault");
    first = pending.u.Exception.dwFirstChance && right_record(&pending.u.Exception.ExceptionRecord, &request);
    continue_program(&pending, DBG_EXCEPTION_NOT_HANDLED);
    asked = next(LIMIT_MS) == A_FAULT;
    if (asked) {
        printf("a fault that the program handles itself: the server was asked to handle it\n");
        ExitProcess(1);
    }
    read_report(&went_on, WENT_ON, "report after the fault");
    after = after_fault(&went_on, &request);
    printf("a fault that the program handles itself: the server is told first: %s, and asked to handle it: no", first ? "yes" : "NO");
    print_after(&after);
    printf("\n");
}

static void end_program(void)
{
    static REQUEST request;
    BYTE random;

    random_bytes(&random, 1);
    memset(&request, 0, sizeof request);
    request.kind = END;
    request.exit_code = 1 + random % 255;
    write_to_program(&request, sizeof request);
    wait_for_end(request.exit_code);
    printf("exit code of the program: %s\n", exit_code() == request.exit_code ? "right" : "WRONG");
}

static void become_debugger(void)
{
    ULONGLONG end = GetTickCount64() + LIMIT_MS;

    if (!DebugActiveProcess(program_id))
        die("start as debugger");
    debugging = TRUE;
    break_in_seen = FALSE;
    while (!break_in_seen) {
        if (fault_event(1) || GetTickCount64() >= end)
            die("first events for the debugger");
    }
}

static void start_program(WAY way)
{
    WCHAR path[MAX_PATH], native[MAX_PATH + 8], line[MAX_PATH + 60];
    UNICODE_STRING image, dos_image, command;
    HANDLE input, output;
    CREATED created = { 0 };
    PVOID parameters;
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
    RtlDestroyProcessParameters(parameters);
    program = created.process;
    first_thread = created.thread;
    program_id = GetProcessId(program);
    first_thread_id = GetThreadId(first_thread);
    CloseHandle(input);
    CloseHandle(output);
    ResumeThread(first_thread);
    debugging = FALSE;
    read_report(&ready, READY, "first report of the program");
    right_programs += created.subsystem == 7 && ready.subsystem == 7 && ready.major == 19 && ready.minor == 90;
    if (way == DEBUGGER)
        become_debugger();
}

static void forget_program(void)
{
    CloseHandle(to_program);
    CloseHandle(from_program);
    CloseHandle(first_thread);
    CloseHandle(program);
}

static BOOL has_system_privilege(void)
{
    static union { TOKEN_PRIVILEGES list; BYTE space[4096]; } have;
    HANDLE token;
    LUID wanted;
    DWORD length, i;

    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token) || !LookupPrivilegeValueW(NULL, L"SeTcbPrivilege", &wanted) ||
        !GetTokenInformation(token, TokenPrivileges, &have, sizeof have, &length))
        die("privileges");
    CloseHandle(token);
    for (i = 0; i < have.list.PrivilegeCount; i++)
        if (!memcmp(&have.list.Privileges[i].Luid, &wanted, sizeof wanted))
            return TRUE;
    return FALSE;
}

/* The way of SUA: the port of the server becomes the exception port of the program. */
static void exception_port(void)
{
    OBJECT_ATTRIBUTES attributes;
    HANDLE port;
    NTSTATUS status;

    printf("the privilege to act as part of the operating system: %s\n", has_system_privilege() ? "HELD" : "not held");
    InitializeObjectAttributes(&attributes, NULL, 0, NULL, NULL);
    status = NtCreatePort(&port, &attributes, 0, 256, 4096);
    if (status < 0) {
        printf("port of the server: status 0x%lX\n", (ULONG)status);
        ExitProcess(1);
    }
    status = NtSetInformationProcess(program, EXCEPTION_PORT, &port, sizeof port);
    printf("the port of the server as exception port of the program: %s, 0x%lX\n", status < 0 ? "refused" : "ACCEPTED", (ULONG)status);
    CloseHandle(port);
}

static void broken_stack_inside(void)
{
    static REQUEST request;
    int now;

    make_fault(&request, BROKEN_STACK, ASK_SERVER);
    now = next(LATE_MS);
    if (now == THE_END) {
        printf("a handler in the program: the server is asked: no, the program ended with 0x%lX\n", exit_code());
    } else {
        printf("a handler in the program: %s\n", now == A_REPORT ? "the server is ASKED" : "NOTHING happens");
        ExitProcess(1);
    }
}

int main(void)
{
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = { 0 };
    JOBOBJECT_BASIC_ACCOUNTING_INFORMATION in_job;
    HANDLE job = CreateJobObjectW(NULL, NULL);

    setvbuf(stdout, NULL, _IONBF, 0);
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS | JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION;
    limits.BasicLimitInformation.ActiveProcessLimit = 2;
    if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits) ||
        !AssignProcessToJobObject(job, GetCurrentProcess()))
        die("job");

    printf("1. the exception port, as in SUA\n");
    start_program(HANDLER_INSIDE);
    exception_port();
    printf("\n2. a handler in the program asks the server\n");
    faults(HANDLER_INSIDE);
    default_action(HANDLER_INSIDE);
    forget_program();

    printf("\n3. the server is the debugger of the program\n");
    start_program(DEBUGGER);
    faults(DEBUGGER);
    handled_by_program();
    default_action(DEBUGGER);
    forget_program();

    printf("\n4. a fault while the stack pointer is broken\n");
    start_program(HANDLER_INSIDE);
    broken_stack_inside();
    forget_program();
    start_program(DEBUGGER);
    print_findings(DEBUGGER, names[BROKEN_STACK], one_fault(DEBUGGER, BROKEN_STACK, QUIET_MS));
    end_program();
    forget_program();

    if (!QueryInformationJobObject(job, JobObjectBasicAccountingInformation, &in_job, sizeof in_job, NULL))
        die("job query");
    printf("\n%lu processes with subsystem 7 created, %lu left besides the test\n", right_programs == in_job.TotalProcesses - 1 ? right_programs : 0,
        in_job.ActiveProcesses - 1);
    printf("done\n");
    return 0;
}
