#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=forkstate
OBSERVATIONS=14
. "$here/runner.sh" || exit 1

start "$1"
build_and_check_both
test_the_checks

must_report() # fault, message: a waiting process that ends badly has to fail the probe
{
    mkdir "fault-$1" && : > "fault-$1/go" || give_up "cannot prepare fault-$1"
    if (cd "fault-$1" && ../amd64 hold "$1" > ../"fault-$1.out"); then
        fail "self-test: hold $1 succeeded"
    elif grep "^HOLD waiter 39 $2\$" "fault-$1.out" > /dev/null && [ $(grep -c '^HOLD waiter ' "fault-$1.out") -eq 1 ]; then
        echo "pass self-test: hold rejected, $2"
    else
        fail "self-test: hold $1 failed for another reason"; cat "fault-$1.out"
    fi
}
must_report exits "ended with status 1"
must_report dies "ended by signal 9"

# Processes for the observer in make_job.py. It creates the files named "go".
for machine in amd64 x86; do
    cp $machine hold-$machine && mkdir run-$machine || give_up "cannot prepare hold-$machine"
    echo "READY hold-$machine"
    (cd run-$machine && ../hold-$machine hold) || fail "hold-$machine"
done
finish
