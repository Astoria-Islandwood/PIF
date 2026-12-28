# Reference tests

These programs record how the Windows 8 SUA behaves. They are strict C89 and are built on the
reference VM, not on the host.

`expected/` holds the verified output of `posix_probe.c`:

| File | Build |
| --- | --- |
| `win8-sua-6.2-x86.txt` | VS 2012 x86 compiler; SUA's `cc -m x86` gives identical output |
| `win8-sua-6.2-amd64.txt` | SUA's `cc -m amd64`, using the VS 2012 x64 cross compiler |

`uname.machine` and `uname.nodename.length` depend on the machine, so they can differ elsewhere.

## Build, run and check

[`run_probe.sh`](run_probe.sh) builds the probe for x86 and x64, compares each run with `expected/`, and
tests the probe's own safety. It needs the SUA SDK and Visual Studio 2012. It sets its own `PATH`, because a
shell started from Windows does not have the SUA utilities on its path.

1. Copy this directory to an NTFS volume on the reference system, with LF line endings.
2. In a Windows command prompt, start the script. The last argument is a new directory for all output:

   ```bat
   %SystemRoot%\psxrun.exe -u /bin/ksh /dev/fs/C/pif/reference/run_probe.sh /dev/fs/C/pif/work
   ```

3. `psxrun.exe` returns at once. Wait until the last line of `C:\pif\work\result.txt` starts with
   `finished`. Only `finished failures=0` is a pass.

If `result.txt` does not appear, the script could not start or the work directory already existed. A failed
build is reported and nothing is run for that machine type. Delete the work directory afterwards.

## What the probe does to the system

The probe creates a directory named `pif_probe.<pid>.<n>` below the current one, works inside it, and removes
only that directory and the file it made there. A watchdog ends the probe after 20 seconds if a call blocks.

Exit status 0 means that every observation was made. It does not mean that the results are right: compare
them with `expected/`. Status 1 means that an experiment could not be set up, and 2 that the watchdog ended
the run.

`PIF_PROBE_FAULT` injects one fault, for testing the probe itself. `run_probe.sh` uses it.

## Writing probes

Make each call in its own statement before reading `errno`. Version 1 of the probe read `errno` in the
same argument list as the call. C leaves that order unspecified, and the probe recorded stale values.
