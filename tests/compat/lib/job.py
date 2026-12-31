"""Packs a compatibility test into one PowerShell 3.0 script for the reference VM.

The script unpacks the files into a new directory below %TEMP%, starts run.sh there, prints its result and removes the
directory, also after a failure. It ends with exit code 0 only if the last line of the result is "finished failures=0" and
$problems is empty.
"""
import base64
import pathlib

LIBRARY = pathlib.Path(__file__).parent
CLEANUP = 150  # seconds to try to remove the directory; longer than any program of the tests can wait


def write(output, directory, files, before='', meanwhile='', after='', seconds=120):
    """before: PowerShell that runs first. meanwhile: runs every half second until the test has finished. after: runs last.

    All can use $d (the directory) and $text (the result so far), and can add messages to $problems.
    """
    s = "$ErrorActionPreference='Stop'\n$problems=@()\n$text=''\n"
    s += "$d=Join-Path $env:TEMP ('pif-test-'+[Guid]::NewGuid().ToString('N'))\n$null=New-Item -ItemType Directory $d\ntry {\n"
    for path in [pathlib.Path(directory) / n for n in files] + [LIBRARY / 'runner.sh']:
        data = base64.b64encode(path.read_bytes().replace(b'\r\n', b'\n')).decode()
        s += f"[IO.File]::WriteAllBytes(\"$d\\{path.name}\",[Convert]::FromBase64String('{data}'))\n"
    s += before + r'''
$u='/dev/fs/'+$d.Substring(0,1).ToUpper()+$d.Substring(2).Replace('\','/')
$w=[Diagnostics.Stopwatch]::StartNew()
Start-Process "$env:SystemRoot\psxrun.exe" "-u /bin/ksh `"$u/run.sh`" `"$u/work`""
$r="$d\work\result.txt"
while ($w.Elapsed.TotalSeconds -lt SECONDS) { Start-Sleep -Milliseconds 500
  if (Test-Path $r) { $f=New-Object IO.FileStream($r,'Open','Read','ReadWrite,Delete'); $sr=New-Object IO.StreamReader($f); $text=$sr.ReadToEnd(); $sr.Close(); if ($text -match '(?m)^finished failures=\d+\s*$') { break } }
MEANWHILE }
"seconds=$([int]$w.Elapsed.TotalSeconds)"; $text.Replace($d,'WORK').Replace($u,'WORK')
if ($text -notmatch '(?m)^finished failures=0\s*\z') { $problems+='the test did not finish with failures=0' }
AFTER
} catch { $problems+="$_" }
finally { # after a failure, programs of the test can still run in the directory until their own time limits end them
  $c=[Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Milliseconds 700
  while ($true) {
    Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
    if (-not (Test-Path -LiteralPath $d) -or $c.Elapsed.TotalSeconds -gt CLEANUP) { break }; Start-Sleep -Seconds 1
  }
  "removed=$(-not (Test-Path -LiteralPath $d)) after $([int]$c.Elapsed.TotalSeconds) s"; if (Test-Path -LiteralPath $d) { $problems+="could not remove $d" }
}
$problems | % { "PROBLEM $_" }
if ($problems) { 'JOB FAILED'; exit 1 }
'JOB PASSED'
'''.replace('SECONDS', str(seconds)).replace('CLEANUP', str(CLEANUP)).replace('MEANWHILE', meanwhile).replace('AFTER', after)
    pathlib.Path(output).write_text(s, encoding='utf-8')
