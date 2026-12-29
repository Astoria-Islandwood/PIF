# Compatibility

## Reference behaviour: Windows 8 SUA

Measured with `tests/reference/posix_probe.c` version 2 on 2026-12-28. The full output is in
[tests/reference/expected](../tests/reference/expected). All 11 calls named in M0.4 were exercised:
`uname`, `getpid`, `getppid`, `getuid`, `getenv`, `open`, `read`, `write`, `close`, `pipe` and `stat`.

| Error case | SUA result, x86 and x64 |
| --- | --- |
| `open` on a missing file | -1, `ENOENT` (2) |
| `open` with `O_CREAT` and `O_EXCL` on an existing file | -1, `EEXIST` (17) |
| `read` on a write-only descriptor | -1, `EBADF` (9) |
| `close` on a closed descriptor | -1, `EBADF` (9) |
| `write` on a closed descriptor | -1, `EBADF` (9) |
| `stat` on a missing file | -1, `ENOENT` (2) |
| `write` to a pipe with no readers, `SIGPIPE` ignored | -1, `EPIPE` (32) |

These are the errors POSIX.1-2024 specifies for these cases, according to the
[M0 review](research/codex/EVIDENCE-MATRIX.md#posix-comparison-for-q7). The probe covers only basic cases. It is
not evidence of POSIX conformance.

### File information on x64

The Windows 8 SUA x64 client is the first historical reference. The
[compatibility test](../tests/compat/sua-x64-stat/README.md) records its `struct stat` results, including wrong ones: dates
wrap from 2038, and block counts wrap from 4 GiB - 511 bytes. Changing any of this for PIF is a separate decision.

### State shared through open files

Another [compatibility test](../tests/compat/sua-open-file-state/README.md) records times, `O_APPEND`, set-id bits and removal
as related processes see them, on x86 and x64. It includes a SUA error: after `fcntl` sets `O_APPEND`, writes do not
change the visible modification time until the file is closed.

### Process creation

A third [compatibility test](../tests/compat/sua-fork/README.md) records what `fork` and `vfork` share, the order of
`pthread_atfork` handlers, and errors for invalid buffers, on x86 and x64.

## Data models

| Type | x86 | x64 |
| --- | --- | --- |
| `int` | 4 | 4 |
| `long` | 4 | 8 |
| pointer, `size_t` | 4 | 8 |
| `off_t`, `ino_t` | 4 | 8 |
| `pid_t`, `uid_t`, `mode_t` | 4 | 4 |
| `struct stat` | 132 | 232 |

**x64 SUA code is LP64: `long` has 8 bytes.** Win64 is LLP64, where `long` has 4.

The compiler does not provide this. MSVC from VS 2012, 14.44 and 14.51 all keep a 4-byte `long`, with or
without the `/Dlp64` option that `cc` passes. For x64 targets, `cc` preprocesses the source, runs the
separate tool `/bin/l2ll` to rewrite `long` as `long long`, and compiles the result. CONFIRMED by reading
the wrapper's comments, by measuring `sizeof(long)` in a program built with `cc`, and by testing the
compilers directly.

The full measurements are in [HISTORICAL-ABI.md](research/interix/HISTORICAL-ABI.md), and the comparison with POSIX,
Windows and UNIX is in [DATA-MODEL.md](research/posix/DATA-MODEL.md). The proposal for PIF is
[ADR-001](decisions/ADR-001-DATA-MODEL.md), which is not yet accepted.

## PE subsystem value

| Finding | Class | Evidence |
| --- | --- | --- |
| POSIX images use PE subsystem value 7 | CONFIRMED | PE specification (R2), and x86 and x64 programs built and run on the VM |
| MSVC 14.51 still accepts `/SUBSYSTEM:POSIX` and writes value 7 | CONFIRMED | Linked an original x64 object, then ran `dumpbin /headers` |
| Windows 11 can run such an image | UNKNOWN | Not attempted; belongs to M2 |

The second row concerns the file format only. It says nothing about loader or subsystem support.
