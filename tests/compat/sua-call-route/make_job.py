"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. While run.sh repeats one call after the other, the script counts from
outside SUA how often the server runs, and compares the result with expected-routes.txt.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

job.write(sys.argv[1], here, ('callroute.c', 'run.sh', 'expected.txt', 'expected-routes.txt'),
          before=(here / 'observe.ps1').read_text(encoding='utf-8') + r'''
$expected=[IO.File]::ReadAllLines("$d\expected-routes.txt"); $calls=5000
$bad=@(Test-Expected $expected); if ($bad) { throw ($bad -join '; ') }
$names=@($expected | % { $_.Split(' ')[0] })
$bad=@(Test-Names $names (Get-Names ([IO.File]::ReadAllLines("$d\expected.txt"))) 'expected-routes.txt'); if ($bad) { throw ($bad -join '; ') }
$server=Get-Server; $seen=@{}
$a=Get-Switches $server; Start-Sleep -Seconds 2; "IDLE runs of server threads in 2 seconds: $(Get-Growth $a (Get-Switches $server))"
''', meanwhile=r'''
  foreach ($m in 'amd64','x86') {
    if (-not $seen[$m] -and $text -match "READY steps-$m\s") {
      $seen[$m]=$true; "=== routes of $m, runs of server threads during $calls calls"
      $growth=@(Watch-Steps "$d\work\steps-$m" $server $expected.Count)
      for ($i=0; $i -lt $growth.Count; $i++) { "ROUTE $($names[$i]) $(Get-Route $growth[$i] $calls) $($growth[$i])" }
      $bad=@(Test-Routes $growth $expected $calls); if ($bad) { $bad | % { $problems+="${m}: $_" } } else { "pass routes of $m" }
    }
  }
''', after=r'''
foreach ($m in 'amd64','x86') {
  if (-not $seen[$m]) { $problems+="${m}: not observed"; continue }
  $bad=@(Test-Names (Get-Names ([IO.File]::ReadAllLines("$d\work\steps-$m.out"))) $names "$m program"); if ($bad) { $problems+=$bad } else { "pass names of $m" }
}
if ((Get-Server) -ne $server) { $problems+='the server has changed' }
''', seconds=180)
