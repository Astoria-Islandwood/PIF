# Data models: SUA, POSIX, Windows and UNIX

Date: 2026-12-28. This study compares four kinds of compatibility that are easily confused. The measurements
come from [`tests/abi`](../../../tests/abi/README.md). The SUA details are in
[HISTORICAL-ABI.md](../interix/HISTORICAL-ABI.md), and the proposal for PIF is in
[ADR-001](../../decisions/ADR-001-DATA-MODEL.md).

## The four goals differ

| Goal | What it requires | Data model on x64 |
| --- | --- | --- |
| Historical SUA ABI | Running or linking existing SUA binaries | SUA's own LP64 variant, including 32-bit `time_t` |
| Modern POSIX source | Compiling source written to POSIX | Not fixed by POSIX, but LLP64 alone does not qualify |
| Windows native ABI | Calling Windows DLLs and using Windows headers | LLP64 |
| Conventional UNIX LP64 | Compiling UNIX source that assumes more than POSIX promises | LP64, 32-bit `wchar_t`, `_LP64` macros |

No single model meets all four. The sharpest conflict is `time_t`: SUA binaries need 32 bits, and POSIX.1-2024
requires at least 64.

## Measurements

SUA was measured on the Windows 8 VM, and MSVC 14.51 on Windows 11 build 26300. The UNIX column shows what
Clang 20.1.8 reports for its FreeBSD x86-64 target. That was a front-end check: no code was generated or run.

| Property | SUA x86 | SUA x64 | MSVC x86 | MSVC x64 | UNIX LP64 |
| --- | --- | --- | --- | --- | --- |
| Data model | ILP32 | LP64 | ILP32 | LLP64 | LP64 |
| `long` | 4 | 8 | 4 | **4** | 8 |
| `long long` | 8 | 8 | 8 | 8 | |
| pointer, `size_t`, `intptr_t` | 4 | 8 | 4 | 8 | pointer: 8 |
| `ssize_t` | 4 | 8 | None | None | |
| `off_t` | 4 | 8 | 4 | **4** | |
| `time_t` | 4 | **4** | 8 | 8 | |
| `ino_t` | 4 | 8 | 2 | 2 | |
| `pid_t`, `mode_t` | 4 | 4 | None | None | |
| `wchar_t` | 2 | 2 | 2 | 2 | **4** |
| `long double` | 8 | 8 | 8 | 8 | 16 |
| `struct stat` | 132 | 232 | 48 | 48 | |
| `struct timespec` | 8 | 16 | 16 | 16 | |
| `struct timeval` | 8 | 8 | 8 | 8 | |
| `unsigned long` holds every `uintptr_t` value | Yes | Yes | Yes | **No** | |
| Calling convention, tested calls | `cdecl` | Microsoft x64 | `cdecl` | Microsoft x64 | Different |

Empty cells were not measured. "None" means that the Windows headers do not define the type. In MSVC,
`struct timeval` comes from the sockets header. `struct stat` has a different member order in SUA and MSVC.

