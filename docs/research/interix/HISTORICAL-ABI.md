# Historical ABI of the Windows 8 SUA

Measured on 2026-12-28 on the reference VM: Windows 8 Enterprise x64 build 9200, SUA SDK 10.0.7063.0, Visual
Studio 2012 Update 5. Unless marked otherwise, entries are OBSERVED on this one installation. They describe C
code built with this SDK, not every release of Interix or SUA.

## Summary

- 32-bit SUA programs are ILP32. 64-bit SUA programs are LP64.
- The compiler is not an LP64 compiler. The wrapper rewrites `long` in the source, while the C library and the
  headers expect LP64.
- With the option `-N nol2ll`, which turns the rewriting off, the same SDK builds LLP64 programs without errors.
  In the test they misread a library result. The two normal builds, x86 and x64, read it correctly.
- In the call shapes that were tested, arguments are passed by the ordinary Microsoft conventions.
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
alone, and extends literals that end in `L`. The option `-N nol2ll` turns this off. The programs were built both
ways. The right-hand column describes a deliberate mismatch, not a supported build:

| Check on x64 | `cc -m amd64` | `cc -m amd64 -N nol2ll` |
| --- | --- | --- |
| Data model | LP64 | LLP64 |
| `sizeof(long)`, `sizeof(1L)` | 8, 8 | 4, 4 |
| `off_t`, `ino_t` | 8 | 4 |
| `struct stat` | 232 bytes | 132 bytes |
| `sizeof(LONG_MIN)`, `sizeof(ULONG_MAX)` | 8, 8 | 8, 8, which no longer matches `long` |
| Macro `lp64` | 1 | 1, although `long` has 4 bytes |
| The program's own variadic function, with typed arguments | 8 of 8 values arrive | 8 of 8 values arrive |
| `fstat` on a 21-byte file gives `st_size` 21 | Yes | **No**, it gives the owner's user ID |
| `sizeof(FILE)` | 152 | **144** |
| `sprintf("%ld", (long) -3)` in the C library | `-3` | **`4294967293`** |

The wrong file size has a simple cause: with a 4-byte `long` the program reads `st_size` at offset 28, where the
library stores `st_uid`. The size of `FILE` matters because `stdin`, `stdout` and `stderr` are elements of an array in
the library. In the mismatched build the program computes a wrong address for `stderr`, and text written there was lost.

In these cases the x64 C library expects LP64 callers. A caller with a 4-byte `long` gets wrong values and no
compiler error. Such calls are undefined, so the values show what this build did and nothing more. An x64 program compiled directly with `cl` should have the same problem, because only the wrapper runs `l2ll`
(INFERRED). Neither `lp64` nor `LONG_MAX` reveals the mismatch. Only `sizeof(long)` does.

The rewriting has a cost. In C++, `long` and `long long` become one type, so a file that overloads a function
on both compiles for x86 and fails for x64. The decorated names agree: `which(long)` is `?which@@YAHJ@Z` in the x86
object and `?which@@YAH_J@Z`, the name for `__int64`, in the x64 object.

## `#define long` in the SDK headers

Nine headers, including `sys/types.h` and `sys/stat.h`, contain `#define long ssize_t`. In the parts that were read, it
is active only when both `_PSX_KERNEL` and `_WIN64` are defined, and it is undone after the declarations. The
wrapper does not define `_PSX_KERNEL`, so applications never see it.

INFERRED: Microsoft used it to compile LLP64 subsystem code against the structures of LP64 applications. If so,
SUA itself had two data models with a shared boundary. This records the historical method. It is not a
recommendation for PIF.

## Types

Sizes in bytes. The alignment, measured as the offset behind one `char` under the default packing, equals the size
for every type in this table. The last column gives the declaration in the SDK headers.

