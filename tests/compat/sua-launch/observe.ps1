# Starts SUA programs from Windows and looks at the processes from outside SUA. It ends no process: the programs end when the
# observer creates a file, or on their own after about 30 seconds. Needs an administrator's 64-bit PowerShell.
Add-Type @"
using System;using System.Collections.Generic;using System.Runtime.InteropServices;using System.Text;
public class P{public int Id,Parent;public string Name;public long Created;}
public class Started{public int Id;public IntPtr Handle;}
public static class Native{
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]struct SI{public int cb;public string a,desktop,title;public int x,y,w,h,cx,cy,fill,flags;public short show,n;public IntPtr r,i,o,e;}
 [StructLayout(LayoutKind.Sequential)]struct PI{public IntPtr process,thread;public int pid,tid;}
 [DllImport("ntdll.dll")]static extern int NtQuerySystemInformation(int c,IntPtr b,int n,out int r);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool CreateProcessW(string app,StringBuilder cmd,IntPtr a,IntPtr b,bool inherit,uint flags,IntPtr env,string dir,ref SI s,out PI p);
 [DllImport("kernel32.dll",SetLastError=true)]static extern IntPtr OpenProcess(uint a,bool i,int p);
 [DllImport("kernel32.dll",SetLastError=true)]static extern uint WaitForSingleObject(IntPtr h,uint ms);
 [DllImport("kernel32.dll")]static extern bool GetExitCodeProcess(IntPtr h,out uint c);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")]static extern bool GetProcessTimes(IntPtr h,out long created,out long ended,out long kernel,out long user);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern bool QueryFullProcessImageNameW(IntPtr h,uint f,StringBuilder s,ref int n);
 // All processes. 256 bytes per process and 80 per thread on 64-bit Windows; the first entry has its threads behind it.
 public static List<P> Processes(){int n=1<<20,r;IntPtr b;for(;;){b=Marshal.AllocHGlobal(n);int s=NtQuerySystemInformation(5,b,n,out r);if(s==0)break;Marshal.FreeHGlobal(b);if(s!=unchecked((int)0xC0000004))throw new Exception("processes "+s.ToString("X"));n*=2;}
  var l=new List<P>();long p=b.ToInt64();for(;;){IntPtr q=new IntPtr(p);int next=Marshal.ReadInt32(q),chars=Marshal.ReadInt16(q,56)/2;l.Add(new P{Id=(int)Marshal.ReadInt64(q,80),Parent=(int)Marshal.ReadInt64(q,88),Created=Marshal.ReadInt64(q,32),Name=chars>0?Marshal.PtrToStringUni(Marshal.ReadIntPtr(q,64),chars):""});if(next==0)break;p+=next;}
  Marshal.FreeHGlobal(b);return l;}
 // CREATE_NO_WINDOW: the new process gets a console of its own that is not shown.
 public static Started Start(string app,string cmd,string dir){var s=new SI();s.cb=Marshal.SizeOf(typeof(SI));PI p;if(!CreateProcessW(app,new StringBuilder(cmd,2000),IntPtr.Zero,IntPtr.Zero,false,0x08000000,IntPtr.Zero,dir,ref s,out p))throw new Exception("CreateProcess error "+Marshal.GetLastWin32Error());CloseHandle(p.thread);return new Started{Id=p.pid,Handle=p.process};}
 public static IntPtr Open(int pid){return Open(pid,0x101000u);} // to wait and to read
 public static IntPtr Open(int pid,uint rights){IntPtr h=OpenProcess(rights,false,pid);if(h==IntPtr.Zero)throw new Exception("cannot open process, error "+Marshal.GetLastWin32Error());return h;}
 public static long Created(IntPtr h){long c,e,k,u;if(!GetProcessTimes(h,out c,out e,out k,out u))throw new Exception("no creation time");return c;}
 public static string Image(IntPtr h){int n=2000;var s=new StringBuilder(n);if(!QueryFullProcessImageNameW(h,0,s,ref n))throw new Exception("no image path");return s.ToString();}
 public static void Close(IntPtr h){CloseHandle(h);}
 // Only WAIT_TIMEOUT means that the process still runs. Any other result, such as WAIT_FAILED, is an error.
 public static bool Ended(IntPtr h,uint ms){uint r=WaitForSingleObject(h,ms);if(r==0)return true;if(r==0x102)return false;throw new Exception("the wait failed, result "+r.ToString("X")+", error "+Marshal.GetLastWin32Error());}
 public static long ExitCode(IntPtr h){uint c;if(!Ended(h,20000)||!GetExitCodeProcess(h,out c))throw new Exception("the process did not end");return c;}
}
"@

