#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=callroute
OBSERVATIONS=48
. "$here/runner.sh" || exit 1

start "$1"
build_and_check_both
test_the_checks

# The observer in make_job.py creates the files named "go-N".
for machine in amd64 x86; do
    mkdir steps-$machine || give_up "cannot prepare steps-$machine"
    echo "READY steps-$machine"
    (cd steps-$machine && ../$machine steps > ../steps-$machine.out; echo $? > ../steps-$machine.status)
    [ $machine = amd64 ] && bits=64 || bits=32
    check steps-$machine $bits expected.txt || fail "steps-$machine"
done
finish