In the [call shapes that were tested](../interix/HISTORICAL-ABI.md#calling-conventions), SUA x64 and MSVC x64
therefore pass arguments in the same way. They disagree on the size of `long`, `off_t`, `ino_t` and `time_t`, and on the
structures that contain them. The SUA column describes the normal builds, not the mismatched `-N nol2ll` build.

### Same layout, different meaning

`struct timespec` shows why a boundary must convert values, and why checking its layout is not enough. The review
pointed this out. On x64 both compilers report 16 bytes, alignment 8 and members at offsets 0 and 8:

| Member | SUA x64 | MSVC x64 | If all 16 bytes are copied |
| --- | --- | --- | --- |
| `tv_sec`, offset 0 | 4 bytes | 8 bytes | MSVC reads 4 padding bytes as the upper half of the seconds |
| `tv_nsec`, offset 8 | 8 bytes | 4 bytes | SUA reads 4 padding bytes as the upper half of the nanoseconds |

A copy looks correct as long as the padding happens to be zero and the seconds are not negative. A useful test
therefore fills the padding, uses negative values and compares the values that arrive.

## What POSIX.1-2024 requires

Sources: the [`sys/types.h`](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/sys_types.h.html),
[`time.h`](https://pubs.opengroup.org/onlinepubs/9799919799/basedefs/time.h.html) and
[`c17`](https://pubs.opengroup.org/onlinepubs/9799919799/utilities/c17.html) pages (R10). The relevant
passages were read directly.

The standard names four programming environments. An implementation must support one of them as its default:

| Environment | `int` | `long` | pointer | `off_t` | Same widths as |
| --- | --- | --- | --- | --- | --- |
| `ILP32_OFF32` | 32 | 32 | 32 | 32 | SUA x86, MSVC x86 |
| `ILP32_OFFBIG` | 32 | 32 | 32 | at least 64 | None measured |
| `LP64_OFF64` | 32 | 64 | 64 | 64 | SUA x64 |
| `LPBIG_OFFBIG` | at least 32 | at least 64 | at least 64 | at least 64 | SUA x64 |

- **POSIX does not require LP64.** Two of the four environments are 32-bit.
- **LLP64 matches none of them.** Its pointer has 64 bits and its `long` has 32.
- **`size_t` and `ssize_t` must fit in `long`** in at least one supported environment. On MSVC x64, `size_t` is
  wider than `long`.
- **An x64 system can still qualify without LP64**, for example with an ILP32 default and LLP64 as an addition
  (INFERRED).
- **`time_t` must have at least 64 bits.** SUA does not meet this on either target.
- **`tv_nsec` in `struct timespec` has type `long`.** Its values fit in 32 bits, so this is not an obstacle.

Matching widths do not show conformance. They are one precondition.

## What an LLP64 environment breaks

These follow from the measurements. How often they occur in real software is UNKNOWN.

- Code that stores a pointer or a `size_t` in a `long` loses the upper half.
- Code that prints `size_t` or `off_t` with `%ld` or `%lu` reads the wrong width.
- Any library whose binary interface contains `long` must agree with its callers. SUA's `-N nol2ll` option gives an
  example where it does not: one call returned a wrong file size and another printed a wrong number, without a
  diagnostic. Variadic calls themselves still work when caller and receiver agree on the types.

## What an LP64 environment on Windows breaks

- The Windows headers define `LONG` as `long` and `DWORD` as `unsigned long`. Under an LP64 compiler these become
  8 bytes, so the headers cannot be used unchanged (INFERRED from `winnt.h` and `minwindef.h`).
- Each Windows structure or call that contains such a type needs a boundary with explicit widths.
- MSVC has no LP64 mode. SUA worked around this by rewriting source, which merges two C++ types.

## Clang targets for Windows

Checked with the front end of Clang 20.1.8, through the `clang-tidy` that comes with Visual Studio. No Clang
compiler was installed then, so nothing was compiled, linked or run. The compiler, also 20.1.8, is installed now. Its built-in macros give the same sizes for the
three Windows targets (OBSERVED on 2027-01-01). Code for `x86_64-pc-windows-cygnus` was compiled and run later the same day, in the
[boundary test](../../../tests/abi/lp64-boundary/README.md).

| Target | `long` | `wchar_t` | `long double` | `va_list` | Default calls | Macros |
| --- | --- | --- | --- | --- | --- | --- |
| `x86_64-pc-windows-msvc` | 4 | 2 | 8 | 8 | Microsoft | `_WIN32` |
| `x86_64-pc-windows-gnu` | 4 | 2 | 16 | 8 | Microsoft | `_WIN32` |
| `x86_64-pc-windows-cygnus` | **8** | 2 | 16 | **24** | Microsoft | `__LP64__` |
| `x86_64-unknown-freebsd` | 8 | 4 | 16 | 24 | Not Microsoft | `__LP64__` |

An LP64 target for Windows therefore exists in a current compiler (OBSERVED). It does not match MSVC in two ways:
`long double` has 16 bytes, and `va_list` has the size used by UNIX targets although the default calls are
Microsoft's. The review also found that its `va_list` is not the type Microsoft code uses, so one can never be passed
to the other. Variadic calls between it and MSVC code worked in the [boundary test](../../../tests/abi/lp64-boundary/README.md), with seven
arguments of integer, floating-point and pointer types (OBSERVED).

## Limits

One SUA installation and one MSVC toolset were run. The second installed toolset, 14.44, has no x64 or x86 run-time
libraries here, so only its `long` size is known from an earlier compile test. No real UNIX software was
compiled under either model.
