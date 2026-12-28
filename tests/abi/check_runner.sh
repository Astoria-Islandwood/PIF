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
    cp "$here"/*.c "$here"/*.h "$here"/*.cpp "$here"/*.awk "$here/run_abi_probe.sh" "$1"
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
damage partial-listing run_abi_probe.sh 's/^\( *dumpbin\.exe \/disasm.*\) > /\1 | grep -E "^_?[a-z_]+:| ret" > /'
# x86 has no compiler version, x86-c89 a malformed one, amd64 has it twice, and
# amd64-c89 has the wrong one. c89 does not define "unix".
damage bad-versions abi_probe.c 's/^    PUT_MACRO(_MSC_VER);/{ int c89 = strcmp("unix", TEXT_OF(unix)) == 0; if (sizeof(void *) == 4) { if (c89) puts("macro._MSC_VER=invalid"); } else { puts(c89 ? "macro._MSC_VER=1699" : "macro._MSC_VER=1700"); if (!c89) puts("macro._MSC_VER=1700"); } }/'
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

for case in extra-record no-dumpbin empty-listing partial-listing bad-versions wrong-macro other-error other-error-behind-control; do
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
for case in empty-listing partial-listing; do
    expect $case 'calls-x86: incomplete listing'
    expect $case 'calls-amd64: incomplete listing'
done
for variant in x86 x86-c89 amd64 amd64-c89; do
    expect bad-versions "$variant: records differ"
done
expect wrong-macro 'amd64-c89: records differ'
expect other-error 'amd64 C++: the control'
expect other-error-behind-control 'amd64 C++: expected only error C2084'

# The listing check alone, on the genuine listings of the first case. They must
# pass, and fail when they are cut before any line, or when any line that is not
# blank is missing, from the first function to the last return.
check_listing() # target, prefix of C names, listing
{
    awk -v prefix="$2" -f "$here/check_listing.awk" "extra-record/work/calls-$1.symbols" "$3" > /dev/null
}
sweep() # target, prefix of C names
{
    listing="extra-record/work/calls-$1.txt"
    if check_listing "$1" "$2" "$listing"; then
        echo "pass complete listing $1"
    else
        echo "FAIL complete listing $1: was rejected"
        failures=$((failures + 1))
    fi
    sed 's/ xor .*/ xor/' "$listing" > cut.txt
    if check_listing "$1" "$2" cut.txt; then
        echo "FAIL $1: accepted instructions without operands"
        failures=$((failures + 1))
    fi
    line=$(grep -n "^$2call_fixed:" "$listing" | sed 's/:.*//')
    last=$(grep -n ' ret$' "$listing" | tail -1 | sed 's/:.*//')
    cuts=0
    removed=0
    while [ "$line" -le "$last" ]; do
        sed "$line,\$d" "$listing" > cut.txt
        if check_listing "$1" "$2" cut.txt; then
            echo "FAIL $1: accepted without lines $line to the end"
            failures=$((failures + 1))
        fi
        cuts=$((cuts + 1))
        if sed -n "${line}p" "$listing" | grep '[^ ]' > /dev/null; then
            sed "${line}d" "$listing" > cut.txt
            if check_listing "$1" "$2" cut.txt; then
                echo "FAIL $1: accepted without line $line"
                failures=$((failures + 1))
            fi
            removed=$((removed + 1))
        fi
        line=$((line + 1))
    done
    echo "checked $1: $cuts cuts and $removed removed lines"
    [ $cuts -gt 50 ] && [ $removed -gt 40 ] || { echo "FAIL $1: too few cases"; failures=$((failures + 1)); }
}
sweep x86 _
sweep amd64 ''

echo "finished failures=$failures"
[ $failures -eq 0 ]
