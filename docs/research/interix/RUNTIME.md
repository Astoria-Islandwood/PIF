# Runtime libraries of SUA

M1 study, step 3. It answers which POSIX functions a program handles itself, which need the subsystem server, and what
separates the two client DLLs `psxdll.dll` and `psxdllsvr.dll` (part of Q2).

**Where the work happens.** Most calls that touch the system go to the server, even simple ones such as `getpid` and `umask`.
Handled in the program are memory, time, most locks, thread attributes, character functions and environment variables. Reading and
writing regular files is the main mixed case: the server opens the file, then the program works on it directly.

**The two DLLs.** They look like two builds of the same source that differ in who owns the locale: the DLL itself in `psxdll.dll`,
the C library above it in `psxdllsvr.dll` (INFERRED). Programs of the optional SVR-5 utilities name the second one.

## Sources

| Source | Detail |
| --- | --- |
| Static | `psxdll.dll`, `psxdllsvr.dll` and `psxss.exe` for x64, read with IDA Pro 9.1. For x86, only the export lists were compared. [Hashes](COMPONENTS.md#sha-256) |
| Dynamic | [`tests/compat/sua-call-route`](../../../tests/compat/sua-call-route/README.md), run on the reference VM on 2026-12-29 and 2026-12-30: seven passing runs with 48 cases on x64 and x86 |
| Installer | "Utilities and SDK for Subsystem for UNIX-based Applications" for AMD64, the file that lies on the VM. Its 15,445 entries were read in memory. Nothing was installed |

Unless marked otherwise, every statement here is OBSERVED in the code of this one build ("static"). "Tested" means that the
test showed it too.

## Layers

```mermaid
flowchart TB
    A[Program] --> L["C library: PSXLIBC.DLL or static<br/>stdio, strings, formatting"]
    A --> D
    L --> D["psxdll.dll<br/>system calls, threads, locale"]
    D -->|requests| S["psxss.exe<br/>processes, files, signals, terminals, sockets, users"]
    D -->|native calls| K["NT kernel<br/>memory, time, locks, open files"]
    S --> K
```

- `PSXLIBC.DLL` imports nothing but 460 functions of `psxdll.dll`. So it reaches the server and the kernel only through that DLL.
- `psxdll.dll` imports only `ntdll.dll`. A pure POSIX program does not need Win32 for ordinary calls.
- There are two exceptions. The DLL looks up three functions of `kernel32.dll` at run time, among them `CreateProcessW`. It does so in
  mixed-mode programs, which use both Win32 and POSIX, and on one path during start that launches `posix.exe`. The
  second case is part of the [launch from Windows](PROCESS-MODEL.md#launch-from-windows).

## How a function reaches the server

One routine sends all ordinary requests. The [message protocol](PROCESS-MODEL.md#messages-between-a-program-and-the-server) is
described in the process model. In addition:

- The server has a table of 204 request numbers. 191 have an operation, and `psxdll.dll` contains a sender for every one of them.
  The other 13 are answered as not implemented, and the DLL never sends them. Both ends were read separately, so this agreement
  supports the list below.
- `getpid`, `getppid`, `getpgrp` and the calls for user and group IDs all use the same request, number 11. They ask the server every
  time.
- **The client also keeps its own copy of the user and group IDs**, but only `access` was seen to use it. The copy is filled when
  the DLL starts, and again in the parent after a `vfork` child. No function that changes an ID updates it. `access` could
  therefore decide with old IDs after such a change (INFERRED, not tested).
- 24 lock functions talk to the server for their own work only while the call is being traced. The server then just records them.
- **Waiting on a semaphore or a condition variable costs a request**, even if nothing has to be waited for. `sem_wait`,
  `sem_timedwait`, `pthread_cond_wait` and `pthread_cond_timedwait` tell the server that the thread can now be cancelled, and then
  wait in the kernel. An early return, for example for an invalid argument, skips this request. Tracing adds others. Only
  `sem_wait` on a free semaphore was tested.
- Paths are converted to UTF-16 in the program. A path of 512 bytes or more fails there, and the server never sees it.
- If the server is gone, the next request ends the program.

## Which functions go where

`psxdll.dll` exports 833 names. Six are forwarded to `ntdll.dll`. The other 827 belong to 467 functions, because most functions
have a second name with underscores.

| Class | Functions | Names |
| --- | --- | --- |
| Local, no NT call of its own | 165 | 262 |
| Local, with native NT calls | 23 | 44 |
| Local, but reported to the server when traced | 24 | 48 |
| Server | 190 | 354 |
| Both the server and native NT calls | 65 | 119 |

**How the classes were made.** A script followed all direct calls from each exported function. It left out side paths that
many functions share: internal locks, `errno`, memory allocation, thread cancellation and fatal errors. "Local" therefore means that
the function has no request for its own work. "Server" means that at least one path sends one. Only 18 functions of the DLL call through a
pointer. Those that lead to other parts of the DLL were added by hand. The rest lead to the program's own functions, or to
functions looked up at start.

**What the left-out paths can do.** An internal lock can wait in NT. A thread that is being cancelled ends itself through the server.
Tracing reports each lock. For example, `pthread_once` and `pthread_getspecific` take a lock, and `pthread_testcancel` can end the
thread. If all paths count:

| Class | Functions | Of these, with any path to the server |
| --- | --- | --- |
| Local, no NT call of its own | 165 | 67, and the same 67 can wait in NT |
| Local, with native NT calls | 23 | 19 |
| Local, but reported to the server when traced | 24 | 24 |
| Server, or both | 255 | 255 |
| All | 467 | 365 |

So 102 functions have no path to the server at all. For the other 110 local functions, a normal call does not take that path.

**Test.** For 48 cases, an observer counted how often threads of the server started to run while a program made 5000 calls. The
figures cover all seven passing runs with these cases, on both architectures. Two of them were made on 2026-12-29 with the first
version of the observer, five on 2026-12-30 with the corrected one:

| Route | Total for 5000 calls |
| --- | --- |
| Local | 0 to 15. The empty function used for comparison also reached 15 |
| Server | 5007 or more |

The routes were the same in every run. The totals do not show that each single call caused a switch.

### By subject

| Subject | Server | In the program |
| --- | --- | --- |
| Files by name | `open`, `stat`, `chmod`, `link`, `rename`, `unlink`, `mkdir` and almost all others | Conversion of the path, and usually all of `access` |
| Open files | `fstat`, `fcntl`, `ftruncate`, `pread`, `pwrite`, and everything on pipes, terminals and sockets | `read`, `write`, `lseek` and `readdir` on [regular files and directories](DEPENDENCIES.md#who-uses-it) with a descriptor below 256 |
| `close`, `dup`, `dup2` | Always | Closing the program's own handles |
| Memory | `mmap` asks for a handle to the file | The mapping itself, `munmap`, `mprotect`, `brk`, `sbrk`. An anonymous `mmap` needs no server |
| Processes | `fork`, `vfork`, `exec`, `wait`, `kill`, `_exit`, all IDs, limits, priorities | Cloning the process, preparing the new image |
| Signals | `sigaction`, `sigprocmask`, `sigsuspend` and all others | Only the functions for signal sets, such as `sigaddset` |
| Threads | Create, exit, join, detach, signal, cancel state | Attributes, `pthread_self`, thread-specific data, `pthread_once` |
| Locks | One request before waiting on a semaphore or condition variable. Nothing for the others, unless traced | The lock itself in all cases: mutexes, condition variables, read-write locks, semaphores, spin locks |
| Time | `times`, `getrusage`, timers, `sleep`, `settimeofday` | `time`, `gettimeofday` |
| Users and network names | `getpwnam`, `getgrgid`, `gethostbyname`, `getaddrinfo` and all others | `freeaddrinfo`, `gai_strerror` |
| System V IPC, sockets, terminals | All | The four functions for terminal speeds |
| Configuration | `sysconf`, `pathconf`, `statvfs` | `uname` and the registry functions `getreg…` read the registry |
| Characters and environment | Opening locale and conversion tables | Everything else |

### Worth knowing

- **`access` normally does not need the server.** The DLL finds the file and opens it for a moment, so that NT checks the
  rights. It asks the server if the real and effective user or group ID differ, and for paths below `/proc` and `/net`. The test
  covered an ordinary file and `/dev/null`, which are local, and `/proc`, which is not. Different IDs and `/net` are known from the
  code only.
- **`stat` and `fstat` cost about seven thread switches of the server for each call**, on average (tested). In most other server cases the average is about one.
  This does not show seven requests. The reason was not studied.
- **A `vfork` child works differently.** While the child still runs in the parent's process, file calls do not use the direct
  handles but go through the server, and the thread functions return `ENOTSUP`.
- **No named semaphores.** `sem_open`, `sem_close` and `sem_unlink` always fail with `ENOSYS`.
- **Mutexes cannot be shared between processes.** `pthread_mutexattr_setpshared` refuses the shared setting with `ENOTSUP`.
- **`pthread_attr_setstack` and `pthread_attr_setstackaddr`** always return `ENOTSUP`.
- **`pipe` can return sockets.** If the environment variable `PIPES_ARE_SOCKETS` exists, it creates a socket pair.
- **`getrusage`** converts the values of `times`, so it has no finer resolution than milliseconds.

### Complete list

One name for each function. Names with leading underscores appear only where no plain name exists.

<details><summary>Local, no NT call of its own (165)</summary>

`__C_specific_handler`, `cfgetispeed`, `cfgetospeed`, `cfsetispeed`, `cfsetospeed`, `ctermid`, `endgrent`, `endpwent`,
`env_alloc`, `env_array`, `env_free`, `env_get`, `env_put`, `env_putarray`, `env_set`, `env_strfree`, `env_unset`,
`__environ`, `__errno`, `__findenv`, `gai_strerror`, `___get_lc_collate`, `___get_lc_ctype`, `___get_lc_messages`,
`___get_lc_monetary`, `___get_lc_numeric`, `___get_lc_time`, `getenv`, `_getptd`, `__GetSecurityCookie`, `__iconv`,
`__iconv_close`, `__isalnum`, `__isalpha`, `__isascii`, `__isblank`, `__iscntrl`, `__isdigit`, `__isgraph`, `__islower`,
`__isprint`, `__ispunct`, `__isspace`, `__isupper`, `__iswalnum`, `__iswalpha`, `__iswblank`, `__iswcntrl`, `__iswctype`,
`__iswdigit`, `__iswgraph`, `__iswlower`, `__iswprint`, `__iswpunct`, `__iswspace`, `__iswupper`, `__iswxdigit`,
`__isxdigit`, `___lc_collate_class`, `___lc_collate_element`, `___lc_collate_range`, `___lc_ctype_class`,
`___lc_highest_wchar`, `___lc_lowest_wchar`, `__localeconv`, `___localeconv_i`, `__lock_pthread_SerializeApiRequest_mutex`,
`__mblen`, `__mbsntowcs`, `__mbstowcs`, `__mbstowcs_ansi`, `__mbtowc`, `__nl_langinfo`, `__PdxGetCmdLine`,
`__PdxGetImageBaseAddress`, `PdxGetProcessHeap`, `PdxHeapAlloc`, `PdxHeapFree`, `PdxHeapReAlloc`, `PdxHeapSize`,
`__PdxInitializeBeThreadSafe`, `__PdxInitializeData`, `pdxWow64EnableFSRedirection`, `pthread_atfork`,
`pthread_attr_destroy`, `pthread_attr_getdetachstate`, `pthread_attr_getguardsize`, `pthread_attr_getinheritsched`,
`pthread_attr_getschedparam`, `pthread_attr_getschedpolicy`, `pthread_attr_getscope`, `pthread_attr_getstack`,
`pthread_attr_getstackaddr`, `pthread_attr_getstacksize`, `pthread_attr_init`, `pthread_attr_setdetachstate`,
`pthread_attr_setguardsize`, `pthread_attr_setinheritsched`, `pthread_attr_setschedparam`, `pthread_attr_setschedpolicy`,
`pthread_attr_setscope`, `pthread_attr_setstack`, `pthread_attr_setstacksize`, `__pthread_cleanup_pop`,
`__pthread_cleanup_push`, `pthread_condattr_destroy`, `pthread_condattr_getpshared`, `pthread_condattr_init`,
`pthread_condattr_setpshared`, `pthread_equal`, `pthread_getconcurrency`, `pthread_getspecific`, `pthread_key_create`,
`pthread_key_delete`, `pthread_mutexattr_destroy`, `pthread_mutexattr_getpshared`, `pthread_mutexattr_gettype`,
`pthread_mutexattr_init`, `pthread_mutexattr_setpshared`, `pthread_mutexattr_settype`, `pthread_once`,
`pthread_rwlockattr_destroy`, `pthread_rwlockattr_getpshared`, `pthread_rwlockattr_init`, `pthread_rwlockattr_setpshared`,
`pthread_self`, `pthread_setconcurrency`, `pthread_setspecific`, `pthread_spin_destroy`, `pthread_spin_init`,
`pthread_spin_trylock`, `pthread_spin_unlock`, `pthread_testcancel`, `putenv`, `registerFunctionToPSXDLL`,
`sched_get_priority_max`, `sched_get_priority_min`, `__security_check_cookie`, `__security_init_cookie`, `sem_close`,
`sem_open`, `setenv`, `sigaddset`, `sigdelset`, `sigemptyset`, `sigfillset`, `sigismember`, `__sys_alloc`, `__sys_realloc`,
`__sys_unload`, `_Test_DirtyThreadOption`, `__toascii`, `__tolower`, `__toupper`, `__towlower`, `__towupper`, `unsetenv`,
`__wcsntombs`, `__wcstombs`, `___wcstombs_ansi`, `___wcstombs_forced`, `__wcsxfrm`, `__wctomb`, `___wctomb_forced`,
`__wctype`

</details>
<details><summary>Local, with native NT calls (23)</summary>

`brk`, `dirfd`, `freeaddrinfo`, `getreg`, `getreg_strvalue`, `getreg_wstrvalue`, `gettimeofday`, `memcntl`, `mprotect`,
`munmap`, `__PdxVirtualQuery`, `pthread_getschedparam`, `pthread_setschedparam`, `pthread_setschedprio`, `pthread_spin_lock`,
`rewinddir`, `sbrk`, `sched_yield`, `seekdir`, `__sys_mprotect`, `telldir`, `time`, `uname`

</details>
<details><summary>Local, but reported to the server when traced (24)</summary>

`pthread_cond_broadcast`, `pthread_cond_destroy`, `pthread_cond_init`, `pthread_cond_signal`, `pthread_mutex_destroy`,
`pthread_mutex_init`, `pthread_mutex_lock`, `pthread_mutex_timedlock`, `pthread_mutex_trylock`, `pthread_mutex_unlock`,
`pthread_rwlock_destroy`, `pthread_rwlock_init`, `pthread_rwlock_rdlock`, `pthread_rwlock_timedrdlock`,
`pthread_rwlock_timedwrlock`, `pthread_rwlock_tryrdlock`, `pthread_rwlock_trywrlock`, `pthread_rwlock_unlock`,
`pthread_rwlock_wrlock`, `sem_destroy`, `sem_getvalue`, `sem_init`, `sem_post`, `sem_trywait`

</details>
<details><summary>Server (190)</summary>

`accept`, `alarm`, `authenticateuser`, `bind`, `chmod`, `chown`, `chpass`, `connect`, `creat`, `cuserid`, `fchmod`, `fchown`,
`_fdptcheck`, `flock`, `fpathconf`, `fstat`, `fstatvfs`, `fsync`, `ftruncate`, `getaddrinfo`, `getcwd`, `getegid`, `geteuid`,
`getgid`, `getgrent`, `getgrent_nomembers`, `getgrgid`, `__getgrgid_ex`, `__getgrgid_ex_r`, `getgrgid_nomembers`,
`getgrgid_nomembers_r`, `getgrgid_r`, `getgrnam`, `getgrnam_nomembers`, `getgrnam_nomembers_r`, `getgrnam_r`, `getgroups`,
`gethostbyaddr`, `gethostbyname`, `__gethostbyname_r`, `getitimer`, `getlogin`, `getlogin_r`, `getnameinfo`, `getpdomain`,
`getpeername`, `getpgrp`, `getpid`, `getppid`, `getpriority`, `getprotobyname`, `getprotobynumber`, `getpwent`, `getpwnam`,
`getpwnam_r`, `getpwuid`, `__getpwuid_ex`, `__getpwuid_ex_r`, `getpwuid_r`, `getrlimit`, `getsecret`, `getservbyname`,
`getservbyport`, `getsockname`, `getsockopt`, `gettzenv`, `getuid`, `grantpt`, `if_indextoname`, `if_nametoindex`,
`_inx_vhangup`, `ioctl`, `ipcs`, `isatty`, `kill`, `lchown`, `link`, `listen`, `lstat`, `mkdir`, `mkfifo`, `mknod`, `msgctl`,
`msgget`, `msgrcv`, `msgsnd`, `open`, `open_ex`, `pause`, `pipe`, `poll`, `pread`, `pthread_cancel`, `pthread_detach`,
`pthread_join`, `pthread_kill`, `pthread_setcancelstate`, `pthread_setcanceltype`, `pthread_sigmask`, `ptsname`, `ptsname_r`,
`pwrite`, `raise`, `readlink`, `recv`, `recvfrom`, `recvmsg`, `remove`, `rename`, `renamewtmpx`, `rmdir`, `select`, `semctl`,
`semget`, `semop`, `send`, `sendmsg`, `sendto`, `__setids`, `setitimer`, `setpgid`, `setpriority`, `setrlimit`, `setsecret`,
`setsid`, `setsockopt`, `settimeofday`, `setuser`, `shmat`, `shmctl`, `shmdt`, `shmget`, `shutdown`, `sigaction`, `signal`,
`sigpending`, `sigprocmask`, `sigsuspend`, `sigwait`, `socket`, `socketpair`, `stat`, `statvfs`, `symlink`, `__sys_load`,
`sysconf`, `tcdrain`, `tcflow`, `tcflush`, `tcgetattr`, `tcgetpgrp`, `tcsendbreak`, `tcsetattr`, `tcsetpgrp`, `truncate`,
`ttyname`, `ttyname_r`, `ttyslot`, `uidtontsid`, `uidtontsid_r`, `umask`, `unixpath2win`, `unlink`, `usleep`, `utime`,
`wait`, `waitpid`, `__wcs_chmod`, `__wcs_chown`, `__wcs_lchown`, `__wcs_link`, `__wcs_lstat`, `__wcs_mkdir`, `__wcs_mkfifo`,
`__wcs_mknod`, `__wcs_open`, `__wcs_readlink`, `__wcs_remove`, `__wcs_rename`, `__wcs_renamewtmpx`, `__wcs_rmdir`,
`__wcs_stat`, `__wcs_statvfs`, `__wcs_symlink`, `__wcs_unlink`, `__wcs_utime`, `winpath2unix`, `__xtiConfirmEndpointState`,
`__xtiUnbindEndpoint`, `__xtiUpdateEndpointState`

</details>
<details><summary>Both the server and native NT calls (65)</summary>

`access`, `chdir`, `chroot`, `close`, `close_ex`, `closedir`, `dup`, `dup2`, `endutxent`, `env_cron`, `env_expand_win`,
`env_login`, `env_winlogin`, `execl`, `execl_asuser`, `execle`, `execle_asuser`, `execlp`, `execlp_asuser`, `execv`,
`execv_asuser`, `execve`, `execve_asuser`, `execvp`, `execvp_asuser`, `_exit`, `fchdir`, `fcntl`, `fork`, `getrusage`,
`getutxent`, `getutxid`, `getutxline`, `__iconv_open`, `lseek`, `mmap`, `opendir`, `pathconf`, `__pathsearch`,
`pthread_cond_timedwait`, `pthread_cond_wait`, `pthread_create`, `pthread_exit`, `pututxline`, `read`, `read_ex`, `readdir`,
`readdir_r`, `sem_timedwait`, `sem_wait`, `___setlocale_convert`, `setup_locale`, `setutxent`, `sleep`, `__sys_reloc`,
`syscall`, `system`, `times`, `__vfork`, `__wcs_access`, `__wcs_chdir`, `__wcs_chroot`, `__wcs_opendir`, `__wcs_pathconf`,
`write`

</details>

## `psxdll.dll` and `psxdllsvr.dll`

| | `psxdll.dll` | `psxdllsvr.dll` |
| --- | --- | --- |
| Exported names, x64 | 833 | 774, all of them also in `psxdll.dll` |
| Exported names, x86 | 829 | 769, all of them also in `psxdll.dll` |
| Who holds the locale | The DLL. It loads the locale files itself | The C library. It passes its state to the DLL through one exported function |
| Character and conversion functions, such as `isalpha`, `mbstowcs`, `localeconv` | Exported | **Not exported** |
| Path and user names are converted with | The ANSI code page of Windows | The character set of the program's current locale. In the locales `C` and `POSIX`, the ANSI code page |
| Japanese EUC-JP encoding | No special case | Recognized. Requests to read and write then carry a mark for the server. What the server does with it was not studied |
| Requests to the server | The same functions send the same numbers with the same lengths | |

- **The effect for a program** (INFERRED): with `psxdllsvr.dll`, a file name in the program's own character set is found even if Windows
  uses another code page. With `psxdll.dll`, the locale of the program does not affect file names.
- **`PSXLIBC.DLL` cannot run on `psxdllsvr.dll`.** It imports 460 names, and 59 of them are missing there. So the second DLL needs
  another C library, one that brings its own character functions.
- **It serves the SVR-5 utilities.** SUA has an optional second set of commands below `/svr-5`, in the style of UNIX System V. In
  the installer, 136 of their programs contain the name `psxdllsvr.dll`, and two contain `psxdll.dll` (OBSERVED). The set has its own
  locale files, and its own `libc.a`. That this library is the missing second C library is INFERRED.
- **No other user was found.** Outside `/svr-5`, only `fileinfo` contains the name, in the installer and on the VM. Its text lists the
  files of the subsystem. The SVR-5 utilities are not installed on the VM. The scans searched for the name as text. In the
  installer, only programs and libraries from 200 bytes to 12 MB were searched. On the VM, only the SUA directory and the `psx*`
  and `posix*` files of Windows were, and three files could not be read.
- **No x64 program for it was found.** The 136 programs are x86. Windows still contains the x64 build.
- **The SDK headers know this environment too.** With the macro `_SVR_I18N`, `wchar_t` is an `int` and a character can have
  6 bytes. Without it, the limit is 2. A program for one environment is therefore not compatible with the other (INFERRED).

## What this means for PIF

- **The server is the centre of SUA, not a helper.** 255 of the 467 functions need it for their own work, on at least
  one path. A design without a server
  (candidate B) must find another place for process IDs, signal state, descriptors, sessions and `umask`.
- **The first functions to build need no server** for their own work. Time, memory, mutexes, thread-specific data and environment can be tested
  alone (INFERRED). This fits an early runtime prototype and proves nothing about the subsystem.
- **One request for each `getpid` is a choice of SUA, not a need.** PIF could keep such values in the program, but
  must then update them in `fork` and `vfork` children (INFERRED).
- **The character set of file names needs a decision.** SUA shipped two answers. PIF should choose one rule on purpose.
- **PIF does not need two client DLLs** if the locale has one owner (INFERRED). Of the programs for the second DLL, only the x86
  SVR-5 utilities are known.

## Limits

- One build of one release. Interix and SFU were not examined.
- The classes come from the code. The test covers 48 cases, not all 467 functions. It shows whether the server runs, not which
  request it gets. A server thread that starts and ends between two measurements would not be counted.
- The first version of this classification was wrong for `access` and for four waiting functions. The test found the first error.
  Similar errors in untested functions are possible.
- `libc.a`, the static C library, was not read. The internals of `PSXLIBC.DLL` were not studied beyond its imports.
- The x86 DLLs were not classified.
