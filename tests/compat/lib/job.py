"""Packs a compatibility test into one PowerShell 3.0 script for the reference VM.

The script unpacks the files into a new directory below %TEMP%, starts run.sh there, prints its result and removes the
directory, also after a failure. It ends with exit code 0 only if the last line of the result is "finished failures=0" and
$problems is empty.
"""
import base64
import pathlib

LIBRARY = pathlib.Path(__file__).parent
CLEANUP = 150  # seconds to try to remove the directory; longer than any program of the tests can wait

# Only for jobs with stop=True. Get-Mine finds the processes of the job: what Start-Process gave, which ends early, all that
# descend from it, and all whose program is in the directory. It has to be called often, because the parent of a process can
# only be recognized while the job knows it. Get-Left lists those that are not known to have ended. The list of processes only
# helps to find them. Whether one has ended is asked from Windows: the job opens each process when it finds it, and while it is
# open, its ID cannot be used again. If it cannot be opened, only error 87 (no process has this ID) means that it has ended.
# In every other case it counts as "not ended", and in doubt a strange process is counted. The job never ends a process.
# The end of the test is only confirmed if its shell was found and has ended, or if the launch failed.
WATCH = r'''
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class PifProcess {
  [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr OpenProcess(uint access, bool inherit, int id);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
  // a handle that can only be waited for, or the error as a negative number
  public static long Open(int id) { IntPtr h=OpenProcess(0x100000, false, id); if (h!=IntPtr.Zero) return h.ToInt64(); int e=Marshal.GetLastWin32Error(); return e>0 ? -e : -1; }
  public static bool Ended(long handle) { return WaitForSingleObject(new IntPtr(handle), 0)==0; }
}
'@
$mine=@{}; $shell=$null; $below=@{}; $first=0; $tried=$false; $mark=Split-Path $d -Leaf
$since=[Management.ManagementDateTimeConverter]::ToDmtfDateTime((Get-Date))
function Get-Mine {
  $all=@(Get-WmiObject Win32_Process); if (-not @($all | ? { $_.ProcessId -eq $PID })) { throw 'the list of processes is not complete' }
  $now=@{}; foreach ($x in $all) { $now[[int]$x.ProcessId]="$($x.CreationDate)" }
  do { $grew=$false
    foreach ($x in $all) {
      $id=[int]$x.ProcessId; $up=[int]$x.ParentProcessId; $made=$now[$id]; if ($made -and $made -lt $since) { continue }
      if (@($mine.Values | ? { $_.Id -eq $id -and (-not $made -or -not $_.Made -or $_.Made -eq $made) }).Count) { continue }
      $child=($first -and $up -eq $first) -or @($mine.Values | ? { $_.Id -eq $up -and (-not $made -or $_.Made -le $made) -and (-not $now[$up] -or -not $_.Made -or $now[$up] -eq $_.Made) }).Count
      if ($id -eq $first -or $child -or "$($x.ExecutablePath)".Contains($mark)) {
        $new=New-Object PSObject -Property @{ Id=$id; Made=$made; Name=$x.Name; Handle=0; Ended=$false }; $null=Test-Ended $new
        $mine["$id $made"]=$new; $grew=$true
        if ($first -and $up -eq $first) { $below[$x.Name]=1; if ($x.Name -match '^ksh(\.exe)?$') { $script:shell=$new } }
      }
    }
  } while ($grew)
}
function Test-Ended($p) {
  if (-not $p.Ended) {
    if ($p.Handle -le 0) { $p.Handle=[PifProcess]::Open($p.Id) }
    $p.Ended=$p.Handle -eq -87 -or ($p.Handle -gt 0 -and [PifProcess]::Ended($p.Handle))
  }
  $p.Ended
}
function Get-Left { Get-Mine; @($mine.Values | ? { -not (Test-Ended $_) } | % { "$($_.Name) $($_.Id)$(if ($_.Handle -le 0) { " (cannot be opened, error $(-$_.Handle))" })" }) }
'''
END = '[IO.File]::WriteAllText("$d\\stop",\'\')\n'
STOP = r'''
  [IO.File]::WriteAllText("$d\stop",''); $left=@('unknown')
  try { while (($left=@(Get-Left)).Count -and $c.Elapsed.TotalSeconds -lt CLEANUP) { Start-Sleep -Milliseconds 500 } } catch { $problems+="$_" }
  $ended=-not $left.Count -and (-not $tried -or ($shell -and $shell.Ended))
  "processes of the job: shell=$(if ($shell) { "$($shell.Name) $($shell.Id) ended=$($shell.Ended)" }) seen=$($mine.Count) left=$($left.Count) after $([int]$c.Elapsed.TotalSeconds) s"
  if ($tried -and -not $shell) { $problems+="the shell of the test was never seen, so its end is not confirmed. Below the launcher: $($below.Keys -join ', ')" }
  if ($left.Count) { $problems+="not known to have ended: $($left -join ', ')" }'''


