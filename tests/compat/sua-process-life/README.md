# Signals, `exec`, exit and sessions in SUA

This test records how SUA delivers signals, replaces programs, ends processes and handles sessions and terminals. It is a
historical reference, not a proposal for PIF and not a test of POSIX conformance. The
[study](../../../docs/research/interix/PROCESS-MODEL.md#signals) explains the results.

**State:** passed on the reference VM on 2026-12-31, three times in its present form, on x64 and x86. Codex ran
this form once more, and it passed too. The last run used the present [runner](../lib/job.py), which retries its cleanup. Three runs of
earlier versions passed too, but those versions had the errors listed [below](#errors-in-the-test).

## How it works

- **Inside programs:** 66 observations by one program and its children. The same values are expected for x64 and x86.
- **Outside view, signals:** the program sends 100 signals, one after the other, to a child in each of four states. The observer
  reads from Windows how often the hidden signal thread of the child started to run. The program reports how many signals were
  sent and handled, and how the child ended. Anything but 100, 100 and signal 9 is a failure.
- **Outside view, NT processes:** the observer opens a child, lets it end in one of seven ways, and reads its NT exit code. For `exec`
  it also checks that a new NT process exists and who made it.

| Growth for 100 signals | Result |
| --- | --- |
| 100 or more | `ran at least 100 times` |
| 0 | `did not run` |
| Anything else | The number, which is never expected |

The actual totals are printed with the state of the program's own thread, but not compared.

**Which processes the observer uses.** It ends one of them, so it must not take a strange one. Before each use it checks, on the
handle it uses:

- The process runs exactly the file in the private directory of this job.
- Its creation time is the one seen in the list of processes, so its ID was not given to another process.
- There are exactly two such processes, and the older one is the parent of the other.

Any difference stops the job. Only the handle for the case `ended-from-outside` has the right to end a process. Each job first shows on harmless copies
of `cmd.exe` that these checks refuse another pair with the same file name, a replaced process and a wrong parent.

The program reports the ID of its own thread, and the other of its two threads is the hidden one. The job fails if there are not exactly two
threads, a thread or the server is replaced, a process is missing, or any line differs from `expected.txt` or `expected-outside.txt`.

**Limits.** The count shows that the hidden thread ran. It does not show what it did. The state of the program's own thread is read before the first and after
the last signal, not in between. The tested programs have one thread of their own, except in
the case of `exit` in a second thread. The test runs without a console, so `posix.exe` is not covered. Terminals are pseudoterminals.

## Files

| File | Purpose |
| --- | --- |
| `lifestate.c` | The program, in strict C89 plus POSIX. It reads its NT thread ID with a compiler intrinsic |
| `expected.txt`, `expected-outside.txt` | What the program and the observer have to report. Written from the code before the first run, then corrected as described below |
| `run.sh` | Builds for x64 and x86, checks both, tests its own checks, then runs the cases for the observer |
| `observe.ps1` | The observer. It ends one process, the test process of the case `ended-from-outside`. It needs a 64-bit PowerShell |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the parts that are shared with the other tests.

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in a 64-bit PowerShell as administrator. It needs the SUA SDK, Visual Studio 2012 and an
   NTFS volume. It takes about 80 seconds.
3. Only `JOB PASSED` and exit code 0 are a pass.

Eight broken copies failed as they should:

| Broken copy | Result |
| --- | --- |
| Program without ignoring `SIGUSR2`, `FD_CLOEXEC`, ignoring `SIGCHLD`, and `SA_RESTART` | Exactly these four lines differ |
| Program with exchanged group leaders, other Win32 exit codes, a wrong parent ID, and both signals sent to the process | Exactly these six lines differ |
| Child that waits in NT in place of the server, two exchanged signals, `exit(14)` | Exactly the lines of these cases differ |
| Child that does not send signals to itself | `sent 0 handled 0` differs. No other check notices it |
| Program that reports a wrong thread ID | The job stops: the child has no such thread |
| `exec` in a child of the observed process | The job stops: the observed process does not end |
| Observer without the check of the file | The job stops in its first step, before the test starts |
| Observer without the check of the creation time | The same |

## Predictions that were wrong

Each was checked in the code again before the expected value was changed.

| Case | Predicted | Observed | Reason |
| --- | --- | --- | --- |
| Wait with `SIGCHLD` ignored | `ECHILD` | Process ID | The parent was already waiting. The test now has both cases |
| `SIGTSTP` with a handler in an orphaned group | Dropped | The handler ran | Only for the leader of the group is the signal dropped in spite of a handler |
| `SIGTERM` to a Win32 program, NT exit code | 15 | `0x4099FF0F` | The server marks such exit codes |
| POSIX process ended from outside with code 77 | Exit status 77 | Signal 9 | The server sees only the lost connection |

The five cases that were added after the review (order of two sets of pending signals, two Win32 exit codes, two group leaders) were
predicted from the code and were right in the first run.

## Errors in the test

- **Thread identity.** The observer first took the older of the two threads as the program's own. Both can have the same start time, so it
  sometimes confused them: the case `waiting-in-the-server` changed between two runs. The expected value was right.
- **Process identity.** The observer first chose processes by file name and parent only. It could have ended a strange process with the same name.
- **Missing count.** The program printed how many signals were handled, but nothing compared it. A run without any delivery to itself would have passed.
- **Threshold.** Up to 10 runs of the hidden thread counted as "not used". Now only 0 does.
