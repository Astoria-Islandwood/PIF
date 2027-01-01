# ABI tests

These files measure the data model and ABI of a compiler. The results are explained in
[HISTORICAL-ABI.md](../../docs/research/interix/HISTORICAL-ABI.md) and
[DATA-MODEL.md](../../docs/research/posix/DATA-MODEL.md).

| File | Purpose |
| --- | --- |
| `abi_probe.c`, `abi_receiver.c` | Type sizes, structure layouts, literals, macros, and a variadic call between two files. Valid in every build |
| `abi_library.c` | Shows whether the compiler and the C library agree on `long`, `struct stat` and `FILE` |
| `abi_calls.c` | Compiled and disassembled to show how arguments are passed. Never run |
| `long_overload.cpp` | Compiled only. Fails if `long` was rewritten to `long long` |
| `expected/` | Observed records. `amd64-nol2ll` is a deliberate mismatch, built without `l2ll` |
| `check_listing.awk` | Checks that a listing of `abi_calls.c` is complete. Used by the SUA runner |
| `check_runner.sh`, `Test-HostAbiRunner.ps1` | Check that the SUA runner and the Windows runner notice missing or wrong evidence |

The folder [`lp64-boundary`](lp64-boundary/README.md) is a test of its own: LP64 code from Clang and LLP64 code from MSVC exchange data.
The folder [`lp64-exceptions`](lp64-exceptions/README.md) reads the exception tables of C++ code with an 8-byte `long` from finished files. It starts nothing that it builds.

The C code here is C89 plus `long long`, which is one of the types under test.

## SUA on the reference system

Copy this directory to an NTFS volume with LF line endings, then run in a Windows command prompt:

```bat
%SystemRoot%\psxrun.exe -u /bin/ksh /dev/fs/C/pif/abi/run_abi_probe.sh /dev/fs/C/pif/abi-work
```

`psxrun.exe` returns at once. Wait, with a deadline, until the last line of `C:\pif\abi-work\result.txt` starts with
`finished`. This takes about 40 seconds. Only this line is a complete pass:

```text
finished failures=0 changed_observations=0
```

`failures` includes missing evidence, such as a listing that is [not complete](#complete-listings).
`changed_observations` counts records of the mismatched build that differ. Its library calls are undefined, so such a
change means that the documentation needs another look, not that a test failed.

The script puts the VS 2012 compiler for the target first in `PATH` and names it in `C89_COMPILER`. It then compiles
the files one by one and links them, once with each of these commands:

| Name | Command | Compared with |
| --- | --- | --- |
| `x86`, `x86-O` | `cc -m x86`, without and with `-O` | `sua-6.2-x86` |
| `x86-c89` | `c89 -m x86 -D_ALL_SOURCE` | `sua-6.2-x86`, without the macro `unix` |
| `amd64`, `amd64-O` | `cc -m amd64`, without and with `-O` | `sua-6.2-amd64` |
| `amd64-c89` | `c89 -m amd64 -D_ALL_SOURCE` | `sua-6.2-amd64`, without the macro `unix` |
| `amd64-nol2ll` | `cc -m amd64 -N nol2ll` | `sua-6.2-amd64-nol2ll` |
| `default` | `cc` | `sua-6.2-amd64` |

The compiler version is one of the compared records, so a missing, malformed, repeated or other version is a failure.
The records are for VS 2012, version 1700.

After a change to the runner, start `check_runner.sh` in the same way. It takes about six minutes.

## Windows

```powershell
.\Invoke-HostAbiProbe.ps1 -WorkDirectory $env:TEMP\pif-abi
```

This builds with MSVC 14.51 for x64 and x86, without and with optimization. It also asks Clang's front end for the data
model of four targets. Only `finished failures=0 skipped=0` is a complete pass. A step is skipped, and counted, when
Clang's front end is not installed. Delete the work directory afterwards.

The compiler version is not in `expected/`, because it differs between toolsets. Instead, each program must print exactly
one, and it must be the version of the `cl.exe` that built it. That file must belong to the requested toolset.

After a change to the runner, run its self-test, which takes about a minute. It must end with `finished failures=0`:

```powershell
.\Test-HostAbiRunner.ps1 -WorkDirectory $env:TEMP\pif-abi-check
```

It uses the option `-CheckOnly`, which checks the evidence of an earlier run again without building anything.

## Complete listings

Each function in `abi_calls.c` gets its own section, and the symbol table of the object gives the length of that section.
`dumpbin` prints the listing twice, with and without the bytes. Both runners accept it only if:

- it contains the five functions, once each, and no others;
- it shows every byte of each function without a gap, up to the length in the symbol table;
- a row of bare bytes follows directly after a full row of 6 bytes, which is how `dumpbin` continues a long instruction;
- both listings have the same instructions, with the same operands, at the same addresses;
- every instruction has as many operands as it needs;
- `call_fixed` calls `fixed` once, `call_variadic` calls `variadic` once, and there are no other calls.

The runners know the operand count only for instructions like those in this file. A new compiler may need an addition.

The runners check byte coverage and agreement between the two listings. If both omit the same instruction, the checks can
miss it: its bytes can pass as the continuation of the instruction before it. The
[fifth review](../../docs/reviews/M0-REVIEW-R5.md#limit-of-the-comparison) shows this with an edit to both listings. It found
no such damage in the genuine ones.

The rules do not judge where the arguments are: a person has to read that, as was done for
[HISTORICAL-ABI.md](../../docs/research/interix/HISTORICAL-ABI.md#calling-conventions).
