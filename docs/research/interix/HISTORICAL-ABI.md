# Historical ABI of the Windows 8 SUA

Measured on 2026-12-28 on the reference VM: Windows 8 Enterprise x64 build 9200, SUA SDK 10.0.7063.0, Visual
Studio 2012 Update 5. Unless marked otherwise, entries are OBSERVED on this one installation. They describe C
code built with this SDK, not every release of Interix or SUA.

## Summary

- 32-bit SUA programs are ILP32. 64-bit SUA programs are LP64.
- The compiler is not an LP64 compiler. The wrapper rewrites `long` in the source, while the C library and the
  headers expect LP64.
- Without the rewriting the same SDK produces LLP64 programs that build without errors and misread library
  results.
- Arguments are passed by the ordinary Microsoft conventions, as in Windows programs.
- `time_t` has 32 bits even in 64-bit programs. `wchar_t` has 16 bits, and `long double` has 64.

## Toolchains and targets

| Item | State |
| --- | --- |
| `cc`, `c89` | Korn shell scripts that call the Microsoft compiler and linker. `cc` enables extensions; `c89` requests strict C |
| Microsoft compiler | VS 2012: x86, x64 and an x86-hosted x64 cross compiler, plus ARM, which SUA does not support |
| GCC | Not installed, although one of its directories exists |
| `-m x86` | Works. Machine `0x014C`, PE subsystem 7 |
| `-m amd64` | Works. Machine `0x8664`, PE subsystem 7 |
| `-m ia64` | The option and some libraries exist, but no compiler for it is installed. Not tested |
| No `-m` option | The wrapper uses `PROCESSOR_ARCHITECTURE`. It built an x64 program in a 64-bit shell |

An x64 system does not imply x64 programs. SUA's own `/bin` holds 91 x64 and 79 x86 POSIX images. For example,
`ksh` and `ls` are x64, while `make` and `vi` are x86.

## How `cc` creates LP64

For x64 the wrapper preprocesses the source, runs `/bin/l2ll`, and compiles the result (CONFIRMED by reading the
wrapper). According to its comments, `l2ll` changes `long` to `long long` outside strings, leaves `long double`
alone, and extends literals that end in `L`. The option `-N nol2ll` turns this off. The probe was built both ways:

| Check on x64 | With rewriting | With `-N nol2ll` |
| --- | --- | --- |
| Data model | LP64 | LLP64 |
| `sizeof(long)`, `sizeof(1L)` | 8, 8 | 4, 4 |
| `off_t`, `ino_t` | 8 | 4 |
| `struct stat` | 232 bytes | 132 bytes |
| `LONG_MAX` in the headers | 64-bit | 64-bit, which no longer matches the type |
| `fstat` on a 21-byte file gives `st_size` 21 | Yes | **No** |
| `printf("%ld", -3)` | `-3` | **`4294967293`** |
| Variadic function that reads a `long` set to `LONG_MIN` | Match | **Differ** |

The library therefore has a fixed LP64 interface. Calling it from code with a 4-byte `long` fails without any
compiler error. The same applies to an x64 program compiled directly with `cl`, because only the wrapper runs
`l2ll` (INFERRED).

The rewriting has a cost. In C++, `long` and `long long` become one type, so a file that overloads a function
on both compiles for x86 and fails for x64.

## `#define long` in the SDK headers

Nine headers, including `sys/types.h` and `sys/stat.h`, contain `#define long ssize_t`. In the parts that were read, it
is active only when both `_PSX_KERNEL` and `_WIN64` are defined, and it is undone after the declarations. The
wrapper does not define `_PSX_KERNEL`, so applications never see it.

INFERRED: Microsoft used it to compile LLP64 subsystem code against the structures of LP64 applications. If so,
SUA itself had two data models with a shared boundary. This records the historical method. It is not a
recommendation for PIF.

## Types

Sizes in bytes. Alignment equals size for every type in this table.

