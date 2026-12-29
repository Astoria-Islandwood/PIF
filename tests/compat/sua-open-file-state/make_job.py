"""usage: make_job.py OUTPUT.ps1

Writes one PowerShell 3.0 script for the reference VM. It also shows the read-only system facts that the result depends on.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent / 'lib'))
import job

job.write(sys.argv[1], here, ('filestate.c', 'run.sh', 'expected.txt'), before=r'''
$k='HKLM:\SYSTEM\CurrentControlSet'
"SYSTEM NtfsDisableLastAccessUpdate $((Get-ItemProperty "$k\Control\FileSystem").NtfsDisableLastAccessUpdate)"
$x=Get-WmiObject Win32_SystemDriver -Filter "Name='psxdrv'"; "SYSTEM psxdrv state $($x.State) start $($x.StartMode)"
''')
