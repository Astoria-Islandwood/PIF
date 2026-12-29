"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. While run.sh keeps processes for inspection, the script looks at
them from outside SUA and compares what it sees with expected-outside.txt.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

job.write(sys.argv[1], here, ('forkstate.c', 'run.sh', 'expected.txt', 'expected-outside.txt'),
          before=(here / 'observe.ps1').read_text(encoding='utf-8') + r'''
$expected=[IO.File]::ReadAllLines("$d\expected-outside.txt")
if ($expected.Count -ne 17) { throw 'expected-outside.txt is incomplete' }
$ports=[Native]::Directory('\PSXSS'); "PORTS \PSXSS: $ports"; Test-Ports $ports | % { $problems+=$_ }
"ntdll.dll has NtSecureConnectPort: $([Native]::HasNative('NtSecureConnectPort'))"
$server=Get-Server; $seen=@{}
$idle=@(1..10 | % { Get-Sample $server @(); Start-Sleep -Milliseconds 100 }); Test-Samples $idle | % { $problems+="idle: $_" }
"SERVER-THREADS idle $(Get-Range ($idle | % { $_.Threads }))"
''', meanwhile=r'''
  foreach ($m in 'amd64','x86') {
    if (-not $seen[$m] -and $text -match "(?s)READY hold-$m\s.*?HOLD waiters 40 ") {
      $seen[$m]=$true
      try {
        $view=Watch-Hold "hold-$m" $server; "=== outside view of $m"; $view.Lines
        "SERVER-THREADS with-40-blocked-calls $(Get-Range ($view.Samples | % { $_.Threads })) in $($view.Samples.Count) samples"
        $bad=@(Test-View $view $expected)
        if ($bad) { $bad | % { $problems+="hold-${m}: $_" } } else { "pass outside view of $m" }
      } finally { [IO.File]::WriteAllText("$d\work\run-$m\go",'') }
    }
  }
''', after=r'''
foreach ($m in 'amd64','x86') { if (-not $seen[$m]) { $problems+="hold-${m}: not observed" } }
''', seconds=120)
