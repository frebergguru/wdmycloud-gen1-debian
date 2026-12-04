#!/bin/bash
# SPDX-License-Identifier: MIT
# check-stripped.sh: refuse a release that ships symbols or debug info (adapted from Wolf Run Pinball's checker).
# Reads the finished files and fails if any ELF still has:
#   executables and shared objects (ET_EXEC, ET_DYN): a .symtab section, or any .debug_* / .zdebug_* section
#   kernel modules (ET_REL, .ko): any .debug_* / .zdebug_* section. A module keeps its .symtab: the kernel's
#     module loader resolves the module's relocations through it, so a module without .symtab cannot load.
#     This is what INSTALL_MOD_STRIP=1 (strip --strip-debug) produces.
# Directories are walked; .tar* archives are unpacked in memory and every file inside is checked the same way.
# Usage: tools/check-stripped.sh <file|dir|archive>...   exit 1 on any failure
set -euo pipefail
[ "$#" -gt 0 ] || { echo "usage: $0 <file|dir|archive>..." >&2; exit 2; }
exec python3 -I - "$@" <<'PY'
import io, os, struct, sys, tarfile

def elf_problems(b):
    cls, data = b[4], b[5]
    e = '<' if data == 1 else '>'
    etype, = struct.unpack_from(e + 'H', b, 0x10)
    if cls == 2:
        shoff, = struct.unpack_from(e + 'Q', b, 0x28)
        shentsize, shnum, shstrndx = struct.unpack_from(e + 'HHH', b, 0x3A)
    else:
        shoff, = struct.unpack_from(e + 'I', b, 0x20)
        shentsize, shnum, shstrndx = struct.unpack_from(e + 'HHH', b, 0x2E)
    if shoff == 0 or shnum == 0:
        return []
    def sh(i):
        o = shoff + i * shentsize
        name, = struct.unpack_from(e + 'I', b, o)
        off, size = struct.unpack_from(e + ('QQ' if cls == 2 else 'II'), b, o + (0x18 if cls == 2 else 0x10))
        return name, off, size
    _, stroff, strsize = sh(shstrndx)
    strtab = b[stroff:stroff + strsize]
    bad = []
    for i in range(shnum):
        n, _, _ = sh(i)
        name = strtab[n:strtab.index(b'\0', n)].decode('latin-1')
        if name.startswith(('.debug', '.zdebug')) or (name == '.symtab' and etype != 1):
            bad.append(name)
    return bad

checked = failed = 0
def check(label, b):
    global checked, failed
    if len(b) < 64 or b[:4] != b'\x7fELF':
        return
    checked += 1
    try:
        bad = elf_problems(b)
    except Exception as ex:
        bad = ['unparseable ELF (%s)' % ex]
    if bad:
        failed += 1
        if True:
            print('NOT STRIPPED  %s: %s' % (label, ', '.join(sorted(set(bad)))))

def walk(path):
    if os.path.islink(path):
        return
    if os.path.isdir(path):
        for root, dirs, files in os.walk(path):
            for f in files:
                p = os.path.join(root, f)
                if not os.path.islink(p) and os.path.isfile(p):
                    walk(p)
        return
    if os.path.basename(path).endswith(('.tar', '.tar.gz', '.tgz', '.tar.xz', '.tar.bz2')) and tarfile.is_tarfile(path):
        with tarfile.open(path) as t:
            for m in t:
                if m.isfile():
                    check(path + ':' + m.name, t.extractfile(m).read())
        return
    with open(path, 'rb') as fh:
        head = fh.read(4)
        if head == b'\x7fELF':
            check(path, head + fh.read())

for a in sys.argv[1:]:
    walk(a)
print('check-stripped: %d ELF files checked, %d not stripped' % (checked, failed))
sys.exit(1 if failed or not checked else 0)
PY
