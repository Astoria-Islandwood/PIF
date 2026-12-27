# Reference tests

These programs record how the Windows 8 SUA behaves. They are strict C89 and are built on the
reference VM, not on the host.

`expected/` holds the verified output of `posix_probe.c`:

| File | Build |
| --- | --- |
| `win8-sua-6.2-x86.txt` | VS 2012 x86 compiler; SUA's `cc -m x86` gives identical output |
| `win8-sua-6.2-amd64.txt` | SUA's `cc -m amd64`, using the VS 2012 x64 cross compiler |

`uname.machine` and `uname.nodename.length` depend on the machine, so they can differ elsewhere.

## Build with the SUA `cc` wrapper

`cc` needs the Microsoft compiler. In a Korn shell on the VM:

```sh
VC="/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"
export PATH="$VC/VC/bin:$VC/Common7/IDE:$PATH"
export C89_COMPILER="$VC/VC/bin/cl.exe"
cc -m x86 -o posix_probe posix_probe.c
PIF_PROBE=expected ./posix_probe
```

For x64, put `$VC/VC/bin/x86_amd64` first in `PATH`, set `C89_COMPILER` to the `cl.exe` in that
directory, and use `cc -m amd64`.

Run in a writable directory on NTFS. From Windows, `psxrun.exe -u /bin/ksh script.sh` starts a script
without a console. It returns immediately, so have the script write a completion file.

## Writing probes

Make each call in its own statement before reading `errno`. Version 1 of the probe read `errno` in the
same argument list as the call. C leaves that order unspecified, and the probe recorded stale values.