| Type | x86 | x64 | Signed | Declared as |
| --- | --- | --- | --- | --- |
| `int` | 4 | 4 | Yes | |
| `long` | 4 | 8 | Yes | On x64 compiled as `long long` |
| `unsigned long` | 4 | 8 | No | On x64 compiled as `unsigned long long` |
| `long long` | 8 | 8 | Yes | |
| `void *` | 4 | 8 | | |
| `size_t` | 4 | 8 | No | `unsigned int`; on x64 `unsigned __int64` |
| `ssize_t` | 4 | 8 | Yes | `int`; on x64 `__int64` |
| `intptr_t`, `ptrdiff_t` | 4 | 8 | Yes | `ssize_t` |
| `off_t`, `blksize_t`, `blkcnt_t` | 4 | 8 | Yes | `long` |
| `ino_t` | 4 | 8 | No | `unsigned long` |
| `time_t`, `suseconds_t`, `pid_t` | 4 | 4 | Yes | `int32_t` |
| `clock_t` | 4 | 4 | Yes | `int32_t` |
| `mode_t`, `nlink_t`, `uid_t`, `dev_t` | 4 | 4 | No | `u_int32_t` |
| `gid_t` | 4 | 4 | No | `uid_t` |
| `wchar_t` | 2 | 2 | No | `unsigned short` |
| `double`, `long double` | 8 | 8 | | |
| `va_list` | 4 | 8 | | |

Equal size and signedness do not make two C types the same. On x86, `off_t` is `long` while `ssize_t` is `int`. The
fixed-width and pointer-sized declarations explain why only some types grow on x64: `off_t` and `ino_t` depend on the
rewriting, while `size_t` does not.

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
| `st_blksize`, `st_blocks` | 44, 48; 4 each | 64, 72; 8 each |
| **`struct timespec`** | total 8, align 4 | total 16, align 8 |
| `tv_sec` | 0, 4 | 0, 4 |
| `tv_nsec` | 4, 4 | 8, 8 |
| **`struct timeval`** | total 8, align 4 | total 8, align 4 |
| `tv_sec`, `tv_usec` | 0, 4; 4 each | 0, 4; 4 each |

Not measured: the remaining members of `struct stat`, which are the SUA-specific `st_attrs` and `st_info` and a
reserved array. The library was tested for `st_mode` and `st_size` only, so nothing shows whether it fills the other
members as declared.

`struct timespec` on x64 is a warning for any boundary. SUA and MSVC agree on its size (16), its alignment (8)
and both offsets, but the widths of the members are swapped. The [comparison](../posix/DATA-MODEL.md#same-layout-different-meaning)
shows the consequence.

## Calling conventions

Determined from the machine code of [`abi_calls.c`](../../../tests/abi/abi_calls.c), an original test file.

The table covers one fixed call, one variadic call and two structure results.

| Aspect | x64 | x86 |
| --- | --- | --- |
| Convention | Microsoft x64 | `cdecl`: the caller removes the arguments |
| First arguments | `rcx`, `rdx`, `r8`, `r9`, or `xmm0` to `xmm3`, by position | Stack, pushed right to left |
| Further arguments | Stack, above 32 bytes of shadow space | Stack |
| Variadic `double` | In both the `xmm` and the integer register | Stack, 8 bytes |
| 8-byte structure result | `rax` | `eax` and `edx` |
| 16-byte structure result | Through a hidden pointer | Through a hidden pointer |

For these functions MSVC 14.51 on Windows 11 uses the same registers and stack slots on x64, which agrees with the
Microsoft documentation (R15). Not tested: C++ exceptions, unwinding, structures passed by value to non-variadic
functions, and callbacks from the subsystem.

Variadic calls were tested in two ways, on both targets:

- Between two separately compiled files of one program: `int`, `long`, `long long`, `double`, a pointer and an
  8-byte structure all arrived intact, with and without optimization.
- Into the C library, through `sprintf`: `int`, `long`, `unsigned long`, `double` and a string.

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

Three traps for portable code follow. On x64, `_WIN64` is defined although `_WIN32` is not. The conventional macros for
LP64 are missing, so code that tests for them does not detect SUA's model. And `lp64` stays defined with `-N nol2ll`,
so it does not prove that `long` has 8 bytes. Compare `sizeof(long)` and the limits at compile time instead.

## Reproduce

The sources, runners, expected records and build commands are in [`tests/abi`](../../../tests/abi/README.md).
