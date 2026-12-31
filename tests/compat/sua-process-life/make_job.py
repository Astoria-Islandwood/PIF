"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. While run.sh sends signals and replaces and ends processes, the script
looks at them from outside SUA and compares what it sees with expected-outside.txt.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

job.write(sys.argv[1], here, ('lifestate.c', 'run.sh', 'expected.txt', 'expected-outside.txt'),
          before=(here / 'observe.ps1').read_text(encoding='utf-8') + r'''
$expected=[IO.File]::ReadAllLines("$d\expected-outside.txt"); $server=Get-Server; $seen=@{}; $lines=@{}
$identity=@(Test-Identity $d); $identity; if ($identity.Count -ne 6 -or $identity -notmatch '^pass ') { throw 'the check of process identity does not work' }
''', meanwhile=r'''
  foreach ($m in 'amd64','x86') {
    if (-not $seen["watch-$m"] -and $text -match "READY watch-$m\s") {
      $seen["watch-$m"]=$true; $view=@(Watch-Deliver "$d\work\watch-$m" "$d\work\send-$m"); $lines[$m]=@($view | % { $_.Line }); $view | % { "COUNT ${m} $($_.Detail)" }
    }
    if (-not $seen["look-$m"] -and $text -match "READY look-$m\s") {
      $seen["look-$m"]=$true; $lines[$m]+=@(Watch-Image "$d\work\look-$m" "$d\work\image-$m" "$d\work\after-$m" $server)
    }
  }
''', after=r'''
foreach ($m in 'amd64','x86') {
  if (-not $seen["look-$m"]) { $problems+="${m}: not observed"; continue }
  foreach ($o in 'watch','look') { $lines[$m]+=@([IO.File]::ReadAllLines("$d\work\$o-$m.out") | ? { $_ -cmatch '^OBS ' }) }; "=== outside view of $m"; $lines[$m]
  $bad=@(Test-Lines $lines[$m] $expected); if ($bad) { $bad | % { $problems+="${m}: $_" } } else { "pass outside view of $m" }
}
$now=Get-Server; if ($now.Id -ne $server.Id -or $now.Created -ne $server.Created) { $problems+='the server has changed' }
''', seconds=240)
