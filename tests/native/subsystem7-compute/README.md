# Can a thread that computes be interrupted in a program with subsystem 7?

POSIX needs this for signals: a thread computes and never waits, a signal arrives, and the handler runs **on that thread**. The thread can be at any
instruction, so afterwards **every** register has to be as before, not only those that a function preserves. The test checks all general-purpose registers except `RCX`.

The [test before this one](../subsystem7-interrupt/README.md) interrupted only waits. **This is a test, not a part of PIF.** It is not an implementation of signals.
The [study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-interruption-of-a-thread-that-computes) explains the results.

**State:** passed on the Windows 11 host, build 26300, x64, on 2027-01-01.

## The ways

| Way | Steps |
| --- | --- |
| **As in SUA** | The same steps as in the test before this one: suspend the thread, and let a helper thread save its registers, alert it, redirect it and resume it. It saves the same groups of registers as SUA |
| **Special APC** | The test calls the documented [`QueueUserAPC2`](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2) with `QUEUE_USER_APC_FLAGS_SPECIAL_USER_APC`. Windows runs the handler on the thread and restores the registers |
| Ordinary APC | `QueueUserAPC`, for comparison. It should not work for a thread that does not wait |

## Parts

| File | Content |
| --- | --- |
| `program.c`, `compute.asm` | The program, **subsystem 7, only `ntdll.dll`**. The assembler part has the computation, which makes no system call, and destroys registers after the handler |
| `computetest.c` | The test, a Windows program |

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| The thread does not wait | NT does not list it as waiting just before the interruption |
| The handler runs on the computing thread, in the middle of the work | The handler reports its thread and the number of steps so far. The test reads the step counter itself, before the interruption and after the report, and the reported number has to lie between the two. Then the counter has to rise again before the test tells the thread to stop |
| It runs once for each interruption | A new random number comes with each, and the program counts the handlers |
| The computation is right | Each step depends on the one before it, also through the carry flag. The test does the same number of steps itself and compares |
| The checked registers are right | Eleven general-purpose registers hold random values, `RAX`, `RDX` and `R8` carry the computation, and `RSP` is compared before and after. **`RCX` is not checked:** it reads the stop mark and is written again in each step. Also compared: `xmm0` to `xmm15`, their upper halves (`ymm`), and `mxcsr` with an unusual rounding mode |
| The thread really makes system calls | Each call releases a semaphore that the test has too. After the report of each of 2000 handlers, the test reads the semaphore and then waits for a whole new call. The number of calls that the handler reports has to fit the semaphore too. At the end, the count of the program has to be the same |
| Short system calls keep their results, or not | The right result is always 0. The program reports how many others there were, which call was the last of them, and what it returned. The test checks this **after each interruption** and at the end, in both ways |
| Which call gets a wrong result | In SUA's way, the program reports the saved instruction pointer and result register. The test compares them with the code of the function in `ntdll.dll` and decides whether the thread was inside the call. If so, **this same call**, by its number in the order of calls, has to be the next wrong one, with the number of the system call as its result. No other call may be wrong |
| What is left behind | After each case, the program waits. This wait goes on normally until the event, or something ends it at once |

The handler destroys on purpose what a function may destroy. In SUA's way, it also destroys the registers that a function has to preserve. With a special APC it cannot,
because a function of Windows called it.

## Results

| | As in SUA | Special APC |
| --- | --- | --- |
| Computation, the checked general-purpose registers, and `xmm` registers | Right | Right |
| Upper halves of the vector registers | **Lost** in all 16, if the handler uses them | Right |
| Results of short system calls | **Wrong for exactly the calls that were interrupted inside.** The result is the number of the system call, here `0xA` | Right |
| Effect of these calls | Kept. The semaphore was released each time | Kept |
| The next alertable wait | **Ends at once** with `0x101` | Normal |

An alertable wait can also be interrupted with a special APC, and then returns `0xC0`. The ordinary APC did not run during the computation, only at the next alertable wait.

