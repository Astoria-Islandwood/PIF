"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. It builds a program for SUA, starts it from Windows in several ways, and
compares what it sees from outside with expected-outside.txt.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

LINES = len((here / 'expected-outside.txt').read_text(encoding='utf-8').splitlines())
job.write(sys.argv[1], here, ('launched.c', 'run.sh', 'expected.txt', 'expected-outside.txt'),
          before=(here / 'observe.ps1').read_text(encoding='utf-8') + r'''
$expected=[IO.File]::ReadAllLines("$d\expected-outside.txt"); $server=Get-Server; $seen=$false
$bad=@(Test-Wait); if ($bad) { $bad | % { $problems+="self-test of the wait: $_" } } else { 'pass self-test: failed wait is noticed' }
''', meanwhile=r'''
  if (-not $seen -and $text -match 'READY to be launched') {
    $seen=$true
    try {
      foreach ($m in 'amd64','x86') {
        $o="$d\work\from-$m"; $p="$o\launched-$m"; $unix="$u/work/from-$m"; $rest='"two words" last'
        "=== outside view of $m"; $lines=@()
        $lines+=@(Watch-Launch 'CreateProcess, exit(7)' $p "`"$p`" $unix one exit $rest" $o $p 'one'); $lines
        $two=@(Watch-Launch 'CreateProcess, SIGTERM' $p "`"$p`" $unix two signal $rest" $o $p 'two'); $two; $lines+=$two
        $three=@(Watch-Launch 'psxrun, exit(7)' "$env:SystemRoot\psxrun.exe" "psxrun.exe -u $unix/launched-$m $unix three exit $rest" $o $p 'three'); $three; $lines+=$three
        $bad=@(Test-Lines $lines $expected LINES); if ($bad) { $bad | % { $problems+="${m}: $_" } } else { "pass outside view of $m" }
      }
    } catch { $problems+="$_" } finally { [IO.File]::WriteAllText("$d\work\seen",'') }
  }
'''.replace('LINES', str(LINES)), after=r'''
if (-not $seen) { $problems+='nothing was launched' }
$now=Get-Server; if ($now.Id -ne $server.Id -or $now.Created -ne $server.Created) { $problems+='the server has changed' }
''', seconds=200)
