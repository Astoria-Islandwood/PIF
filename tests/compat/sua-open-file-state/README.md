# State shared through open files in SUA

This test records what processes on the Windows 8 SUA see of each other's work on an open file, **including one result
that is wrong**. It is a historical reference, not a proposal for PIF and not a test of POSIX conformance. The
[study](../../../docs/research/interix/DEPENDENCIES.md#kernel-driver-psxdrvsys) explains the mechanism.

## Expected behaviour

`expected.txt` holds the complete record. It is the same for x64 and x86.

| ID | Lines | Expectation |
| --- | --- | --- |
| OFS-ATIME | `ATIME` | A child's read moves the access time at once. After the last close the old value is back |
| OFS-APPEND | `APPEND` | `O_APPEND` belongs to the open file, so a child can set it for its parent. Other opens are not affected |
| OFS-MTIME | `MTIME`, `MTIME-OPEN-APPEND`, `MTIME-SETFL-NONE` | A write moves the modification time at once |
| OFS-MTIME-BUG | `MTIME-SETFL-APPEND` | After `F_SETFL` with `O_APPEND`, the time moves only when the file is closed |
| OFS-SETID | `SETID` | A write clears both set-id bits. The number is decimal: 3072 is octal 6000 |
| OFS-REMOVED | `REMOVED` | A removed directory lists no entries. A removed file stays readable |

The runner also requires that the first descriptor of the timing test is below 256 and the second is 256.

`old` is a fixed time in 2001 that the probe sets. `now` is within 60 seconds of the clock. OFS-ATIME depends on NTFS
access-time updates being disabled. The job prints that setting. The `TIME` lines are measurements and are not compared.

## Files

| File | Purpose |
| --- | --- |
| `filestate.c` | The probe, in strict C89 |
| `expected.txt` | The 43 expected observations |
| `run.sh` | Builds the probe with SUA's `cc` for x64 and x86, runs it, checks each result and then tests its own checks |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the parts that are shared with the other tests: `runner.sh` and `job.py`.

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in PowerShell. It takes about 20 seconds and needs the SUA SDK, Visual Studio 2012 and
   an NTFS volume.
3. Only `finished failures=0`, `JOB PASSED` and exit code 0 are a pass. A timeout or a missing result is a failure.

A result counts only if the build succeeded, the program exited with 0, its pointer width is right, its last line is there,
and all 43 observations match. After both builds pass, the runner gives its own checks damaged results: no output, the wrong
pointer width, an empty record on both sides, a missing last line and a non-zero exit code. It also builds two probes in
which one system call fails, and requires that exactly the dependent observations report the error.

Verified on 2026-12-29: `finished failures=0`. Four broken copies of the whole job ended with exit code 1: no compiler, two
32-bit builds, an empty `expected.txt`, and one wrong line in it.
