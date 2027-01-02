"""usage: make_job.py OUTPUT.ps1 controls|full

Writes one PowerShell 3.0 script for the reference VM. "controls" is the first step: one build and only the five controls.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

if len(sys.argv) != 3 or sys.argv[2] not in ('controls', 'full'):
    sys.exit(__doc__)
output, step = sys.argv[1:]
job.write(output, here, ('ehstate.cpp', 'run.sh', 'expected.txt'), stop=True, seconds=300 if step == 'full' else 120,
          before='$begin=Get-Date\n' + ("[IO.File]::WriteAllText(\"$d\\all-cases\",'')\n" if step == 'full' else ''),
          after=r"""
$entries=@(Get-EventLog -List | % { $log=$_.Log; try { Get-EventLog -LogName $log -After $begin -ErrorAction Stop } catch {} } | Group-Object Source,EventID)
"event log: $(($entries | % { "$($_.Count) of $($_.Name)" }) -join '; ')"
""")
