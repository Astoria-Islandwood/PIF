"""usage: audit.py RESULT.txt [--self-test]

Compares the output of the stat probe with the observed behaviour of the Windows 8 SUA x64 client. Every expected
case is listed here, so a missing case is an error too. The exit status is 1 if anything differs.
With --self-test, the good result is damaged in several ways, and every damaged copy must be rejected.
"""
import pathlib
import re
import sys
from collections import Counter

G = 2**32
CALLS = ('stat', 'lstat', 'fstat')
FILLS = ('00', 'ff', 'a5', '5a')
BUILDS = {'static': ['__fstat', '__lstat', '__stat', 'psxdll.dll'],
          'shared': ['fstat', 'lstat', 'psxdll.dll', 'psxlibc.dll', 'stat']}

# Name, offset and width, in the order in which the client writes them.
FIELDS = [('mode', 0, 4), ('ino', 8, 8), ('nlink', 24, 4), ('uid', 28, 4), ('gid', 32, 4), ('size', 40, 8),
          ('atime', 48, 4), ('mtime', 52, 4), ('ctime', 56, 4), ('blksize', 64, 8), ('blocks', 72, 8),
          ('attrs', 80, 4), ('info', 84, 4), ('dev', 16, 4), ('rdev', 20, 4)]
HEX = {'mode', 'ino', 'dev', 'rdev', 'attrs', 'info'}
WRITTEN = ' 0-3 8-35 40-59 64-87'

SIZES = {'data': (0, 1, 511, 512, 513, 2097151),
         'sparse': (G-513, G-512, G-511, G-510, G-1, G, G+1, G+2, 2*G-512, 2*G-511, 2**40),
         'full': (G-512, G-511)}
SECONDS = (-G+1, -1, 0, 1, 2**31-1, 2**31, G-1, G, G+1)
FIXTURES = [f'z{kind}_{n}' for kind, sizes in SIZES.items() for n in sizes]
FIXTURES += [f'ztime_{SECONDS[i]}_{SECONDS[(i+1) % 9]}_{SECONDS[(i+2) % 9]}' for i in range(9)]
OBJECTS = ['f21', 's21', 'f300', 'sub', 'link', 'dangling', 'loop', '/dev/null',
           '/dev/fs/C/Windows/notepad.exe'] + FIXTURES
LIMITS = [4*i for i in range(23)] + [96, 128, 160, 200, 224, 228, 231, 232]


def historical_blocks(length):
    """SUA's st_blocks: a 32-bit calculation on the length. It is not the space in use."""
    return ((length % G + 511) % G) // 512


def historical_seconds(native):
    """SUA's st_atime, st_mtime and st_ctime: 32 bits, wrapped from 2038, zero outside 1970 to 2106."""
    if not 0 <= native < G:
        return 0
    return native - G if native >= 2**31 else native


def expected_errors():
    """(call, object) -> errno, or 0 for success."""
    e = {}
    for name in OBJECTS:
        error = {'dangling': 2, 'loop': 62}.get(name, 0)
        e['stat', name], e['lstat', name] = error, 0
        if not error:
            e['fstat', name] = 0
    for call in ('stat', 'lstat'):
        e.update({(call, 'missing'): 2, (call, 'file/below'): 20, (call, 'null path'): 14,
                  (call, 'empty path'): 2, (call, 'long path'): 38})
    e['fstat', 'descriptor -1'] = e['fstat', 'descriptor 200'] = 9
    return e


def ranges(offsets):
    """Formats offsets as the probe does."""
    text, start, last = '', None, None
    for at in sorted(offsets):
        if start is None or at != last + 1:
            text += f' {start}-{last}' if start is not None else ''
            start = at
        last = at
    return text + f' {start}-{last}' if start is not None else ' none'


def offsets(text):
    return {at for a, b in re.findall(r' (-?\d+)-(-?\d+)', text) for at in range(int(a), int(b) + 1)}


def fields(text):
    return dict(re.findall(r' (\w+) (-?[0-9a-f]+)', text))


def image(values):
    """Offset -> byte for everything the client writes, rebuilt from the printed values."""
    out = {}
    for name, offset, width in FIELDS:
        number = int(values[name], 16 if name in HEX else 10) % (1 << 8*width)
        out.update({offset + i: b for i, b in enumerate(number.to_bytes(width, 'little'))})
    return out


def exact_mask(text, bytes_, fill, limit=None):
    """A written byte looks unchanged only if it equals the fill. Nothing else may change.
    With a limit, the client stops at the first field that does not fit."""
    written = set()
    for _, offset, width in FIELDS:
        if limit is not None and offset + width > limit:
            break
        written |= set(range(offset, offset + width))
    return text == ranges(at for at in written if bytes_[at] != int(fill, 16))


