# Can a server receive a fault of a program with subsystem 7?

POSIX turns a fault, for example a bad memory access, into a signal. In SUA, the fault arrives at the **server**, which decides: run the handler of the program on the
thread that failed, or end the program. SUA's server receives it through the *exception port* of the program.

**This is a test, not a part of PIF.** It is not an implementation of signals. The [study](../../../docs/research/windows11/SUBSYSTEM-ENTRY.md#tested-faults) explains the results.

**State:** passed on the Windows 11 host, build 26300, x64, on 2027-01-01.

## The ways

| Way | How the server hears of the fault |
| --- | --- |
| 1. **Exception port**, as in SUA | NT sends a message to a port of the server. The test only tries to set the port |
| 2. **Handler in the program** | A documented [vectored handler](https://learn.microsoft.com/windows/win32/debug/vectored-exception-handling) runs on the thread that failed, asks the server through a pipe, and waits for the answer |
| 3. **Debugger** | The server is the documented [debugger](https://learn.microsoft.com/windows/win32/debug/debugger-exception-handling) of the program. It reads the registers, sends the thread to the handler, and the thread goes on |

## Parts

| File | Content |
| --- | --- |
| `program.c`, `fault.asm` | The program, **subsystem 7, only `ntdll.dll`**. It fails on request: a write to a bad address, a division by zero, an illegal instruction, and a division by zero while the stack pointer is broken |
| `faulttest.c` | The test, a Windows program with the part of the server |

## What a pass shows

| Statement | How the test sees it |
| --- | --- |
| The server knows the fault | The kind, the address of the instruction and, for the bad access, the random address have to be right. As debugger, the test also compares the registers of the thread **while it stands at the fault**: all 16 general-purpose registers, `RIP` and `xmm0` to `xmm15`. Most hold random values of the test. The stack pointer has to be the one that the program stored just before. In way 2, the record comes from the program itself, and the registers are checked only afterwards |
| The program waits for the server | No report and no end for 0.2 seconds, in the first fault of each kind. The 60 faults after them only check that nothing came before the answer, without extra time |
| The handler runs on the thread that failed | It reports its thread and a new random number, which the test gives only after the fault |
| The program goes on | The handler gives the bad access a good address and the **same** instruction runs again. Its result has to be right. The other faults are left out. 14 general-purpose registers, `xmm0` to `xmm15` and the stack pointer have to be as before. As debugger, the test also compares them with what it read at the fault. The handler destroys on purpose what it may destroy |
| Each part is judged alone | The test prints how often a handler ran, the memory and **each wrong register by name**. So an error that is expected cannot hide another one. Each of the 60 faults that differs from the first of its kind is printed |
| The program comes first | The program handles one fault itself. The debugger hears of it, but is not asked to handle it |
| No handler for the signal | The server ends the program with code 11, the number of the signal, as SUA does |

## Results

| | Exception port | Handler in the program | Debugger |
| --- | --- | --- | --- |
| Without special rights | **Refused**, `0xC0000061`, a privilege is missing | Works | Works |
| Three kinds of fault, handler, go on | Not tested | Right | Right |
| The stack pointer is broken | Not tested | **Fails.** The server is not asked, and Windows ends the program with `0xC0000094`. Whether the handler started was not measured | Right, with another stack for the handler |
| A surprise | None | None | **`ntdll.dll` stops at a breakpoint of its own** before the server is asked |

The breakpoint comes from the last handler of `ntdll.dll`. It is there only if the program has a debugger and has not set a last handler of its own (static). The server has to let it pass.
**One changed copy sets its own last handler. It can ask the server in way 2 just as well, and in way 3 the breakpoint is gone.** This was predicted from the code before its run. All other lines have to be as in `expected.txt`.

**The first run failed.** Parts 1 and 2 were as written down before. Part 3 was not: I did not foresee this breakpoint, and the test took it for the fault. The test now checks for it. The second
list of expected values was also written before its run, and all of it came true.

One of the changed copies also gave an unexpected result. If a handler in the program gives the fault back to Windows itself, with `NtRaiseException`, the debugger reads **wrong values of `RBX`, `RSI` and
`RDI`**: those of the function that made the call. All other compared registers are right. When the program goes on, it has exactly the registers that the server read, with the same three wrong. So this is not a way to avoid the breakpoint. Which registers are wrong can change with another compiler.

## Run

```powershell
.\Invoke-FaultTest.ps1 -WorkDirectory $env:TEMP\pif-fault
```

It needs Visual Studio 2026 with the C++ tools and a Windows SDK, but no administrator rights. Only `PASSED` and exit code 0 are a pass. The test changes no setting, debugs only the
programs that it started, and opens no window. With administrator rights the result should be the same (INFERRED). Under the account of the system, line 2 would differ, and the test would fail.

### Check of the test itself

```powershell
.\Test-FaultRunner.ps1 -WorkDirectory $env:TEMP\pif-fault-runner
```

This needs PowerShell 7 and takes about two minutes. It runs the test unchanged and in 40 changed copies. 38 of them have to fail for the right reason:

- a question with another thread, code, bad address or instruction, also only once among 60;
- a handler on another thread, with another number, or counted twice, and a program that does not wait;
- another register, vector register or stack pointer afterwards, vector registers that the server does not save, and a bad access that is skipped;
- a fault that the program hides from the server, and one that it should handle itself but does not, or does not count;
- a server that ends the program with another code, or not at all;
- another kind of fault, and a stack pointer that is not broken or has another value;
- another register, vector register, `RCX` or stack pointer at the fault, and one wrong register among 60. In the last three, all is right again when the program goes on;
- another exit code, a program that ends too late, subsystem 1 in place of 7, or a missing line in `expected.txt`.

Two copies have to pass, each with its own `expected.txt`: the one with its own last handler, and the one that gives the fault back to Windows. The first is also run with one wrong question among 60. The second is also run with one more
error after one of the 60 faults: another `R9`, another value in `RBX`, which is wrong anyway, another stack pointer, a handler counted twice, or wrong memory. All six have to fail. **An earlier form accepted the one with `R9`,**
because it printed only one `WRONG` for everything after the fault.

## Limits

- One computer, one build, x64 only.
- **The exception port itself was not tested**, only that an ordinary user may not set it. It says nothing about a server with the privilege.
- Only the first thread fails, one fault at a time. Not tested: a fault in a handler, in a system call, or in two threads, a full stack, and a program with its own frame-based handlers.
- In way 2, the server believes the program. A program with damaged memory can report something wrong, or nothing.
- The handler in way 3 is given by the program at the start, as an address. The redirection starts 128 bytes below the old stack.
- If a register is wrong at the fault, the test names it, but does not judge its value.
- In the copy whose server does not save the vector registers, `xmm6` to `xmm15` are always wrong, but `xmm0` to `xmm5` only sometimes: in 1 of 60 runs, and in three of four copies that were just built, there in the first fault
  of a program. I expected all 16 to be wrong always. The cause is UNKNOWN. The check of this copy allows both, but no other register. It is also run with a wrong `R9` after one of the 60 faults, and has to name it.
- The flags and the upper halves of the vector registers are not compared, and after the fault also not `RCX`.
- **One late end is not explained.** In the first suite of the review, the copy `other-thread` did not end within 5 seconds after the server had ended it. Its exit code was already the right one, and it ended later. It was one of the
  first three copies, which run at the same time. The other two passed, but also took about 12 seconds in place of 6. So something slowed down all three (INFERRED). The cause is UNKNOWN. The same was seen in the two
  [tests](../subsystem7-compute/README.md#limits) [before](../subsystem7-interrupt/README.md#limits), always in the review. It stays a failure, and the test now also prints the threads that are left and the time.
- The program is built with `/GS-`, and without control-flow protection or support for shadow stacks. It has no C library and no other DLLs.
