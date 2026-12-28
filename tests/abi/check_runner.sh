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
# pass. Damaged copies must fail.
check_listing() # target, prefix of C names, listing, listing without bytes
{
    awk -v prefix="$2" -f "$here/check_listing.awk" part=symbols "extra-record/work/calls-$1.symbols" \
        part=text "$4" part=bytes "$3" > /dev/null
}
reject() # target, prefix of C names, description, listing, listing without bytes
{
    if cmp -s "$4" "$listing" && cmp -s "$5" "$plain"; then
        echo "FAIL $1: nothing was changed: $3"
    elif check_listing "$1" "$2" "$4" "$5"; then
        echo "FAIL $1: accepted: $3"
    fi
}
sweep() # target, prefix of C names, as many spaces as an address and its colon have characters
{
    listing="extra-record/work/calls-$1.txt"
    plain="extra-record/work/calls-$1.nobytes"
    new="$1-damaged"
    # Leaves only the bytes of an instruction, in their column.
    only_bytes="s/^  [0-9A-F]*:\(\( [0-9A-F][0-9A-F]\)*\)  *[a-z].*/  $3\1/"
    if check_listing "$1" "$2" "$listing" "$plain"; then
        echo "pass complete listing $1"
    else
        echo "FAIL complete listing $1: was rejected"
    fi
    setup="/^$2call_[a-z]*:/,/ call /"

    # The two cases of the fourth review.
    sed "$setup{/ call /!{$only_bytes;};}" "$listing" > $new
    reject "$1" "$2" 'argument setup only as bytes' $new "$plain"
    sed 's/\( xor .*\),.*/\1/' "$listing" > $new
    reject "$1" "$2" 'second operand of xor missing' $new "$plain"
    sed 's/\( add .*\)h$/\1/' "$listing" > $new
    reject "$1" "$2" 'last letter of a number missing' $new "$plain"

    # The same damage in both listings, so that comparing them shows nothing.
    sed "$setup{/ call /!{$only_bytes;};}" "$listing" > $new
    sed "$setup{/^ /{/ call /!d;};}" "$plain" > $new.plain
    reject "$1" "$2" 'argument setup only as bytes in both' $new $new.plain
    for name in xor mov movsd; do
        sed "s/\( $name .*\),.*/\1/" "$listing" > $new
        sed "s/\( $name .*\),.*/\1/" "$plain" > $new.plain
        reject "$1" "$2" "second operand of $name missing in both" $new $new.plain
    done
    sed '/ ret$/d' "$listing" > $new
    sed '/ ret$/d' "$plain" > $new.plain
    reject "$1" "$2" 'returns missing in both' $new $new.plain
    : > $new.plain
    reject "$1" "$2" 'no listing without bytes' "$listing" $new.plain

    # Every line, from the first function to the last return: the listing ends
    # before it, it is missing, only its bytes are left, or its last operand is
    # missing. A kind that does not apply to the line is left out.
    line=$(grep -n "^$2call_fixed:" "$listing" | sed 's/:.*//')
    last=$(grep -n ' ret$' "$listing" | tail -1 | sed 's/:.*//')
    cuts=0
    removed=0
    bytes=0
    operands=0
    while [ "$line" -le "$last" ]; do
        text=$(sed -n "${line}p" "$listing")
        sed "$line,\$d" "$listing" > $new
        reject "$1" "$2" "cut before line $line" $new "$plain"
        cuts=$((cuts + 1))
        case $text in
        *[!\ ]*)
            sed "${line}d" "$listing" > $new
            reject "$1" "$2" "without line $line" $new "$plain"
            removed=$((removed + 1)) ;;
        esac
        case $text in
        \ *:*)
            sed "${line}{$only_bytes;}" "$listing" > $new
            reject "$1" "$2" "only the bytes of line $line" $new "$plain"
            bytes=$((bytes + 1)) ;;
        esac
        case $text in
        \ *:*,*)
            sed "${line}s/,[^,]*\$//" "$listing" > $new
            reject "$1" "$2" "line $line without its last operand" $new "$plain"
            operands=$((operands + 1)) ;;
        esac
        line=$((line + 1))
    done
    echo "checked $1: $cuts cuts, $removed removed lines, $bytes lines with only bytes, $operands missing operands"
    [ $cuts -gt 50 ] && [ $removed -gt 40 ] && [ $bytes -gt 30 ] && [ $operands -gt 20 ] || echo "FAIL $1: too few cases"
}
sweep x86 _ '         ' > sweep-x86.txt 2>&1 &
sweep amd64 '' '                 ' > sweep-amd64.txt 2>&1 &
wait
cat sweep-x86.txt sweep-amd64.txt
failures=$((failures + $(cat sweep-x86.txt sweep-amd64.txt | grep -c '^FAIL')))
for target in x86 amd64; do
    grep "^checked $target" sweep-$target.txt > /dev/null || { echo "FAIL sweep $target did not finish"; failures=$((failures + 1)); }
done

echo "finished failures=$failures"
[ $failures -eq 0 ]