function Get-Server { $p=@([Native]::Processes() | ? { $_.Name -eq 'psxss.exe' }); if ($p.Count -ne 1) { throw "$($p.Count) server processes" }; $p[0] }

function Wait-File($path, $seconds) { $w=[Diagnostics.Stopwatch]::StartNew(); while (-not [IO.File]::Exists($path)) { if ($w.Elapsed.TotalSeconds -gt $seconds) { throw "no $(Split-Path $path -Leaf)" }; Start-Sleep -Milliseconds 5 } }

# The parent that NT records for a process: a live process that is older than it, or a process that has ended. It need not be the
# creator, because whoever creates a process can name another parent.
function Get-Parent($process, $all, $started) {
  if ($process.Parent -eq $started) { return 'the process that the caller got' } # its handle is open, so its ID is not in use again
  $m=@($all | ? { $_.Id -eq $process.Parent -and $_.Created -le $process.Created }); if ($m.Count -eq 1) { $m[0].Name } else { 'a process that has ended' }
}

# Waits on this PowerShell with a handle that may wait and with one that may not. Returns what is wrong, or nothing.
function Test-Wait {
  $h=[Native]::Open($PID); try { if ([Native]::Ended($h, 0)) { 'a running process was reported as ended' } } finally { [Native]::Close($h) }
  $h=[Native]::Open($PID, 0x1000); try { [void][Native]::Ended($h, 0); 'a failed wait was not noticed' } catch { if ("$_" -notmatch 'the wait failed, result FFFFFFFF, error 5') { "unexpected error: $_" } } finally { [Native]::Close($h) }
}

# Starts one program and follows it to its end. $start is the Windows program to start, $words its command line.
function Watch-Launch($case, $start, $words, $directory, $path, $name) {
  $s=[Native]::Start($start, $words, $directory); $h=[IntPtr]::Zero
  try {
    "$case, the caller gets a process that runs: $([Native]::Image($s.Handle).ToLower().Replace("$env:SystemRoot\".ToLower(),''))"
    if ($start -eq $path) { # psxrun.exe can end before its command line is read
      $line=@(Get-WmiObject Win32_Process -Filter "ProcessId=$($s.Id)" | % { $_.CommandLine }) -join ''
      "$case, its command line: $($line.Replace($path,'PROGRAM').Replace($unix,'UNIX').Replace($directory,'DIRECTORY').Replace($env:SystemRoot,'WINDOWS'))"
    }
    Wait-File "$directory\$name.txt" 25; $all=[Native]::Processes()
    $p=@($all | ? { $_.Name -eq (Split-Path $path -Leaf) }); if ($p.Count -ne 1) { throw "${case}: $($p.Count) processes of the program" }
    $h=[Native]::Open($p[0].Id); if ([Native]::Created($h) -ne $p[0].Created -or [Native]::Image($h) -ne $path) { throw "${case}: another process has this name" }
    "$case, the program runs in this process: $(if ($p[0].Id -eq $s.Id) { 'yes' } else { 'no' })"
    "$case, the recorded NT parent of the program: $(Get-Parent $p[0] $all $s.Id)"
    "$case, while the program runs the caller sees: $(if ([Native]::Ended($s.Handle, 2000)) { "the end, exit code $([Native]::ExitCode($s.Handle))" } else { 'a running process' })"
    [IO.File]::WriteAllText("$directory\$name.go",'')
    "$case, NT exit code of the program: $([Native]::ExitCode($h))"
    "$case, exit code for the caller: $([Native]::ExitCode($s.Handle))"
    [IO.File]::ReadAllLines("$directory\$name.txt") | % { "$case, inside, $($_.Replace('OBS ',''))" }
  } finally { [Native]::Close($s.Handle); if ($h -ne [IntPtr]::Zero) { [Native]::Close($h) }; [IO.File]::WriteAllText("$directory\$name.go",'') }
}

# Compares two lists of lines, in order. Returns the reasons why they do not agree, or nothing.
function Test-Lines($lines, $expected, $count) {
  $l=@($lines); $e=@($expected); if ($e.Count -ne $count) { "$($e.Count) expected lines in place of $count" }
  if ($l.Count -ne $e.Count) { "$($l.Count) lines in place of $($e.Count)" }
  for ($i=0; $i -lt [Math]::Max($l.Count,$e.Count); $i++) { if ($l[$i] -cne $e[$i]) { "line $($i+1) is '$($l[$i])', expected '$($e[$i])'" } }
}
