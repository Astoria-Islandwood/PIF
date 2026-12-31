# Which calls need the SUA server

This test records which POSIX calls make the subsystem server work and which are handled inside the program. It is a historical
reference, not a proposal for PIF and not a test of POSIX conformance. The
[study](../../../docs/research/interix/RUNTIME.md) explains the results.

**State:** passed on the reference VM on 2026-12-30, twice in its present form, with the same routes on x64 and x86. Five runs of
earlier versions gave the same routes. On 2026-12-31 the program got a time limit for its wait for the observer. It passed once
more with the same routes.

## How it works

A program repeats one call 5000 times. Before and after, an observer outside SUA reads from Windows how often the threads of
`psxss.exe` have started to run. The program and the observer wait for each other between two cases.

| Growth during 5000 calls | Result |
| --- | --- |
| 2500 or more | `server` |
| 500 or less | `local` |
| Anything else, or a server thread ended, or its count went back | `unclear`, which always fails the test |

The first case calls an empty function. It shows how much the server runs for other reasons. Some cases are a pair of calls,
such as `open-close`. "Low" is a descriptor below 256, "high" is descriptor 256.

The program also checks that every call works. The job fails if a call fails, a route differs from `expected-routes.txt`, a
measurement is missing, or the server is gone or replaced. It also compares the names of the cases, in order, in both expected
files and in the output of the program. A missing, extra, renamed, repeated or moved case fails. `expected-routes.txt` may contain
only `local` and `server`. Any other word, such as `unclear`, stops the job before the program starts.

**Limits.** The result is a total over 5000 calls. It does not show which request was sent, or that each single call caused a switch. A server thread that starts and ends
between two measurements is not seen. The test covers 48 cases without tracing, in
a program with one thread. `stat` and `fstat` give about seven thread switches for each call on average; the reason
was not studied.

## Files

| File | Purpose |
| --- | --- |
| `callroute.c` | The program, in strict C89 plus POSIX |
| `expected.txt`, `expected-routes.txt` | What the program and the observer have to report. The routes were predicted from the code before the runs. Two predictions were wrong and were corrected after reading the code again, see below |
| `run.sh` | Builds for x64 and x86, checks both, tests its own checks, then runs the steps for the observer |
| `observe.ps1` | The observer. It only reads. It needs a 64-bit PowerShell |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the parts that are shared with the other tests.

## Run

1. On the host: `python make_job.py job.ps1`.
2. On the reference VM, run `job.ps1` in a 64-bit PowerShell as administrator. It needs the SUA SDK, Visual Studio 2012 and an
   NTFS volume.
3. Only `JOB PASSED` and exit code 0 are a pass.

Nine broken copies failed as they should. A tenth, whose observer gives up, was used to check that the job still removes its directory.

- `getpid` replaced by nothing, and `time` replaced by a request.
- In `expected-routes.txt`: one line missing, one name repeated, and `unclear` as a route.
- One name repeated in the output of the program.
- One server thread that disappears during a case: with the correct expected route, with `unclear` as the expected route, and with
  `unclear` while the check of `expected-routes.txt` is switched off.

**Predictions that were wrong.** `access` on an ordinary file was expected to need the server. The first run showed that it does
not. Then the same was expected for `/dev/null`, which was also wrong. After that, `/proc` was predicted from the code to need the
server, and the next run agreed.
