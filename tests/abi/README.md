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
| `check_runner.sh` | Checks that the SUA runner notices missing or wrong evidence |

The C code is C89 plus `long long`, which is one of the types under test.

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

`failures` includes missing evidence, such as an empty listing. `changed_observations` counts records of the mismatched
build that differ. Its library calls are undefined, so such a change means that the documentation needs another look,
not that a test failed.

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

After a change to the runner, start `check_runner.sh` in the same way. It takes about four minutes.

## Windows

```powershell
.\Invoke-HostAbiProbe.ps1 -WorkDirectory $env:TEMP\pif-abi
```

This builds with MSVC 14.51 for x64 and x86, without and with optimization. It also asks Clang's front end for the data
model of four targets. Only `finished failures=0 skipped=0` is a complete pass. A step is skipped, and counted, when
Clang's front end is not installed. Delete the work directory afterwards.