def write(output, directory, files, before='', meanwhile='', after='', seconds=120, stop=False):
    """before: PowerShell that runs first. meanwhile: runs every half second until the test has finished. after: runs last.

    All can use $d (the directory) and $text (the result so far), and can add messages to $problems.
    stop: at the end, the job writes the file "stop" into the directory, and removes the directory only if it is
    confirmed that all its processes have ended. So run.sh has to end soon after this file exists.
    """
    s = "$ErrorActionPreference='Stop'\n$problems=@()\n$text=''\n"
    s += "$d=Join-Path $env:TEMP ('pif-test-'+[Guid]::NewGuid().ToString('N'))\n$null=New-Item -ItemType Directory $d\ntry {\n"
    for path in [pathlib.Path(directory) / n for n in files] + [LIBRARY / 'runner.sh']:
        data = base64.b64encode(path.read_bytes().replace(b'\r\n', b'\n')).decode()
        s += f"[IO.File]::WriteAllBytes(\"$d\\{path.name}\",[Convert]::FromBase64String('{data}'))\n"
    body = r'''
$u='/dev/fs/'+$d.Substring(0,1).ToUpper()+$d.Substring(2).Replace('\','/')
$w=[Diagnostics.Stopwatch]::StartNew()
TRYStart-Process "$env:SystemRoot\psxrun.exe" "-u /bin/ksh `"$u/run.sh`" `"$u/work`"FIRST
$r="$d\work\result.txt"
while ($w.Elapsed.TotalSeconds -lt SECONDS) { Start-Sleep -Milliseconds 500SAMPLE
  if (Test-Path $r) { $f=New-Object IO.FileStream($r,'Open','Read','ReadWrite,Delete'); $sr=New-Object IO.StreamReader($f); $text=$sr.ReadToEnd(); $sr.Close(); if ($text -match '(?m)^finished failures=\d+\s*$') { break } }
MEANWHILE }
END"seconds=$([int]$w.Elapsed.TotalSeconds)"; $text.Replace($d,'WORK').Replace($u,'WORK')
if ($text -notmatch '(?m)^finished failures=0\s*\z') { $problems+='the test did not finish with failures=0' }
AFTER
} catch { $problems+="$_" }
finally { # after a failure, programs of the test can still run in the directory until their own time limits end them
  $c=[Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Milliseconds 700STOP
  while (REMOVE) {
    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $d) -or $c.Elapsed.TotalSeconds -gt CLEANUP) { break }; Start-Sleep -Seconds 1
  }
  "removed=$(-not (Test-Path -LiteralPath $d)) after $([int]$c.Elapsed.TotalSeconds) s"; if (Test-Path -LiteralPath $d) { $problems+=LEFT }
}
$problems | % { "PROBLEM $_" }
if ($problems) { 'JOB FAILED'; exit 1 }
'JOB PASSED'
'''
    for name, text, otherwise in (('TRY', '$tried=$true; try { $p=', ''), ('FIRST', '" -PassThru } catch { $tried=$false; throw }; $first=$p.Id; Get-Mine', '"'),
                                  ('SAMPLE', '; Get-Mine', ''), ('END', END, ''), ('STOP', STOP, ''), ('REMOVE', '$ended', '$true'),
                                  ('LEFT', 'if ($ended) { "could not remove $d" } else { "$d was not removed, and has the file stop in it" }',
                                   '"could not remove $d"')):
        body = body.replace(name, text if stop else otherwise, 1)
    body = body.replace('SECONDS', str(seconds)).replace('CLEANUP', str(CLEANUP)).replace('MEANWHILE', meanwhile).replace('AFTER', after)
    pathlib.Path(output).write_text(s + (WATCH if stop else '') + before + body, encoding='utf-8')
