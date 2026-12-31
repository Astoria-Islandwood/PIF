# How Windows starts a SUA program

This test starts SUA programs from Windows and watches them from outside. It shows which process the caller gets, where the
program really runs, and which exit code comes back. It is a historical reference, not a proposal for PIF and not a test of POSIX
conformance. The [study](../../../docs/research/interix/PROCESS-MODEL.md#launch-from-windows) explains the results.

**State:** passed on the reference VM on 2026-12-31, twice in its present form, on x64 and x86.

## How it works

| Case | How the program is started | How it ends |
| --- | --- | --- |
| `CreateProcess, exit(7)` | `CreateProcessW` with the path of the program | `exit(7)` |
| `CreateProcess, SIGTERM` | The same | It sends itself `SIGTERM` |
| `psxrun, exit(7)` | `psxrun.exe -u` with the POSIX path of the program | `exit(7)` |

The program writes what it sees to a file and then waits. The observer compares this with what Windows shows, lets the program go
on, and reads the exit codes. It keeps handles to both processes, so an ID that is used again cannot mislead it. It ends no process.
Each job first checks that a failed wait is an error and is not taken for a running process.
A program that is left alone ends itself after 30 seconds.

`expected-outside.txt` lists the 38 lines for one machine type, in order. The job fails if a line is missing, extra or different, if
the program does not appear, or if the server is gone or replaced.

**Where the expected values come from.** They were taken from the first complete run, after reading the code of `posix.exe`,
`psxrun.exe`, `psxss.exe` and `KernelBase.dll`. They were not written down before the run. The first run had stopped at the third
case, because the call of `psxrun.exe` was wrong. Later the observer learned to recognize the process that the caller got, and one line
was corrected after that.

**What the lines do not show.** The recorded NT parent is what Windows stores. Whoever creates a process can name another parent, so
this is not the creator. "Leads its process group" compares the process ID with the group ID. SUA has no `getsid`, so the session
was not read. "A running process" is the state after two seconds of waiting, not a rule.

**Limits.** One program without a window, started by a program without a console. A start from `cmd.exe`, from Explorer or from a service was
not tested.

## Files

| File | Purpose |
| --- | --- |
| `launched.c` | The program, in strict C89 plus POSIX |
| `expected.txt`, `expected-outside.txt` | What the program reports when it starts without arguments, and what the observer has to report |
| `run.sh` | Builds for x64 and x86, checks both, tests its own checks, then waits for the observer |
| `observe.ps1` | The observer. It needs a 64-bit PowerShell |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the parts that are shared with the other tests.

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in a 64-bit PowerShell as administrator. It needs the SUA SDK, Visual Studio 2012 and an
   NTFS volume.
3. Only `JOB PASSED` and exit code 0 are a pass.

Six broken copies of the present form failed as they should:

- The program ends with 8 in place of 7.
- One line is missing in `expected-outside.txt`.
- The observer does not let the program go on.
- The first case is started with `psxrun.exe`.
- The observer launches nothing.
- The observer waits for `posix.exe` with a handle that may not wait. The job stops with "the wait failed".

Two more copies have this handle and also the old code, which took a failed wait for a running process. With the self-test of the wait,
the job fails. Without it, the job passes, so the old code had this defect.