class Audit:
    def __init__(self, text):
        self.text, self.count, self.errors, self.values = text, Counter(), [], {}
        self.native = self.read_native()
        for build in BUILDS:
            self.cases(build)
            self.pages(build)
        self.whole()

    def check(self, kind, good, detail=''):
        self.count[kind] += 1
        if not good:
            self.errors.append(f'{kind}: {detail}')

    def section(self, kind, build):
        m = re.search(rf'^=== {kind} {build}\n(.*?)^EXIT (\d+)', self.text, re.M | re.S)
        self.check('sections complete', bool(m and m[2] == '0' and 'PROGRAM finished' in m[1]), (kind, build))
        return m[1] if m else ''

    def read_native(self):
        found = {}
        for when, name, *numbers in re.findall(
                r'^NATIVE (\w+) (\S+) length (\d+) allocated (\d+) atime (-?\d+) mtime (-?\d+) ctime (-?\d+) sparse (\d)',
                self.text, re.M):
            found[when, name] = tuple(map(int, numbers))
        for when in ('before', 'after'):
            self.check('native file list', {n for w, n in found if w == when} == set(FIXTURES), when)
        for name in FIXTURES:
            before = found.get(('before', name))
            self.check('native values unchanged', before and before == found.get(('after', name)), name)
            if before:
                wanted = tuple(map(int, name.split('_')[1:]))
                self.check('native values as set', before[2:5] == wanted if name.startswith('ztime')
                           else before[0] == wanted[0], (name, before))
        return found

    def cases(self, build):
        text, got, expected, values = self.section('CASES', build), {}, expected_errors(), {}
        self.check('structure size', 'PROGRAM sizeof long 8 struct stat 232' in text, build)
        rows = re.findall(r'^CASE (\w+)\|(.*?)\|(..)\| result (-?\d+) errno (\d+) changed((?: none|(?: -?\d+--?\d+)+))(.*)$',
                          text, re.M)
        for call, name, fill, result, error, mask, printed in rows:
            got[call, name, fill] = int(result), int(error), mask, printed
        wanted = {(call, name, fill) for call, name in expected for fill in FILLS}
        self.check('case list', set(got) == wanted and len(rows) == len(got), (build, sorted(wanted ^ set(got))[:3]))
        for (call, name), error in expected.items():
            group = {fill: got[call, name, fill] for fill in FILLS if (call, name, fill) in got}
            for fill, (result, number, mask, printed) in group.items():
                where = build, call, name, fill
                self.check('result and errno', (result, number) == ((-1, error) if error else (0, 0)), where)
                if result == 0:
                    self.check('changed bytes', exact_mask(mask, image(fields(printed)), fill), (where, mask))
                else:
                    self.check('changed bytes', mask == ' none', (where, mask))
            if error or len(group) != 4:
                continue
            written = set().union(*(offsets(row[2]) for row in group.values()))
            self.check('all 76 bytes written', ranges(written) == WRITTEN, (build, call, name))
            self.check('same values for every fill', len({row[3] for row in group.values()}) == 1, (build, call, name))
            values[call, name] = fields(group['a5'][3])
        for (call, name), row in values.items():
            if call != 'stat' and ('stat', name) in values and name != 'link' or (call, name) == ('fstat', 'link'):
                self.check('calls agree', row == values['stat', name], (build, call, name))
            native = self.native.get(('before', name))
            if native and name.startswith('ztime'):
                for i, field in enumerate(('atime', 'mtime', 'ctime')):
                    self.check('historical dates', int(row[field]) == historical_seconds(native[2 + i]),
                               (build, call, name, field, row[field]))
            elif native:
                self.check('sizes', int(row['size']) == native[0], (build, call, name))
                self.check('historical block counts', int(row['blocks']) == historical_blocks(native[0]),
                           (build, call, name, row['blocks']))
        nulls = re.findall(r'^NULLBUF (\w+) result (-?\d+) errno (\d+)', text, re.M)
        self.check('null destination', nulls == [(call, '-1', '14') for call in CALLS], (build, nulls))
        self.values[build] = values

    def pages(self, build):
        text, known = self.section('EDGE', build), self.values[build].get(('stat', 'f21'))
        p = re.search(r'before: read signal (-?\d+) write signal (-?\d+); after: read signal (-?\d+) write signal (-?\d+)', text)
        self.check('page is protected', p and (p[1], p[2], p[3], p[4]) == ('0', '0', '11', '11'), p and p[0])
        seen = Counter()
        for call, limit, fill, result, error, mask in re.findall(
                r'^EDGE (\w+)\|f21\|(\d+)\|(..)\| align8 \d result (-?\d+) errno (\d+) changed(.*)$', text, re.M):
            limit = int(limit)
            seen[call, limit, fill] += 1
            where = build, call, limit, fill
            self.check('page results', (result, error) == (('0', '0') if limit >= 88 else ('-1', '14')), where)
            self.check('page bytes', known and exact_mask(mask, image(known), fill, limit), (where, mask))
        self.check('page case list', seen == Counter((c, n, f) for c in CALLS for n in LIMITS for f in ('a5', '5a')), build)

    def whole(self):
        for build, wanted in BUILDS.items():
            found = re.findall(rf'^IMPORT {build} +(?:[0-9A-F]+ )?(\S+)', self.text, re.M)
            self.check('imports', sorted(x.lower() for x in found) == wanted, (build, found))
        self.check('both builds agree', self.values['static'] == self.values['shared'])
        self.check('error names', 'NAMES ENOENT 2 EBADF 9 EFAULT 14 ENOTDIR 20 ENAMETOOLONG 38 ELOOP 62 ' in self.text)
        self.check('test files removed', 'removed=True' in self.text)


