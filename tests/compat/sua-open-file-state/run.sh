#!/bin/ksh
# usage: run.sh WORK   (WORK must not exist yet; use an NTFS directory; runner.sh must be next to this script)
PATH=/bin:/usr/bin; export PATH # psxrun.exe starts the shell without a path
here=$(cd "$(dirname "$0")" && pwd) || exit 1
PROGRAM=filestate
OBSERVATIONS=43
. "$here/runner.sh" || exit 1

# A failing call inside the probe must change exactly the observations that depend on it.
fault() # name, macro, sed script that turns expected.txt into the record with the fault
{
    sed "$3" expected.txt > $1.expected
    cmp -s expected.txt $1.expected && fail "self-test: $1 changes nothing"
    build $1 amd64 -D$2 -DCALLS=1000 || { fail "self-test: $1 did not build"; return; }
    run $1
    must_reject "observations differ" $1 64 expected.txt
    if check $1 64 $1.expected; then echo "pass self-test: $1"; else fail "self-test: $1"; fi
}

start "$1"
build_and_check_both
test_the_checks
fault getfl-fails FAULT_GETFL 's/^\(OBS APPEND flag-in-[a-z-]*\) .*/\1 error:9/'
fault access-fails FAULT_ACCESS 's/^\(OBS REMOVED file-name\) .*/\1 error:20/'
finish
