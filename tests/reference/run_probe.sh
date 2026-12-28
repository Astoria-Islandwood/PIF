#!/bin/ksh
# Builds posix_probe.c for x86 and amd64 on the SUA reference system, compares
# each run with expected/, and tests the probe's own safety.
#
# usage: /bin/ksh run_probe.sh WORK_DIRECTORY
#
# WORK_DIRECTORY must not exist yet and must be on NTFS. Everything is written
# there. When the last line of its result.txt starts with "finished", the run is
# over. "finished failures=0" is the only passing result.
#
# The script sets its own PATH, so it also works in a non-login shell. Set VC to
# use a Visual Studio 2012 directory other than the default.

PATH=/bin:/usr/bin
export PATH
VC=${VC:-"/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"}

if [ $# -ne 1 ]; then
    echo "usage: run_probe.sh WORK_DIRECTORY" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd) || exit 1
mkdir "$1" || exit 1
cd "$1" || exit 1
exec > result.txt 2>&1

failures=0
check() # name, actual, wanted
{
    if [ "$2" = "$3" ]; then
        echo "pass $1"
    else
        echo "FAIL $1: got '$2', wanted '$3'"
        failures=$((failures + 1))
    fi
}

compare() # name, output file, machine
{
    # cmp names the first line that differs. SUA has no diff.
    check "$1" "$(cmp "$2" "$3.expected" 2>&1)" ""
}

test_machine() # machine, compiler directory
{
    export PATH="$2:$VC/VC/bin:$VC/Common7/IDE:/bin:/usr/bin"
    export C89_COMPILER="$2/cl.exe"
    probe="$PWD/probe_$1"
    tr -d '\r' < "$here/expected/win8-sua-6.2-$1.txt" > "$1.expected"

    cc -m "$1" -o "probe_$1" posix_probe.c
    status=$?
    check "$1 build" $status 0
    if [ $status -ne 0 ] || [ ! -f "probe_$1" ]; then
        return
    fi

    "$probe" > "$1.txt"
    check "$1 exit" $? 0
    compare "$1 records" "$1.txt" "$1"

    # Files that already exist, and a second probe in the same directory, must
    # neither be touched nor change the result. The pif_probe names are those of
    # the first probe, which deleted them.
    mkdir "shared_$1"
    cd "shared_$1"
    for name in missing pif_probe.missing pif_probe.tmp probe.tmp; do
        echo keep > $name
    done
    "$probe" > "../$1.first" &
    first=$!
    "$probe" > "../$1.second"
    check "$1 concurrent exit 2" $? 0
    wait $first
    check "$1 concurrent exit 1" $? 0
    check "$1 existing files" "$(cat * 2>&1 | tr '\n' ' ')" "keep keep keep keep "
    check "$1 leftovers" "$(ls | tr '\n' ' ')" "missing pif_probe.missing pif_probe.tmp probe.tmp "
    cd ..
    compare "$1 concurrent records 1" "$1.first" "$1"
    compare "$1 concurrent records 2" "$1.second" "$1"

    # Injected faults must end the probe by itself: 1 = observation skipped,
    # 2 = ended by the watchdog.
    mkdir "faults_$1"
    cd "faults_$1"
    for fault in pipe-write-fails:1 pipe-write-zero:1 pipe-close-writer-fails:1 \
                 pipe-close-reader-fails:1 stall:2; do
        PIF_PROBE_FAULT=${fault%:*} "$probe" > "../$1.${fault%:*}.txt"
        check "$1 fault ${fault%:*}" $? "${fault#*:}"
    done
    check "$1 fault leftovers" "$(ls | tr '\n' ' ')" ""
    cd ..
}

unset PIF_PROBE_FAULT PIF_PROBE_NEVER_SET
PIF_PROBE=expected
export PIF_PROBE
tr -d '\r' < "$here/posix_probe.c" > posix_probe.c

test_machine x86 "$VC/VC/bin"
test_machine amd64 "$VC/VC/bin/x86_amd64"

echo "finished failures=$failures"
[ $failures -eq 0 ]
