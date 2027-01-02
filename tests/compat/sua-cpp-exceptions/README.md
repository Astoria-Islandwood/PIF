# C++ exceptions in SUA

This test asks what SUA x64 does when a C++ exception is not caught, when it leaves a function that must not throw, and when `catch(...)` meets a bad memory access. It is a historical
reference, not a proposal for PIF and not a test of the C++ standard. The [T2 plan](../../../docs/research/posix/CPP-EXCEPTIONS-TEST-PLAN.md#the-same-questions-to-sua-before-b6-and-c5-are-fixed) needs the answers.

**State:** written on 2027-01-02, corrected after eight reviews (T2-SUA-01 to -13). The run is accepted by the owner. **The five controls ran twice on the reference VM, with the same result. The [second run](#second-run-the-controls) passed.** In the [first run](#first-run-the-controls), six self-tests of the script did not fit the tools of SUA. **[All cases](#full-run-the-answers) ran once, and five of the eight questions were answered as predicted.** `expected.txt` still holds the predictions as they were written before.

## Full run: the answers

2027-01-02, one job, approved by the owner: one build without and one with `-O`, 13 cases each. **Both builds gave the same lines** (OBSERVED, one run each, x64, model `EHsc`). All controls were right.

| Case | Observed | Predicted |
| --- | --- | --- |
| `uncaught-handler`: nobody catches the exception, first thread | **The program's own terminate handler runs.** No destructor ran before | **Wrong:** signal 7, no handler |
| `uncaught-default`: the same without an own handler | **The parent sees a normal end with exit status 3**, not a signal | **Wrong:** signal 7 |
| `uncaught-thread`: the same on a second thread, which set its own handler | **The parent sees signal 7. The worker's handler recorded nothing** | As predicted |
| `terminate-default`: a direct call of `std::terminate` | **The parent sees exit status 3** | **Wrong:** signal 6 |
| `throw-spec`: an exception leaves a function with `throw()` | It leaves the function, a destructor runs, and the caller catches it | As predicted |
| `throw-in-destructor`: a second throw on the way back | The own terminate handler runs | As predicted |
| `fault-catch-all`: a bad read inside `catch(...)` | Not caught. Signal 11 | As predicted |
| `fault-catch-all-handler`: the same with a handler for `SIGSEGV` | Not caught. The handler for the signal runs | As predicted |
| `noexcept` | The compiler does not know it | As predicted |

**What this means:**

- **The first thread and a second thread differ** (OBSERVED). The first thread recorded `thrown` and `handler-ran`, and ended with the exit status of the handler. The worker recorded only `thrown`, and the parent saw signal 7. **The worker's handler recorded nothing. The test cannot show whether it was called.** The [code of SUA](#why-the-two-threads-differ) gives a likely explanation (INFERRED).
- **The parent sees exit status 3, not a signal**, after an uncaught exception on the first thread and after a direct call of `std::terminate`, both without an own handler (OBSERVED). SUA's `libstdc++.a` has an [`abort` of its own](#why-the-two-threads-differ), which calls `exit(3)`. That the test program contains this one is INFERRED. Microsoft documents the same number for one path of its [`abort`](https://learn.microsoft.com/cpp/c-runtime-library/reference/abort), but that one calls `_exit`. `abort` in a C program was not tried.
- **B6b stays open for SUA**, because its compiler does not know `noexcept`.

**The job ended with `JOB FAILED`, because three predictions were wrong.** Nothing else failed. All 44 self-tests passed, and so did the program with the wrong record. The job removed its directory, no process was left, and the VM was the same before and after. Three entries of the source `SUA` with the number 1016 stay in the event log. **They fit the three worker cases:** one in each build, and one in the program with the wrong record. The output of that program is not in the log, only the verdict on it. The job saved only the number of entries, so which case made which entry is UNKNOWN. About nine were estimated, because the cases on the first thread were expected to give one too.

## Why the two threads differ

Read on 2027-01-02 in the private x64 files of Windows 8 and its SDK, without a test. The descriptions are original. **They give a likely explanation, not a proof.**

| Point | Result |
| --- | --- |
| Start of a second thread in `psxdll.dll` | It directly calls the function that it was given. An exception filter exists there, but only for Win32 programs that use SUA. A program with subsystem 7, like this test, has none (CONFIRMED in the instructions and in the table of handlers) |
| Start of the first thread in `psxdll.dll` | It calls the entry point of the program, also without a filter (CONFIRMED) |
| C++ exceptions in `psxdll.dll` | The code of a C++ exception, `0xE06D7363`, does not occur in the file (CONFIRMED) |
| The server `psxss.exe` | It has no rule for this code. If such an exception reaches it, it takes the default: it selects signal 7 and requests one report in the event log. A bad memory access takes another way, without a report (CONFIRMED in the code) |
| Number of the report | The full status `0xC00003F8` is used once in the code of the server, in the path that reports the exception. Its low 16 bits match the event number 1016 (CONFIRMED). The event log has three new entries with this number (OBSERVED). That they come from here is INFERRED |

The first thread, in the objects of `libstdc++.a` for x64:

| Point | Result |
| --- | --- |
| Around `main` | The startup code calls `main` inside an exception filter. The filter calls a function that can be registered (CONFIRMED) |
| What is registered | The library has an entry in the table of initializers that registers its own filter for C++ exceptions. This filter calls `std::terminate` for the code `0xE06D7363` (CONFIRMED). That the table runs before `main` is INFERRED: the function for it is in `libcsafe.a`, or another library that was not read |
| `std::terminate` | It calls the handler of the calling thread, if there is one, and then `abort`. `set_terminate` stores the handler for the calling thread only (CONFIRMED) |
| `abort` | **It has no call that raises a signal.** It empties the output buffers, sets `SIGABRT` to its default, unblocks it, and then calls `exit(3)` (CONFIRMED for this library only) |

**The first thread (INFERRED, and it fits the observations):** the filter around `main` receives the exception and calls `std::terminate`. A filter runs before the stack is unwound, so no destructor ran before the handler. Without an own handler, `abort` ends the process with exit status 3. In this explanation, no exception of the first thread reaches the server. **Whether one did is UNKNOWN.** Three entries instead of about nine fit the explanation, but do not prove it.

**The worker (INFERRED):** no such filter was found around a thread function, neither in `psxdll.dll` nor in `libstdc++.a`. So the handler that it set likely never ran. **Whether it ran is UNKNOWN.** If the exception reaches the server, the default there gives the signal 7 that the parent saw.

**Limits.**

- Only these objects were read, not the finished test program and not `libcsafe.a`.
- The SDK library `libpsxdll.a` offers the thread function only as `__pthread_create`. So a `pthread_create` of another library can lie between, and what it does is UNKNOWN.
- The linker should take `abort` from `libstdc++.a`, which comes first in the command (INFERRED). Another library can have another `abort`, so this says nothing about a C program.
- By the code of the server, each entry in the event log holds the number of the process and the code of the exception. The entries were not read. They could confirm the code, but they do not name the case.

## First run: the controls

2027-01-02, one build, approved by the owner. **The five controls gave exactly the predicted lines** in a 64-bit C++ program built by SUA's `cc` (OBSERVED, one run, one build without `-O`):

| Control | Observed |
| --- | --- |
| `catch-int`, `catch-all` | The exception is caught, after both destructors ran |
| `terminate-handler` | A direct call of `std::terminate` runs the program's own handler |
| `fault` | Signal 11 |
| `fault-handler` | The handler for `SIGSEGV` runs |

The model `EHsc` was confirmed from the listing and the command. So for this build, the compiler of 2012 writes the tables in the layout that the script expects. The job removed its directory. The processes of SUA, its `tmp` directory and the temporary directories were the same before and after, and there was no new entry in the event log.

**The job still ended with `JOB FAILED`.** Six self-tests failed. They damage copies of a good result, and check that the script rejects them. They do not touch the observations. Both causes were reproduced on the host, with the same six messages:

- **`cc` adds `/EHsc` itself** for every C++ source (CONFIRMED in the script `cc` of the VM, and in the printed command). Four self-tests expected another reason than the one that the script then gave. It did reject all four copies.
- **`sed` of SUA keeps the carriage return at the end of a line.** So one self-test changed nothing in its copy, and its check then failed too.

**What this changed.** `EHsc` is the model of an ordinary C++ program that is built with `cc`. This page had expected `none`. So the test now takes what `cc` gives, and no longer sets a model itself.

## Second run: the controls

2027-01-02, one build without `-O`, approved by the owner, with the corrected script. **`JOB PASSED`.** The five controls gave the same lines as in the first run (OBSERVED, two runs, two builds). The model was confirmed before the start. All 36 self-tests passed with the real `cc`, `ksh`, `awk` and `sed` of SUA. The job removed its directory, no process was left, there was no new entry in the event log, and the VM was the same before and after.

## The model

SUA's `cc` uses Microsoft's compiler. In this compiler, the option `/EH` decides what `catch(...)` does with a bad memory access ([documented](https://learn.microsoft.com/cpp/build/reference/eh-exception-handling-model)). So "what SUA did" can have a different answer for each option:

| Name | Option | `catch(...)` and a bad memory access | Destructors while an exception passes | In this test |
| --- | --- | --- | --- | --- |
| `EHsc` | `/EHsc`, which `cc` adds itself to C++ sources | Does not catch it | Run | **Yes, without and with `-O`, for x64 only** |
| `none` | None | Catches it | Not run in functions without `try` | No |
| `EHa` | `/EHa` | Catches it | Run | No |

`none` and `EHa` answer another question: what the options of the compiler do. They can be a separate experiment later. `cc` adds `/EHsc` after the options from the variable `CL`, so it would need the variable `_CL_`, which is read last. That works with the compiler of the host, and was not tried on the VM.

**The model is confirmed before the program is started.** Two sources have to agree:

- **The listing that the compiler writes while it makes the program** (`/Fa`, the only option that the test passes by `CL`). In the table of a function, one bit says whether `catch(...)` is limited to C++ exceptions. Functions that only hold an object have a table only if unwinding is on. Each function that is looked at has to have its table exactly once. That the compiler of 2012 writes the same layout as the one of 2026 is OBSERVED for `EHsc`, without and with `-O`. Another layout is not accepted, and is reported before anything else.
- **The command that `cc` prints.** The log has to name the compiler exactly once, in any spelling, and with `/c`. A line has to start with the exact path by which `cc` starts the compiler, so `echo` with the whole command does not count. `/EHsc` and `/c` have to follow in the same command. The same option in another command, such as `echo` or `link.exe`, confirms nothing. Another option for exceptions is not accepted anywhere in the log. Quotes and tabs do not hide an option. An option file (`@file`) is not accepted, because its content is not seen.

Otherwise the result is `MODEL NOT CONFIRMED`. `_CPPUNWIND` alone is not enough, because it is the same for `/EHsc` and `/EHa`.

## Cases and predictions

Each case is a new process, started with `exec`. It writes each event to a pipe. The parent prints the events and the way in which the process ended. Each way has an exit status of its own for each case.

| Case | Prediction | Basis |
| --- | --- | --- |
| **Controls** | | |
| `catch-int`, `catch-all` | The exception is caught. Two destructors run before, not in `none` | Documented |
| `terminate-handler` | A direct call of `std::terminate` runs the program's own handler | C++ standard |
| `fault`, `fault-handler` | A bad read gives signal 11. A handler for `SIGSEGV` runs | Signal tested in M1, the handler INFERRED |
| **Questions** | | |
| `uncaught-handler`, `uncaught-thread` | **Signal 7, and the program's own terminate handler records nothing.** No destructor runs | INFERRED. In the code of the server, an exception code without a rule of its own becomes signal 7 |
| `uncaught-default` | Signal 7. No handler is installed, so this case only shows the signal | As above |
| `terminate-default` | Signal 6 | HYPOTHESIS: the library calls `abort` |
| `throw-spec` (for B6b) | **The exception leaves the function with `throw()`, and the caller catches it.** This measures `throw()` of the old compiler, not `noexcept` | Microsoft calls this [undefined](https://learn.microsoft.com/cpp/cpp/exception-specifications-throw-cpp). The host compiler gives such a function no table that could stop it |
| `throw-in-destructor` (B6c) | The own terminate handler runs. In `none`, the destructor does not run, so the first exception is caught | C++ standard, INFERRED for SUA |
| `fault-catch-all`, `fault-catch-all-handler` (C5) | `EHsc`: signal 11, or the handler for `SIGSEGV`. `none` and `EHa`: `catch(...)` catches the fault, and the handler does not run | Documented for Windows. For SUA INFERRED: the program's own exception handling comes before the signal (static) |
| A short program with `noexcept` | The compiler does not know the word. **Then B6b stays open for SUA** | Documented: new in Visual Studio 2015 |

**The prediction for an exception that nobody catches is the weakest.** `libstdc++.a` of SUA has startup code of its own, which had not been read then. If it calls `std::terminate`, the three cases will show signal 6 or the own handler.

**Signal 7 would not prove that `std::terminate` was never called.** The observation is the signal, and whether the own handler recorded something. The explanation stays INFERRED.

## What a result means

| Result | Meaning |
| --- | --- |
| `pass` | All lines are as predicted. The model was confirmed before the start |
| `NOT AS PREDICTED` | **This is a finding about SUA, not an error.** The controls were right, and the model was confirmed before the start. The line has to be explained before `expected.txt` is changed |
| `MODEL NOT CONFIRMED` | The program was not started. So there is nothing to read |
| `NOT VALID` with the name of a case | This case could not be set up, ran into a time limit (own alarm, or ended by the parent), or did not reach what it is about. Each case has to record its first event, such as `thrown`. For `throw-in-destructor`, this is the second throw. The other cases of the build still count. A hang can be real behaviour of SUA, so it has to be looked at |
| `NOT VALID` without a case | The whole build says nothing: it did not run as intended, a case is missing, doubled, unknown or of the wrong kind, a line has something that the program cannot print, or a control is wrong |

Everything except `pass` gives `JOB FAILED`. Only `finished failures=0` is a pass.

The answers show how SUA behaved. They do not decide what PIF does, and they do not replace what C++ requires. Both stay in separate columns of the plan.

## Files

| File | Purpose |
| --- | --- |
| `ehstate.cpp` | The program, C++98 plus POSIX |
| `expected.txt` | The predictions, written before the program and not changed after the run. So the full job ends with `JOB FAILED` again, with three lines `NOT AS PREDICTED` for each build. The first word of each line is the model. Only the lines of `EHsc` are used |
| `run.sh` | Builds the programs, checks their model, runs them, tries `noexcept`, and tests its own checks |
| `make_job.py` | Packs everything into one PowerShell script that works in a new temporary directory and removes it |

[`../lib`](../lib) holds the shared parts. `runner.sh` got the setting `SOURCE`, for a program that is not in C, and `run` passes arguments to the program. `job.py` got the setting `stop`. The five older tests do not use it, and `job.py` makes the same jobs for them as before. Only the packed `runner.sh` is new in them.

## Run, after approval

**In two steps, each with an approval of its own.** The program and the script only run the controls, unless they are told to run all: the program by the word `all`, the script by a file `all-cases` that only the full job writes. If that gets lost, less runs, not more.

| Step | Job | What runs |
| --- | --- | --- |
| 1 | `python make_job.py job.ps1 controls` | One build with the five controls, and the self-tests |
| 2 | `python make_job.py job.ps1 full` | Two builds, without and with `-O`, with 13 cases, `noexcept`, and the self-tests with one more program |

On the reference VM, run `job.ps1` in a 64-bit PowerShell. It needs the SUA SDK, Visual Studio 2012 and an NTFS volume. It stops waiting after 120 or 300 seconds.

**What it does on the VM.** It writes only in its temporary directory and changes no setting. `cc` also puts its own temporary files into the directory `tmp` of SUA, as in all earlier tests. It starts only the compiler and its own programs.

- **The end.** The job writes a file `stop`. The script looks for it before each build and run, the program before each case. Then the job waits until no process of its own is left: the shell, everything seen below it, and every program in its directory. **It removes the directory only if it found the shell, and Windows confirms the end of the shell and of every other process that the job found.** The list of processes only helps to find them. The end is confirmed by an open handle, or by error 87 when the job tries to open the process: no process has this ID. Any other error counts as "still running". If the job never found the shell, or if an end is not confirmed after 150 seconds, it says so, leaves the directory with the file `stop` in it, and fails. Then the directory has to be removed by hand. It never ends a process. **Limit:** the job looks every half second. It cannot know a program outside its directory whose parent started and ended between two looks.
- **One trace can stay.** For an exception code that it does not know, the server writes an entry into the Windows event log (static). After the full job, there were three new entries. Before it, about nine were estimated. The job counts all new entries by source and number, and does not delete them. Step 1 has no uncaught exception, so none are expected.
- The server can write core files when a program ends by a signal. They would be in the temporary directory and are removed with it (INFERRED).

The output shows the commands of `cc`. It belongs in the private research directory, not in this repository.

## Checks without SUA, 2027-01-02

- **Compiler.** MSVC of Visual Studio 2026 compiles the program in all three models, without and with optimization, and Clang accepts it as C++98 and C++17. Both used small stand-ins for the POSIX headers. Nothing was linked or started.
- **Model.** The check reads the real listings of these builds and tells the three models apart. This is the compiler of 2026, set to the older kind of tables (`/d2FH4-`). With its newer kind, the check answers "unknown".
- **Script.** `run.sh` ran in `bash` and `dash` with a stand-in for `cc`, which takes these listings and makes shell scripts that print a given record. After the first run, the stand-in prints the command that was saved from the VM, and `sed` keeps the carriage return. With it, the script before the correction gives the same six messages as on the VM. The corrected one accepts the predicted record and rejects 40 damaged builds for the right reason. Among them are the examples of all reviews. In the 22 with a wrong or unconfirmed model, no such program was started. Thirteen copies of the script, each with one check weakened, fail their self-tests. `dash` found an error: its `echo` changes the `\` in the paths of the command, and the shell of SUA may do the same. So the command is now kept in a file.
- **Job.** It ran on the host in Windows PowerShell 5.1, with a launcher that ends early, as `psxrun.exe` does. Seventeen situations were tried: a normal end, a stop in the middle, a case that does not end, a launch that fails, and a live shell that the job never sees, sees once and then without a time of creation, with another time, or not at all, or cannot open. The same was tried with a child that outlives the shell. The job asks for the removal only if all ends are confirmed. The version before the third review fails two of them, and the version before the fourth review fails another one.

**Not tried here:** the C++ program itself. The host has no POSIX system for it. On the VM, its stop check was not tried.

## Limits

- The tables do not tell `/EHs` from `/EHsc`. An option `/EHs` in the command of `cc` is not accepted.
- A process that starts and ends between two looks of the job is not seen. The shell waits for each program that it starts, so its end also covers them.
- The job knows the shell by the name `ksh` and by its parent, the process of `psxrun.exe` (M1). If the name is another one on the VM, the directory stays.
- The program does not cover an exception after `fork` without `exec`, one that is thrown from a signal handler, one that passes through functions of the C library, and the dynamic library.
- x86 is left out, as in the rest of the work on the data model.
