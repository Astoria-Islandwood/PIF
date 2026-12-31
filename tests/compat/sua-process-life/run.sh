#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=lifestate
OBSERVATIONS=66
. "$here/runner.sh" || exit 1

start "$1"
build_and_check_both
test_the_checks

# Processes for the observer in make_job.py. It creates the files named "go-N", "seen-N" and "end-0".
for machine in amd64 x86; do
    cp $machine send-$machine && cp $machine image-$machine && cp $machine after-$machine &&
        mkdir watch-$machine look-$machine || give_up "cannot prepare $machine"
    echo "READY watch-$machine"
    (cd watch-$machine && ../send-$machine deliver > ../watch-$machine.out) || { fail "watch-$machine"; cat watch-$machine.out; }
    echo "READY look-$machine"
    (cd look-$machine && ../image-$machine image ../after-$machine > ../look-$machine.out) || { fail "look-$machine"; cat look-$machine.out; }
done
finish
