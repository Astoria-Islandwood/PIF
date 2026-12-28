#!/bin/ksh
# usage: run.sh WORK FIXTURES
PATH=/bin:/usr/bin; export PATH
VC="/dev/fs/C/Program Files (x86)/Microsoft Visual Studio 11.0"
here=$(cd "$(dirname "$0")" && pwd) || exit 1
fixtures=$2
mkdir "$1" && cd "$1" || exit 1
exec > result.txt 2>&1
cp "$here"/stat2.c .
B="$VC/VC/bin/x86_amd64"; export PATH="$B:$VC/VC/bin:$VC/Common7/IDE:/bin:/usr/bin"; export C89_COMPILER="$B/cl.exe"
build() { # name, options...
    name=$1; shift
    echo "BUILD $name: cc $*"
    C89_ECHO=1 cc "$@" -o $name stat2.c > $name.log 2>&1; echo "BUILD $name status $?"
    tr -d '\r' < $name.log | egrep -i 'link.exe|error|unresolved'
    dumpbin.exe /headers $name < /dev/null | tr -d '\r' | egrep ' machine | subsystem \('
    dumpbin.exe /imports $name < /dev/null | tr -d '\r' | egrep -i '\.dll|stat$' | grep -v 'Dump of' | sed "s/^/IMPORT $name /"
}
build static -m amd64
build shared -m amd64 -B dll
W=$PWD; cd "$fixtures" || exit 1
"$W/static" names
printf 'twenty-one characters' > s21; ln -s f21 link; ln -s missing dangling; ln -s loop loop
list="f21 s21 f300 sub link dangling loop /dev/null /dev/fs/C/Windows/notepad.exe $(ls -d z*)"
echo "LIST $list"
for v in static shared; do echo "=== CASES $v"; "$W/$v" cases $list; echo "EXIT $?"; done
for v in static shared; do echo "=== EDGE $v"; "$W/$v" edge f21; echo "EXIT $?"; done
rm -f link dangling loop pages s21
echo "all-finished"
