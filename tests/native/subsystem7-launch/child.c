/* The program that gets started. It uses only ntdll.dll and no C runtime, so it can run without kernel32.dll.
   Its exit code says what it saw: 0x50SSFF, with
     SS  the subsystem number in its own header
     FF  1 if kernel32.dll is loaded, plus 2 if KernelBase.dll is loaded */
#include <windows.h>
#include <winternl.h>

#define MARK 0x50

extern IMAGE_DOS_HEADER __ImageBase;

#ifdef COOKIE
/* COOKIE is 1 for a cookie, and 0 for the header entry alone, without a cookie in it.
   What the C runtime normally adds: a security cookie with the start value of the MSVC runtime, and the header entry
   that names it.
   Windows wants it from a program whose subsystem version is 6.3 or later. */
UINT_PTR __security_cookie = 0x00002B992DDFA232;
const IMAGE_LOAD_CONFIG_DIRECTORY64 _load_config_used = {
    .Size = sizeof(IMAGE_LOAD_CONFIG_DIRECTORY64),
#if COOKIE
    .SecurityCookie = (ULONGLONG)&__security_cookie
#endif
};
#endif

/* Both are exports of ntdll.dll. The first is documented for drivers as ZwTerminateProcess. The second is not documented for
   this use. Its four arguments were checked in the ntdll.dll of build 26300. */
NTSYSAPI NTSTATUS NTAPI NtTerminateProcess(HANDLE process, NTSTATUS status);
NTSYSAPI NTSTATUS NTAPI LdrGetDllHandle(PCWSTR path, PULONG flags, PUNICODE_STRING name, PVOID *module);

static ULONG is_loaded(PCWSTR name)
{
    UNICODE_STRING string;
    PVOID module = NULL;

    RtlInitUnicodeString(&string, name);
    return LdrGetDllHandle(NULL, NULL, &string, &module) >= 0 && module != NULL;
}

void entry(void)
{
    const IMAGE_NT_HEADERS *header = (const IMAGE_NT_HEADERS *)((const char *)&__ImageBase + __ImageBase.e_lfanew);
    ULONG code = (ULONG)MARK << 16 | (ULONG)header->OptionalHeader.Subsystem << 8;

    code |= is_loaded(L"kernel32.dll") | is_loaded(L"KernelBase.dll") << 1;
    NtTerminateProcess((HANDLE)(LONG_PTR)-1, (NTSTATUS)code);
}
