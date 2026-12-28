#!/bin/ksh
# Checks that run_abi_probe.sh notices missing or wrong evidence. Each case
# damages one thing in a private copy of this directory. The run must then
# report the given failure.
#
# usage: /bin/ksh check_runner.sh WORK_DIRECTORY
#
# WORK_DIRECTORY must not exist yet and must be on NTFS. The run is over when
# the last line of its result.txt starts with "finished".

PATH=/bin:/usr/bin
export PATH
here=$(cd "$(dirname "$0")" && pwd) || exit 1
mkdir "$1" || exit 1
cd "$1" || exit 1
work=$(pwd)
exec > result.txt 2>&1

copy() # case
{
    mkdir "$1" "$1/expected"
    cp "$here"/*.c "$here"/*.h "$here"/*.cpp "$here/run_abi_probe.sh" "$1"
    cp "$here"/expected/sua-* "$1/expected"
}

damage() # case, file, sed expression
{
    copy "$1"
    sed "$3" "$here/$2" > "$1/$2"
    cmp "$here/$2" "$1/$2" > /dev/null && echo "FAIL $1: nothing was changed" && failures=$((failures + 1))
}

failures=0
damage extra-record abi_probe.c 's/^    return 0;/    puts("macro.EXTRA=1"); return 0;/'
damage no-dumpbin run_abi_probe.sh 's/dumpbin\.exe/absent_dumpbin.exe/'
damage empty-listing run_abi_probe.sh 's/dumpbin\.exe \/disasm/: \/disasm/'
damage wrong-macro expected/sua-6.2-amd64.txt 's/^macro\.lp64=1/macro.lp64=not defined/'
copy other-error
cat > other-error/long_overload.cpp <<'END'
int which(long) { return 1; }
#ifdef _M_AMD64
int broken = ;
#endif
END
copy other-error-behind-control
cat > other-error-behind-control/long_overload.cpp <<'END'
int which(long) { return 1; }
#ifndef ONE_OVERLOAD
#ifdef _M_AMD64
int broken = ;
#else
int which(long long) { return 2; }
#endif
#endif
END

for case in extra-record no-dumpbin empty-listing wrong-macro other-error other-error-behind-control; do
    /bin/ksh "$case/run_abi_probe.sh" "$work/$case/work" &
done
wait

expect() # case, text of the failure
{
    log="$1/work/result.txt"
    if tail -1 "$log" | grep '^finished failures=[1-9]' > /dev/null && grep "^FAIL $2" "$log" > /dev/null; then
        echo "pass $1: $(tail -1 "$log")"
    else
        echo "FAIL $1: expected '$2'"
        cat "$log"
        failures=$((failures + 1))
    fi
}
expect extra-record 'x86: records differ'
expect extra-record 'amd64-c89: records differ'
expect no-dumpbin 'x86.exe: machine and subsystem'
expect no-dumpbin 'calls-amd64: '
expect empty-listing 'calls-x86: no listing'
expect empty-listing 'calls-amd64: no listing'
expect wrong-macro 'amd64-c89: records differ'
expect other-error 'amd64 C++: the control'
expect other-error-behind-control 'amd64 C++: expected only error C2084'

echo "finished failures=$failures"
[ $failures -eq 0 ]
