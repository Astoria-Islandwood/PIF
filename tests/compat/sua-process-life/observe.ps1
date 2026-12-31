# Looks at the processes of "lifestate deliver" and "lifestate image" from outside SUA. It reads thread counts and exit codes.
# It ends one process: the test process of the case "ended-from-outside". Before that it checks, on the handle that it uses, that
# the process runs the private copy of this job. Needs an administrator's 64-bit PowerShell.
Add-Type @"
using System;using System.Collections.Generic;using System.Runtime.InteropServices;using System.Text;
public class P{public int Id,Parent;public string Name;public long Created;public List<T> Threads=new List<T>();}
public class T{public long Id,Created;public uint Switches;public int State,Reason;}
public static class Native{
 [DllImport("ntdll.dll")]static extern int NtQuerySystemInformation(int c,IntPtr b,int n,out int r);
 [DllImport("kernel32.dll",SetLastError=true)]static extern IntPtr OpenProcess(uint a,bool i,int p);
 [DllImport("kernel32.dll")]static extern uint WaitForSingleObject(IntPtr h,uint ms);
 [DllImport("kernel32.dll")]static extern bool GetExitCodeProcess(IntPtr h,out uint c);
 [DllImport("kernel32.dll")]static extern bool TerminateProcess(IntPtr h,uint c);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")]static extern bool GetProcessTimes(IntPtr h,out long created,out long ended,out long kernel,out long user);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern bool QueryFullProcessImageNameW(IntPtr h,uint f,StringBuilder s,ref int n);
 // All processes with their threads. Structure sizes for 64-bit Windows: 256 bytes per process, 80 per thread.
 public static List<P> Processes(){int n=1<<20,r;IntPtr b;for(;;){b=Marshal.AllocHGlobal(n);int s=NtQuerySystemInformation(5,b,n,out r);if(s==0)break;Marshal.FreeHGlobal(b);if(s!=unchecked((int)0xC0000004))throw new Exception("processes "+s.ToString("X"));n*=2;}
  var l=new List<P>();long p=b.ToInt64();for(;;){IntPtr q=new IntPtr(p);int next=Marshal.ReadInt32(q),threads=Marshal.ReadInt32(q,4),chars=Marshal.ReadInt16(q,56)/2;var x=new P{Id=(int)Marshal.ReadInt64(q,80),Parent=(int)Marshal.ReadInt64(q,88),Created=Marshal.ReadInt64(q,32),Name=chars>0?Marshal.PtrToStringUni(Marshal.ReadIntPtr(q,64),chars):""};
   for(int i=0;i<threads;i++){IntPtr t=new IntPtr(p+256+80*i);if(Marshal.ReadInt64(t,40)!=x.Id)throw new Exception("unexpected structure");x.Threads.Add(new T{Id=Marshal.ReadInt64(t,48),Created=Marshal.ReadInt64(t,16),Switches=(uint)Marshal.ReadInt32(t,64),State=Marshal.ReadInt32(t,68),Reason=Marshal.ReadInt32(t,72)});}
   l.Add(x);if(next==0)break;p+=next;}
  Marshal.FreeHGlobal(b);return l;}
 // The handle keeps the exit code readable and the process ID reserved after the process has ended. Rights: query, wait, and
 // only if asked for, terminate.
 public static IntPtr Open(int pid,bool end){IntPtr h=OpenProcess(end?0x101001u:0x101000u,false,pid);if(h==IntPtr.Zero)throw new Exception("cannot open process, error "+Marshal.GetLastWin32Error());return h;}
 public static long Created(IntPtr h){long c,e,k,u;if(!GetProcessTimes(h,out c,out e,out k,out u))throw new Exception("no creation time");return c;}
 public static string Image(IntPtr h){int n=2000;var s=new StringBuilder(n);if(!QueryFullProcessImageNameW(h,0,s,ref n))throw new Exception("no image path");return s.ToString();}
 public static void Close(IntPtr h){CloseHandle(h);}
 public static long ExitCode(IntPtr h){uint c;if(WaitForSingleObject(h,20000)!=0||!GetExitCodeProcess(h,out c))throw new Exception("the process did not end");return c;}
 public static void End(IntPtr h,uint c){if(!TerminateProcess(h,c))throw new Exception("cannot end the process");}
}
"@

function Get-Server { $p=@([Native]::Processes() | ? { $_.Name -eq 'psxss.exe' }); if ($p.Count -ne 1) { throw "$($p.Count) server processes" }; $p[0] }

function Wait-File($path, $seconds) { $w=[Diagnostics.Stopwatch]::StartNew(); while (-not [IO.File]::Exists($path)) { if ($w.Elapsed.TotalSeconds -gt $seconds) { throw "no $(Split-Path $path -Leaf)" }; Start-Sleep -Milliseconds 5 } }

