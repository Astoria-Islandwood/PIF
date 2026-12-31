# Can Windows 11 run a program with subsystem 7?

This test starts tiny programs in two ways: with `CreateProcess`, and with the native call `RtlCreateUserProcess` below it. It shows
where Windows 11 refuses a program that is marked as POSIX. The [study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-start)
explains the results.

**A pass does not mean that PIF works.** It says nothing about the registration of a subsystem, about POSIX functions, or about a start
from ordinary Windows programs. The programs only look at themselves and end.

**State:** passed on the Windows 11 host, build 26300, x64, on 2026-12-31.

## Programs

All are built from `child.c`. They use only `ntdll.dll`.

| Program | Subsystem | Subsystem version | Security cookie | Purpose |
| --- | --- | --- | --- | --- |
| `console` | 3 | 6.0 | No | Control: an ordinary Windows type |
| `console-10.0` | 3 | 10.0 | No | Control: this Windows program is refused in the same way |
| `native` | 1 | 6.0 | No | Control: another type that `CreateProcess` refuses |
| `posix` | 7 | 6.0 | No | The question |
| `posix-6.2`, `-empty`, `-cookie` | 7 | 6.2 | No, empty, yes | The version rule: below the limit |
| `posix-6.3`, `-empty`, `-cookie` | 7 | 6.3 | No, empty, yes | The version rule: at the limit |
| `posix-default`, `posix-default-cookie` | 7 | 19.90, the default of the linker | No, yes | The version rule: what a build gets by default |
| `missing` | - | - | - | Control: no file, so no process |

"Empty" means that the header entry for the cookie is there, but names no cookie. Windows treats it like no cookie, so the cookie decides, not the
entry.

**The runner reads the subsystem, the version and the cookie from each finished file** and compares them with `expected-headers.txt`, before it starts
anything. Without this, a program with a wrong version could pass, because two versions can behave in the same way.

## Reading a line

- **`1 created`:** the number of new processes in the job of the test. A process counts even if Windows discards it at once.
- **`subsystem 7`:** the number that Windows reports for the new process.
- **`exit code 0x500700`:** the program ran and says so itself. The middle digits are its subsystem number. The last digits are 03 if
  `kernel32.dll` and `KernelBase.dll` are loaded and 00 if neither is.
- **`error 129`:** `CreateProcess` refused the program. **`0xC000007B`:** Windows ended the process before the program ran.

## Where the expected values come from

They were written down before each run. **The first run failed.** Then the test had two POSIX programs, with versions 19.90 and 10.0,
and both were expected to run. They ended with `0xC000007B`. Copies in which one header field was changed showed that the subsystem version is the cause, not the
number 7. The second form was predicted from that and passed. The review then asked for versions 6.2 and 6.3 with and without a cookie. They were added, predicted, and
passed in the first run. The check of the headers and the programs with an empty cookie came last, with the same result.

## Run

```powershell
.\Invoke-LaunchTest.ps1 -WorkDirectory $env:TEMP\pif-subsystem7
```

It needs Visual Studio 2026 with the C++ tools and a Windows SDK. Administrator rights are not needed. Only `PASSED` and exit code 0 are a pass.

The test changes no setting. It touches only processes that it created. They are in a job that ends with the test, and each has five seconds.

The programs get no console. An earlier form did not say so in the native call. Windows then opened a terminal for `console`, which could show an error,
because the program had already ended.

### Check of the test itself

```powershell
.\Test-LaunchRunner.ps1 -WorkDirectory $env:TEMP\pif-subsystem7-runner
```

This needs PowerShell 7 and takes about a minute. It runs the test unchanged and in seven broken copies. Each copy has to fail **for the right reason**:

| Copy | Found by |
| --- | --- |
| `posix-6.3-cookie` is built as version 6.2 | Header |
| `posix-6.3-cookie` is built with subsystem 1 | Header |
| `posix-6.2-cookie` is built without a cookie | Header |
| The cookie has a wrong start value | Header |
| The programs report a wrong mark | Result |
| A line is missing in `expected.txt` | Result |
| The POSIX programs never end | Result, after the time limit |

With the check of the headers taken out, this script failed: the first and the third copy then passed the test unnoticed.

## Limits

One computer, one build, x64 only. The programs are built with `/GS-`. So the cookie cases show only that Windows accepts the program, not that the
buffer protection of the compiler works. The native calls are not documented. Their arguments were checked in the `ntdll.dll` of this build
and can change in another one.