def self_test(text):
    def sub(pattern, new, count=1):
        return re.sub(pattern, new, text, count=count, flags=re.M)
    damaged = {
        'whole case removed': sub(r'^CASE fstat\|f300\|.*\n', '', 0),
        'one fill removed': sub(r'^CASE stat\|f21\|a5\|.*\n', ''),
        'case repeated': sub(r'^(CASE stat\|f21\|a5\|.*\n)', r'\1\1'),
        'first fill fails': sub(r'^(CASE stat\|f21\|00\|) result 0 errno 0', r'\1 result -1 errno 5'),
        'wrong errno': sub(r'^(CASE stat\|missing\|ff\| result -1 errno) 2', r'\1 3'),
        'guard changed': sub(r'^(CASE lstat\|f21\|5a\| result 0 errno 0 changed)', r'\1 -8--5'),
        'reserved byte changed': sub(r'^(CASE stat\|f21\|a5\|.* 64-87)', r'\1 88-91'),
        'gap byte changed': sub(r'^(CASE stat\|f21\|ff\|.*changed 0)-3', r'\1-4'),
        'one written byte missing': sub(r'^(CASE stat\|f21\|a5\|.*) 8-35', r'\1 8-34'),
        'correct count at the boundary': sub(rf'^(CASE \w+\|zsparse_{G-511}\|.* blocks) 0', r'\1 8388608', 0),
        'correct date after 2038': sub(rf'^(CASE \w+\|ztime_{2**31}_.* atime) -{2**31}', rf'\1 {2**31}', 0),
        'native length differs': sub(rf'^(NATIVE after zsparse_{G-511} length) \d+', r'\1 1'),
        'null destination accepted': sub(r'^NULLBUF stat result -1', 'NULLBUF stat result 0'),
        'page verdict at 88': sub(r'^(EDGE stat\|f21\|88\|a5\| align8 1) result 0 errno 0', r'\1 result -1 errno 14'),
        'page mask at 84': sub(r'^(EDGE fstat\|f21\|84\|a5\|.*changed) 0-3', r'\1'),
        'page row removed': sub(r'^EDGE lstat\|f21\|40\|5a\|.*\n', ''),
        'page not protected': sub(r'after: read signal \d+', 'after: read signal 0'),
        'second build missing': text.replace('=== CASES shared', '=== X'),
        'wrong import': sub(r'^(IMPORT shared +)psxlibc.dll', r'\1other.dll'),
        'output cut short': text[:len(text)*2//3],
    }
    failures = 0
    for name, copy in damaged.items():
        rejected = copy != text and bool(Audit(copy).errors)
        failures += not rejected
        print('rejected    ' if rejected else 'NOT REJECTED', name)
    print(f'damaged copies={len(damaged)} not rejected={failures}')
    return failures


def main():
    text = pathlib.Path(sys.argv[1]).read_text(encoding='utf-8')
    audit = Audit(text)
    for kind, number in audit.count.items():
        print(f'{number:5} {kind}')
    print(f'checks={sum(audit.count.values())} failures={len(audit.errors)}')
    for error in audit.errors[:25]:
        print('  ', error)
    if '--self-test' in sys.argv:
        return bool(audit.errors) or bool(self_test(text))
    return bool(audit.errors)


if __name__ == '__main__':
    sys.exit(main())