# A handle to exactly this process, which has to run exactly this file. The process ID may belong to another process by now.
function Open-Process($process, $path, [bool]$end) {
  $h=[Native]::Open($process.Id, $end)
  try {
    if ([Native]::Created($h) -ne $process.Created) { throw "process $($process.Id) was replaced" }
    $image=[Native]::Image($h); if ($image -ne $path) { throw "process $($process.Id) runs another file: $image" }
  } catch { [Native]::Close($h); throw }
  $h
}

# Of two processes, the one that the other one has made.
function Select-Child($pair) {
  $p=@($pair); $c=@($p | ? { $x=$_; @($p | ? { $_.Id -eq $x.Parent -and $_.Id -ne $x.Id -and $_.Created -le $x.Created }).Count -eq 1 })
  if ($p.Count -ne 2 -or $c.Count -ne 1) { throw "$($p.Count) processes and $($c.Count) children" }; $c[0]
}

# The test process. Every process with this file name has to run this file, which is in the private directory of the job.
function Get-Child($path) {
  $name=Split-Path $path -Leaf; $p=@([Native]::Processes() | ? { $_.Name -eq $name })
  foreach ($x in $p) { [Native]::Close((Open-Process $x $path $false)) }
  Select-Child $p
}

# Shows that the functions above refuse strange processes. Returns lines that start with "pass" or "FAIL".
function Test-Identity($directory) {
  function Start-Pair($file) { # a copy of cmd.exe that starts itself again and ends after some seconds
    $null=New-Item -ItemType Directory (Split-Path $file); Copy-Item "$env:SystemRoot\System32\cmd.exe" $file; $n=Split-Path $file -Leaf
    Start-Process $file "/c `"`"$file`" /c ping -n 6 127.0.0.1 >nul`"" -WindowStyle Hidden
    for ($i=0; $i -lt 400 -and @([Native]::Processes() | ? { $_.Name -eq $n }).Count -ne 2; $i++) { Start-Sleep -Milliseconds 10 }
  }
  function Test-Refusal($what, $reason, $action) {
    $answer=try { $null=& $action; 'accepted' } catch { "$_" }
    if ($answer -match $reason) { "pass identity: refused, $what" } else { "FAIL identity: $what, $answer" }
  }
  $n='pair-'+[Guid]::NewGuid().ToString('N')+'.exe'; $other="$directory\other\$n"; Start-Pair $other
  $child=Get-Child $other; $h=Open-Process $child $other $false; "pass identity: accepted, the expected pair"
  try {
    Test-Refusal 'another pair with the same file name' 'runs another file' { Get-Child "$directory\own\$n" }
    $old=New-Object P -Property @{ Id=$child.Id; Parent=$child.Parent; Name=$child.Name; Created=$child.Created-1 }
    Test-Refusal 'another process with the same ID' 'was replaced' { [Native]::Close((Open-Process $old $other $false)) }
    $a=New-Object P -Property @{ Id=8; Parent=4; Created=10 }; $b=New-Object P -Property @{ Id=12; Parent=16; Created=20 }
    Test-Refusal 'a child of another parent' '0 children' { Select-Child $a,$b }
    $b.Parent=8; $b.Created=5; Test-Refusal 'a child that is older than its parent' '0 children' { Select-Child $a,$b }
    $b.Created=20; if ((Select-Child $a,$b).Id -eq 12) { 'pass identity: accepted, a correct pair' } else { 'FAIL identity: a correct pair' }
    $null=[Native]::ExitCode($h)
  } finally { [Native]::Close($h) }
}

# Sums up how often the hidden thread ran. Only the first two answers are ever expected.
function Get-Use([long]$growth, [long]$signals) { if ($growth -ge $signals) { "ran at least $signals times" } elseif ($growth -eq 0) { 'did not run' } else { "ran $growth times" } }

# How often one thread has started to run between two views of a process.
function Get-Growth($before, $after, $id) {
  $x=@($before.Threads | ? { $_.Id -eq $id }); $y=@($after.Threads | ? { $_.Id -eq $id })
  if ($x.Count -ne 1 -or $y.Count -ne 1 -or $x[0].Created -ne $y[0].Created) { throw 'a thread was replaced' }; [long]$y[0].Switches-$x[0].Switches
}

# What a thread does at the moment of the view: its state and, if it waits (state 5), the reason that NT gives.
function Get-State($process, $id) { $t=@($process.Threads | ? { $_.Id -eq $id }); if ($t[0].State -eq 5) { "waiting for reason $($t[0].Reason)" } else { "state $($t[0].State)" } }