In the first run of the present form, the program made 27175 calls in SUA's way. 1999 of 2000 interruptions found it inside a call, and these 1999 calls had a wrong result. The special APC reached the thread
during its loop of calls. Microsoft [documents](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-queueuserapc2) that it runs after a system call that is in progress, not inside it. The test does not
measure where it ran, so `counts.txt` says "not measured" there.

**All lines of `expected.txt` were written down before the first run of each of the five forms, and all came true.** The reviews found wrong programs that earlier forms accepted: one that made only one system call, one where the
wrong result belonged to the next call, one whose handlers reported a wrong result that the end did not, and one that stopped working after the last interruption. A search after the review of the next test found one more: one upper half that
is not lost, always or once, because the test printed only `OTHER` for all 16. The present form counts them. It rejects all of these, and they are in the check below.

## Run

```powershell
.\Invoke-ComputeTest.ps1 -WorkDirectory $env:TEMP\pif-compute
```

It needs Visual Studio 2026 with the C++ tools, a Windows SDK, and a processor with AVX. Administrator rights are not needed. Only `PASSED` and exit code 0 are a
pass. The test changes no setting, interrupts only the program that it started, and opens no window. `counts.txt` in the work directory holds the number of system calls,
of interruptions inside a call, and of wrong results. It differs between runs and is not compared.

### Check of the test itself

```powershell
.\Test-ComputeRunner.ps1 -WorkDirectory $env:TEMP\pif-compute-runner
```

This needs PowerShell 7 and takes about two minutes. It runs the test unchanged and in 33 changed copies. 32 of them have to fail for the right reason:

- a handler that names another thread or number, or is counted wrongly;
- a thread that waits, or stops working after the handler, also when the handler reports an old step to hide it;
- another carry flag, volatile register, rounding mode, stack pointer or vector register, and another register only after a special APC;
- no alert, a repaired result, one single wrong result among the system calls, or an interruption inside a call that is not reported;
- a wrong result that belongs to the next call, that only a handler reports, or that is missing at the end;
- a program that makes only one system call, counts calls that it did not make, or leaves one out;
- a handler that leaves one vector register alone, always or once;
- a program that ends too late;
- a special APC replaced by an ordinary one, and the reverse;
- another exit code, subsystem 1 in place of 7, or a missing line in `expected.txt`.

One copy has no defect: its handler leaves the vector registers alone. Then the upper halves survive SUA's way too. It has its own `expected.txt` and has to match all of it.

## Limits

- One computer, one build, x64 only.
- **The wrong results need an interruption inside a call.** With 2000 interruptions, this was always so for nearly all of them. It is likely, not certain.
- One kind of system call was tested in this loop, and a wait in the [test before](../subsystem7-interrupt/README.md).
- **One failure is not explained.** In the first suite of the review, the unchanged program and two changed copies did not end within 5 seconds. They were the first three, were built just before, and ran at the
  same time. All results before that were as expected. Their exit codes were between 1 and 255. Only the last call of the program sets such a code, so the program had asked Windows to end
  it, and Windows had not finished (INFERRED). The cause is UNKNOWN. A similar failure was seen once in the [test before](../subsystem7-interrupt/README.md#limits), also only by the reviewer. It did not happen in 143 more runs, three at a time, each with a new build. It was seen again in the review of the [next test](../subsystem7-fault/README.md#limits). It
  stays a failure. The test now prints the requested and the present exit code, the state of each thread, and whether the program ends within 30 seconds more.
- The registers, the handler and the results are what the program reports. The test checks them against each other, the steps against the counter in the memory of the program, and the calls against the semaphore.
- Not compared: `RCX`, the x87 registers, the larger registers of AVX-512, and flags other than carry.
- One interruption at a time. **A special APC can interrupt the handler of another one** (documented). This, blocked signals, and a handler that does not
  return were not tested.
- The program holds no locks, and has no C library and no other DLLs. Interrupted code that holds a lock is the main danger of both ways.
- "No handler during the computation" means: none within 0.2 seconds.
- The program is built with `/GS-`, and without control-flow protection or support for shadow stacks.
- Microsoft does not recommend an APC to another process, because the address of the handler can be wrong there. Here, the program itself reports the address.