| Type | x86 | x64 | Signed |
| --- | --- | --- | --- |
| `int` | 4 | 4 | Yes |
| `long` | 4 | 8 | Yes |
| `unsigned long` | 4 | 8 | No |
| `long long` | 8 | 8 | Yes |
| `void *` | 4 | 8 | |
| `size_t` | 4 | 8 | No |
| `ssize_t`, `intptr_t`, `ptrdiff_t` | 4 | 8 | Yes |
| `off_t` | 4 | 8 | Yes |
| `ino_t` | 4 | 8 | No |
| `time_t`, `clock_t` | 4 | 4 | Yes |
| `pid_t` | 4 | 4 | Yes |
| `mode_t`, `nlink_t`, `uid_t`, `gid_t`, `dev_t` | 4 | 4 | No |
| `wchar_t` | 2 | 2 | No |
| `double`, `long double` | 8 | 8 | |
| `va_list` | 4 | 8 | |

## Structures

Each cell gives offset and size in bytes.

| Member | x86 | x64 |
| --- | --- | --- |
| **`struct stat`** | total 132, align 4 | total 232, align 8 |
| `st_mode` | 0, 4 | 0, 4 |
| `st_ino` | 4, 4 | 8, 8 |
| `st_dev` | 8, 4 | 16, 4 |
| `st_rdev` | 12, 4 | 20, 4 |
| `st_nlink` | 16, 4 | 24, 4 |
| `st_uid` | 20, 4 | 28, 4 |
| `st_gid` | 24, 4 | 32, 4 |
| `st_size` | 28, 4 | 40, 8 |
| `st_atime`, `st_mtime`, `st_ctime` | 32, 36, 40; 4 each | 48, 52, 56; 4 each |
| **`struct timespec`** | total 8, align 4 | total 16, align 8 |
| `tv_sec` | 0, 4 | 0, 4 |
| `tv_nsec` | 4, 4 | 8, 8 |
| **`struct timeval`** | total 8, align 4 | total 8, align 4 |
| `tv_sec`, `tv_usec` | 0, 4; 4 each | 0, 4; 4 each |

The rest of `struct stat` holds block counts, SUA-specific fields and reserved space. Those were not measured.

## Calling conventions

Determined from the machine code of [`abi_calls.c`](../../../tests/abi/abi_calls.c), an original test file.

| Aspect | x64 | x86 |
| --- | --- | --- |
| Convention | Microsoft x64 | `cdecl`: the caller removes the arguments |
| First arguments | `rcx`, `rdx`, `r8`, `r9`, or `xmm0` to `xmm3`, by position | Stack, pushed right to left |
| Further arguments | Stack, above 32 bytes of shadow space | Stack |
| Variadic `double` | In both the `xmm` and the integer register | Stack, 8 bytes |
| 8-byte structure result | `rax` | `eax` and `edx` |
| 16-byte structure result | Through a hidden pointer | Through a hidden pointer |

MSVC 14.51 on Windows 11 places every x64 argument in the same registers and stack slots, which agrees with the
Microsoft documentation (R15). Not tested: C++ exceptions, unwinding, structures passed by value to non-variadic
functions, and callbacks from the subsystem.

Variadic calls worked on both targets, within the program and into the C library, for `int`, `long`,
`long long`, `double`, pointers and an 8-byte structure.

## Predefined macros

| Macro | `cc`, x86 | `cc`, x64 |
| --- | --- | --- |
| `__INTERIX`, `__OPENNT` | 1 | 1 |
| `unix` | 1; not defined by `c89` | 1; not defined by `c89` |
| `lp64` | Not defined | 1 |
| `_LP64`, `__LP64__`, `_ILP32` | Not defined | Not defined |
| `_M_IX86` | 600 | Not defined |
| `_M_X64`, `_M_AMD64` | Not defined | 100 |
| `_WIN32` | Not defined | Not defined |
| `_WIN64` | Not defined | **1** |
| `_MSC_VER` | 1700 | 1700 |
| `__i386__`, `__x86_64__`, `__unix`, `__unix__` | Not defined | Not defined |

Two traps for portable code follow. On x64, `_WIN64` is defined although `_WIN32` is not. And the conventional
macros for LP64 are missing, so code that tests for them does not detect SUA's model.

## Reproduce

The sources, runners, expected records and build commands are in [`tests/abi`](../../../tests/abi/README.md).
