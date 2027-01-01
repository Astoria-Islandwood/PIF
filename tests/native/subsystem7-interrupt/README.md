# Can the wait of a thread be interrupted in a program with subsystem 7?

POSIX needs this for signals: a thread waits, a signal arrives, the handler runs **on that thread**, and then the program goes on. The test
interrupts a wait in two ways and compares what is left behind.

**This is a test, not a part of PIF.** It is not an implementation of signals. The
[study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-interruption) explains the results.

**State:** passed on the Windows 11 host, build 26300, x64, on 2026-12-31.

## The two ways

| Way | Steps |
| --- | --- |
| **As in SUA** | The test, in the part of the server, suspends the thread and gives work to a second thread of the program, the helper. The helper saves the registers of the waiting thread, alerts it, sets its next instruction to the handler, and resumes it. After the handler, the thread goes back to the saved registers. This follows the [order that was read in SUA](../../../docs/research/interix/PROCESS-MODEL.md#signals) |
| **Directly** | The test queues the handler to the waiting thread itself, as an APC. Windows runs it and then ends the wait |

## Parts

| File | Content |
| --- | --- |
| `program.c`, `wait.asm` | The program, **subsystem 7, only `ntdll.dll`**. The assembler part fills the registers before the wait and destroys them after the handler |
| `interrupttest.c` | The test, a Windows program |

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| The thread really waits before each interruption | NT lists it as waiting on its own request |
| The handler runs on the waiting thread | The handler reports its thread. The helper is another one |
| It runs once for each interruption | A new random number comes with each. The program counts the handlers, and the number has to fit the reports, also when there is none |
| The thread goes on where it was | All 18 registers tested, eight general-purpose and ten XMM registers, hold new random values during the wait, and hold the same afterwards. After the handler, they are destroyed on purpose |
| What the interrupted wait returns | The program reports it. It differs between the two ways. For SUA's way, the program also reports the result register from the registers that were saved before the alert |
| What is left behind | After each case, the program waits again. This wait either goes on normally until the event, or something ends it at once. A handler that runs only now is checked like every other one, and so are the registers |
| It works repeatedly | 50 more interruptions in each way |

The cases are: an alertable wait, a wait that is not alertable, and an alertable wait where the event and the interruption arrive together. In the last one, the
thread is suspended until both are there.

## Where the expected values come from

They were written down before each new form of the test. Two predictions were wrong:

- In the first form, the wait after the case "not alertable" ended at once, without a handler. The guess was that SUA's way had left an alert behind. The present form
  checks this after every case, and the guess was right.
- For "both together", the prediction was that the event wins, in both ways. The interruption wins, and the event stays set.

These lines of `expected.txt` therefore describe what was OBSERVED.

The first review found that a handler that runs only at the next wait was counted but not checked. Two wrong programs passed. It is checked now, and both
are in the check below.

## Run

```powershell
.\Invoke-InterruptTest.ps1 -WorkDirectory $env:TEMP\pif-interrupt
```

It needs Visual Studio 2026 with the C++ tools and a Windows SDK. Administrator rights are not needed. Only `PASSED` and exit code 0 are a pass. The test
changes no setting, interrupts only the program that it started, and opens no window.

### Check of the test itself

```powershell
.\Test-InterruptRunner.ps1 -WorkDirectory $env:TEMP\pif-interrupt-runner
```

This needs PowerShell 7 and takes about a minute. It runs the test unchanged and in thirteen broken copies. Each has to fail for the right reason:

- a handler that names another thread or another number;
- another number, count or register, but only when the handler runs at a later wait;
- a program that counts a handler which it did not report;
- no alert, registers that are not restored, a wait that is always alertable, or another result of the wait;
- another exit code, subsystem 1 in place of 7, or a missing line in `expected.txt`.

## Limits

- One computer, one build, x64 only.
- **Only waits for an event.** A thread that computes, and one that reads from a pipe or a file, were not interrupted.
- **Not every preserved register is compared.** A function on x64 also has to preserve the stack pointer `RSP`. The test does not compare it directly.
- One interruption at a time. A second one during the handler, blocked signals and a handler that does not return were not tested.
- The program holds no locks, and has no C library and no other DLLs.
- "No handler during the wait" means: none within 0.2 seconds.
- **One failure is not explained.** In the review, two overlapping runs of an earlier form failed at the end, while the test waited for the end of the program. All
  results before that were right. It did not happen again in 89 overlapping runs of the present form. If it does, the test now prints the result of its
  wait, the time, the exit code and the number of handles. The [next test](../subsystem7-compute/README.md#limits) has seen a similar failure, with more details.
- The program is built with `/GS-`, and without control-flow protection or support for shadow stacks. Changing the next instruction of a thread can conflict with
  both.
- Several of the calls are not documented for this use. Their forms are those that SUA uses.
