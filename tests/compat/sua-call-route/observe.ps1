# Counts how often the threads of the subsystem server start to run while a program repeats one call. Read-only.
# Needs a 64-bit PowerShell. The server runs a thread for each request, so the count grows by about one per request.
Add-Type @"
using System;using System.Collections.Generic;using System.Runtime.InteropServices;
public static class Native{
 [DllImport("ntdll.dll")]static extern int NtQuerySystemInformation(int c,IntPtr b,int n,out int r);
 // Context switches of each thread of one process, by thread ID and start time. Structure sizes for 64-bit Windows: 256 bytes per process, 80 per thread.
 public static Dictionary<string,uint> Switches(int pid){int n=1<<20,r;IntPtr b;for(;;){b=Marshal.AllocHGlobal(n);int s=NtQuerySystemInformation(5,b,n,out r);if(s==0)break;Marshal.FreeHGlobal(b);if(s!=unchecked((int)0xC0000004))throw new Exception("processes "+s.ToString("X"));n*=2;}
  var d=new Dictionary<string,uint>();long p=b.ToInt64();for(;;){IntPtr q=new IntPtr(p);int next=Marshal.ReadInt32(q),threads=Marshal.ReadInt32(q,4);if(Marshal.ReadInt64(q,80)==pid)for(int i=0;i<threads;i++){IntPtr t=new IntPtr(p+256+80*i);if(Marshal.ReadInt64(t,40)!=pid)throw new Exception("unexpected structure");d[Marshal.ReadInt64(t,48)+"@"+Marshal.ReadInt64(t,16)]=(uint)Marshal.ReadInt32(t,64);}if(next==0)break;p+=next;}
  Marshal.FreeHGlobal(b);return d;}
}
"@

function Get-Server { $p=@(Get-Process psxss); if ($p.Count -ne 1) { throw "$($p.Count) server processes" }; $p[0].Id }

function Get-Switches($server) { $d=[Native]::Switches($server); if ($d.Count -lt 1) { throw 'the server is gone' }; $d }

# How much the count of all threads together has grown. A thread that is new started at 0. The result is -1 if a thread has
# ended or its count went back, because the growth is then not known.
function Get-Growth($before, $after) {
  foreach ($k in $before.Keys) { if (-not $after.ContainsKey($k) -or $after[$k] -lt $before[$k]) { return [long]-1 } }
  $n=[long]0; foreach ($k in $after.Keys) { $old=[long]0; if ($before.ContainsKey($k)) { $old=[long]$before[$k] }; $n+=[long]$after[$k]-$old }; $n
}

# At least one run of a server thread for every two calls means "server", at most one for every ten calls means "local".
function Get-Route($growth, $calls) { if ($growth -lt 0) { 'unclear' } elseif ($growth -ge $calls/2) { 'server' } elseif ($growth -le $calls/10) { 'local' } else { 'unclear' } }

function Wait-File($path, $seconds) { $w=[Diagnostics.Stopwatch]::StartNew(); while (-not [IO.File]::Exists($path)) { if ($w.Elapsed.TotalSeconds -gt $seconds) { throw "no $(Split-Path $path -Leaf)" }; Start-Sleep -Milliseconds 5 } }

# Leads one program through its steps. Returns the growth during each of them.
function Watch-Steps($directory, $server, $count) {
  Wait-File "$directory\ready-0" 20; $before=Get-Switches $server
  for ($i=0; $i -lt $count; $i++) {
    [IO.File]::WriteAllText("$directory\go-$i",'')
    $next=if ($i -eq $count-1) { 'end' } else { $i+1 }
    Wait-File "$directory\ready-$next" 20
    $after=Get-Switches $server; Get-Growth $before $after; $before=$after
  }
  [IO.File]::WriteAllText("$directory\go-end",'')
}

# The names of the cases in the order in which the program reported them.
function Get-Names($lines) { $lines | % { if ($_ -cmatch '^OBS CALL (\S+) ') { $matches[1] } } }

# Compares two lists of case names. Returns the reasons why they do not agree, or nothing.
function Test-Names($names, $expected, $what) {
  $n=@($names); $e=@($expected); if ($n.Count -eq 0) { "${what}: no names" }
  $n | group -CaseSensitive | ? { $_.Count -gt 1 } | % { "${what}: $($_.Name) appears $($_.Count) times" }
  if ($n.Count -ne $e.Count) { "${what}: $($n.Count) names in place of $($e.Count)" }
  for ($i=0; $i -lt [Math]::Min($n.Count,$e.Count); $i++) { if ($n[$i] -cne $e[$i]) { "${what}: name $i is $($n[$i]), expected $($e[$i])"; break } }
}

# Checks the lines "NAME ROUTE" of the expected routes. Only local and server can be expected, never unclear. Returns the bad lines, or nothing.
function Test-Expected($expected) { @($expected) | ? { $_ -cnotmatch '\A\S+ (local|server)\z' } | % { "not an expected route: '$_'" } }

# Compares the measured growth with the expected routes. Returns the reasons why it is not acceptable, or nothing.
function Test-Routes($growth, $expected, $calls) {
  $bad=@(Test-Expected $expected); if ($bad) { $bad; return }
  $g=@($growth); if ($g.Count -ne $expected.Count) { "$($g.Count) measurements in place of $($expected.Count)"; return }
  for ($i=0; $i -lt $g.Count; $i++) { $name,$route=$expected[$i] -split ' '; $is=Get-Route $g[$i] $calls; if ($is -ceq 'unclear' -or $is -cne $route) { "$name is $is ($($g[$i])), expected $route" } }
}
