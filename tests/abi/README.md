# ABI probe

These files measure the data model and ABI of a compiler. The results are explained in
[HISTORICAL-ABI.md](../../docs/research/interix/HISTORICAL-ABI.md) and
[DATA-MODEL.md](../../docs/research/posix/DATA-MODEL.md).

| File | Purpose |
| --- | --- |
| `abi_probe.c` | Prints type sizes, structure layouts, literals, variadic results and macros |
| `abi_calls.c` | Compiled and disassembled to show how arguments are passed. Never run |
| `long_overload.cpp` | Compiled only. Fails if `long` was rewritten to `long long` |
| `expected/` | Observed records. `amd64-nol2ll` is the deliberate mismatch without `l2ll` |

The code is C89 plus `long long`, which is one of the types under test.

## SUA on the reference system

Copy this directory to an NTFS volume with LF line endings, then run in a Windows command prompt:

```bat
%SystemRoot%\psxrun.exe -u /bin/ksh /dev/fs/C/pif/abi/run_abi_probe.sh /dev/fs/C/pif/abi-work
```

Wait until the last line of `C:\pif\abi-work\result.txt` starts with `finished`. Only `finished failures=0` is a
pass. The script runs these builds, with the VS 2012 compiler for the target first in `PATH` and named in
`C89_COMPILER`:

```sh
cc  -m x86                -o x86.exe          abi_probe.c
c89 -m x86 -D_ALL_SOURCE  -o x86-c89.exe      abi_probe.c
cc  -m amd64              -o amd64.exe        abi_probe.c
c89 -m amd64 -D_ALL_SOURCE -o amd64-c89.exe   abi_probe.c
cc  -m amd64 -N nol2ll    -o amd64-nol2ll.exe abi_probe.c
```

The machine type of each image is in `result.txt`, and the disassembly is in `calls-x86.txt` and
`calls-amd64.txt`.

## Windows

```powershell
.\Invoke-HostAbiProbe.ps1 -WorkDirectory $env:TEMP\pif-abi
```

This builds with MSVC 14.51 for x64 and x86, using `cl /W3 /TC abi_probe.c`. It also asks Clang's front end for the
data model of four targets. Delete the work directory afterwards.
