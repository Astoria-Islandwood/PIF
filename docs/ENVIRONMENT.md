# Environment

Verified on 2026-12-28. This repository is public, so connection details and account names
are kept in private notes outside it.

## Windows 11 host: CONFIRMED

| Item | Value |
| --- | --- |
| Windows | Version 26H2, build 26300.10253, x64 |
| Visual Studio | Community 2026, 18.6.11819.183 |
| MSVC toolsets | 14.51.36231 (default) and 14.44.35207 |
| Windows SDK | 10.0.26100.0 |
| CMake | 4.3.4 |
| Git | 2.54.0.windows.1 |
| SSH client | OpenSSH for Windows 9.5p2 |
| IDA Professional | 9.1.25.0226 |
| REA | 7.2.0, with IDA as its only available native analysis provider |
| Repository volume | D:, exFAT |
| NTFS volume | C: |

The registry names the product "Windows 10 Pro" although the build is Windows 11, so use the
build number to identify the system. `cl` is not on `PATH`; builds must first run `vcvarsall.bat`.

### Analysis tool check

Two original test programs were built with MSVC, opened through REA with the IDA provider and
decompiled. The output matched the known source for both.

| Architecture | Opens in IDA | Decompiler |
| --- | --- | --- |
| x64 | Yes | Works |
| x86 | Yes | Works |

x86 names carry a leading underscore in IDA, so look up `_name`, not `name`.

### Consequences of exFAT on D:

- Git reports "dubious ownership" and refuses to work until the directory is marked safe.
- Filesystem-semantics tests are not valid there. See decision 0002.

## Windows 8 reference VM: CONFIRMED

| Item | Value |
| --- | --- |
| Windows | Windows 8 Enterprise x64, build 9200.17581 |
| SUA feature | Enabled |
| SDK | Utilities and SDK for UNIX-based Applications 10.0.7063.0 |
| `uname` | Interix 6.2, version 10.0.7063.0 |
| Visual Studio | 2012 Update 5; compiler 11.00.61030, x86 and x64 cross |
| POSIX compiler | `cc` and `c89`, wrappers around the Microsoft compiler. No GCC program is installed |
| Korn shell | Works; used to run the experiments |
| C shell | Present, not run |
| PowerShell | 3.0 |
| SSH server | Bitvise SSH Server 9.69 |

The x86 libraries are in `usr/lib/x86`. The x64 ones are in `usr/lib`, but `crt0.o` and `libc.a` in that
directory are x86. x64 programs use `safecrt0.o`, `libcsafe.a` and `libpsxdll.a`.

### Working with the VM

- The host's SSH key is refused. Password login works, and the owner types the password.
- Standard input sent to a remote program does not arrive. Commands and output do. The cause on the VM side
  is UNKNOWN.
- Experiments run on copies in a temporary directory. The owner's projects and the SUA installation were
  not changed.