# Leads "deliver" through its cases. The program reports the ID of its own thread. The other thread is the hidden one.
function Watch-Deliver($directory, $path) {
  $cases='computing','waiting-in-NT','waiting-in-the-server','sending-to-itself'
  for ($k=0; $k -lt 4; $k++) {
    Wait-File "$directory\ready-$k" 40; $a=Get-Child $path
    [IO.File]::WriteAllText("$directory\go-$k",''); Wait-File "$directory\done-$k" 40; $b=Get-Child $path
    [IO.File]::WriteAllText("$directory\seen-$k",'')
    if ($a.Id -ne $b.Id -or $a.Created -ne $b.Created -or $a.Threads.Count -ne 2 -or $b.Threads.Count -ne 2) { throw "$($cases[$k]): not the same process with two threads" }
    $own=[long][IO.File]::ReadAllText("$directory\thread-$k"); $hidden=@($a.Threads | ? { $_.Id -ne $own } | % { $_.Id })
    if ($hidden.Count -ne 1) { throw "$($cases[$k]): the program has no thread $own" }
    $growth=Get-Growth $a $b $hidden[0]
    New-Object PSObject -Property @{ Line="DELIVER $($cases[$k]): hidden thread $(Get-Use $growth 100)"; Detail="$($cases[$k]): 100 signals, own thread ran $(Get-Growth $a $b $own) times, hidden thread $growth times. $(Get-State $a $own) before, $(Get-State $b $own) after" }
  }
}

function Format-Code($code) { if ($code -lt 256) { "$code" } else { '0x{0:X8}' -f $code } }

# Leads "image" through its cases. Reads the NT exit code of each process.
function Watch-Image($directory, $path, $after, $server) {
  $cases='exec-then-exit-7','SIGTERM','SIGKILL','fault','ended-from-outside','win32-SIGTERM','exit-15'
  $ping="$env:SystemRoot\System32\PING.EXE"; $old=@([Native]::Processes() | ? { $_.Name -eq 'ping.exe' } | % { $_.Id })
  for ($k=0; $k -lt 7; $k++) {
    Wait-File "$directory\ready-$k" 40; $h2=$null
    if ($k -eq 5) {
      $new=@([Native]::Processes() | ? { $_.Name -eq 'ping.exe' -and $old -notcontains $_.Id }); if ($new.Count -ne 1) { throw "$($new.Count) processes of ping.exe" }
      $child=$new[0]; $h=Open-Process $child $ping $false; $by=if ($child.Parent -eq $server.Id) { 'psxss' } else { "process $($child.Parent)" }
    } else { $child=Get-Child $path; $h=Open-Process $child $path ($k -eq 4) }
    try {
      [IO.File]::WriteAllText("$directory\go-$k",'')
      if ($k -eq 0) {
        Wait-File "$directory\replaced-0" 40; $n=Split-Path $after -Leaf
        $new=@([Native]::Processes() | ? { $_.Name -eq $n }); if ($new.Count -ne 1) { throw "$($new.Count) processes of $n" }
        $h2=Open-Process $new[0] $after $false
        $made=if ($new[0].Id -eq $child.Id) { 'the same NT process' } elseif ($new[0].Parent -eq $child.Id) { 'a new NT process made by the program itself' } else { "a new NT process made by $($new[0].Parent)" }
        $first=[Native]::ExitCode($h); [IO.File]::WriteAllText("$directory\end-0",'')
        $text="NT exit code $(Format-Code $first), then $made, NT exit code $(Format-Code ([Native]::ExitCode($h2)))"
      } else {
        if ($k -eq 4) { [Native]::End($h, 77) }
        $text="NT exit code $(Format-Code ([Native]::ExitCode($h)))"; if ($k -eq 5) { $text="Win32 process made by $by, $text" }
      }
    } finally { [Native]::Close($h); if ($h2) { [Native]::Close($h2) } }
    Wait-File "$directory\done-$k" 40; [IO.File]::WriteAllText("$directory\seen-$k",'')
    "IMAGE $($cases[$k]): $text"
  }
}

# Compares two lists of lines. Returns the reasons why they do not agree, or nothing.
function Test-Lines($lines, $expected) {
  $l=@($lines); $e=@($expected); if ($e.Count -ne 22) { "the expected record has $($e.Count) lines" }; if ($l.Count -ne $e.Count) { "$($l.Count) lines in place of $($e.Count)" }
  for ($i=0; $i -lt [Math]::Min($l.Count,$e.Count); $i++) { if ($l[$i] -cne $e[$i]) { "found '$($l[$i])', expected '$($e[$i])'" } }
}
