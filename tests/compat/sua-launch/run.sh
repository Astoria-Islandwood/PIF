#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=launched
OBSERVATIONS=2
. "$here/runner.sh" || exit 1

start "$1"
build_and_check_both
test_the_checks

# The observer in make_job.py starts these programs from Windows and creates the file "seen" at the end.
for machine in amd64 x86; do
    mkdir from-$machine && cp $machine from-$machine/launched-$machine || give_up "cannot prepare $machine"
done
echo "READY to be launched"
i=0
while [ ! -f seen ]; do
    i=$((i + 1)); [ $i -gt 150 ] && give_up "the observer did not finish"
    sleep 1
done
finish
