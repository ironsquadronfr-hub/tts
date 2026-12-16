#!/usr/bin/env python3
"""Checks the `do ... end` blocks that src/lib/scope-includes.ts puts around
every include of a compiled script (nested ones in their parent's block).

Each script must compile with luac (which also enforces the 200-local cap).
And no code may read, as a global, a name that an EARLIER include declares
as a file-level local: before the blocks existed, that read reached the
local; inside the blocks it silently reads a nil global instead.

Usage: check_include_scopes.py dist/StarWarsLegion.json
luac is taken from $LUAC, else the first of luac, luac5.4 on the PATH.

With $TTS_LUAC set to a Lua 5.2 luac (the CI sets luac5.2), every script of
the save is also compiled by it: TTS runs Lua 5.2 (MoonSharp), and luacheck
(std lua52) checks the names but not the syntax - `//`, `&` or `<const>` from
5.3 and 5.4 would pass the tests and break in TTS.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

SCOPE_OPEN = re.compile(r'^do -- scope: (\S+)$')
SCOPE_CLOSE = re.compile(r'^end -- scope: (\S+)$')
HEADER = re.compile(r'^(main|function) <')
INSTR = re.compile(r'^\s+(\d+)\s+\[(\d+)\]\s+(\S+)(.*)$')
ENV_NAME = re.compile(r'_ENV "([^"]+)"')
LOCALS = re.compile(r'^locals \((\d+)\)')


def find_luac():
    for name in [os.environ.get('LUAC'), 'luac', 'luac5.4']:
        if name and shutil.which(name):
            return shutil.which(name)
    sys.exit('check_include_scopes: no luac found (set $LUAC)')


def scripts(save):
    if save.get('LuaScript'):
        yield 'Global', save['LuaScript']
    stack = list(save.get('ObjectStates') or [])
    while stack:
        obj = stack.pop()
        if obj.get('LuaScript'):
            label = '%s %s' % (obj.get('Nickname') or obj.get('Name'), obj.get('GUID'))
            yield label, obj['LuaScript']
        stack.extend(obj.get('ContainedObjects') or [])
        stack.extend((obj.get('States') or {}).values())


def blocks_of(lines):
    """[(name, open_line, close_line)], 1-based, ordered by their opening.
    Blocks nest: a file that requires another holds the other's block."""
    out, stack = [], []
    for n, text in enumerate(lines, 1):
        m = SCOPE_OPEN.match(text)
        if m:
            stack.append(len(out))
            out.append([m.group(1), n, None])
            continue
        m = SCOPE_CLOSE.match(text)
        if m and stack and out[stack[-1]][0] == m.group(1):
            out[stack.pop()][2] = n
    return [tuple(b) for b in out if b[2] is not None]


def listing(luac, script, full=True):
    """The bytecode listing of script (full=False: only whether it compiles,
    without producing the listing)."""
    with tempfile.NamedTemporaryFile('w', suffix='.lua', delete=False, encoding='utf-8') as f:
        f.write(script)
        path = f.name
    try:
        args = [luac, '-l', '-l', '-p', path] if full else [luac, '-p', path]
        run = subprocess.run(args, capture_output=True, text=True)
    finally:
        os.unlink(path)
    if run.returncode != 0:
        return None, run.stderr.strip().replace(path, '<script>')
    return run.stdout.split('\n'), None


def check(label, script, luac):
    lines = script.split('\n')
    blocks = blocks_of(lines)
    if not blocks:
        return []
    out, error = listing(luac, script)
    if error:
        return ['%s: %s' % (label, error)]

    main_pc_line = {}
    main_locals = []
    env_reads = []  # (line, name)
    in_main = False
    section = None
    for row in out:
        h = HEADER.match(row)
        if h:
            in_main = h.group(1) == 'main'
            section = 'code'
            continue
        if LOCALS.match(row):
            section = 'locals'
            continue
        if row.startswith('constants') or row.startswith('upvalues'):
            section = 'other'
            continue
        if section == 'code':
            m = INSTR.match(row)
            if not m:
                continue
            pc, line, op, rest = int(m.group(1)), int(m.group(2)), m.group(3), m.group(4)
            if in_main:
                main_pc_line[pc] = line
            if op in ('GETTABUP', 'SETTABUP'):
                e = ENV_NAME.search(rest)
                if e:
                    env_reads.append((line, e.group(1)))
        elif section == 'locals' and in_main:
            parts = row.split()
            if len(parts) == 4 and parts[0].isdigit():
                main_locals.append((parts[1], int(parts[2]), int(parts[3])))

    last_pc = max(main_pc_line)

    def line_at(pc):
        while pc > 0 and pc not in main_pc_line:
            pc -= 1
        return main_pc_line.get(pc, 0)

    def block_index(line):
        """The innermost block holding the line."""
        found = None
        for i, (_, start, end) in enumerate(blocks):
            if start <= line <= end and (found is None or start >= blocks[found][1]):
                found = i
        return found

    def declared_at_top(name, block):
        _, start, end = block
        pattern = re.compile(r'^local\s+(?:function\s+)?' + re.escape(name) + r'\b')
        return any(pattern.match(lines[n - 1]) for n in range(start, end + 1))

    # File-level locals: declared in a block and alive until its `end`.
    file_locals = {}  # name -> [block index]
    for name, start, end in main_locals:
        if name.startswith('('):
            continue
        # A local's range starts at the instruction after its declaration,
        # which can already sit in the next file's block: place it by the
        # instruction that declared it.
        i = block_index(line_at(max(start - 1, 0)))
        if i is None:
            continue
        # Lua 5.5's luac ends a local's range at its last use, so a module
        # table nobody reads inside its own file (`local zonex = {...}`)
        # looks short-lived: a declaration at column 0 of its block is
        # file-level too.
        if end > last_pc or line_at(end) >= blocks[i][2] or declared_at_top(name, blocks[i]):
            file_locals.setdefault(name, []).append(i)

    # A read of a name that a block, closed above the read, held as a local:
    # without the blocks that read reached the local; now it reads a global.
    problems = []
    for line, name in env_reads:
        for i in file_locals.get(name, []):
            if blocks[i][2] < line:
                problems.append('%s: line %d reads global "%s", a file-level local of %s'
                                % (label, line, name, blocks[i][0]))
    return problems


def main(argv):
    if len(argv) != 2:
        sys.exit(__doc__)
    luac = find_luac()
    with open(argv[1], encoding='utf-8') as f:
        save = json.load(f)
    tts_luac = os.environ.get('TTS_LUAC')
    if tts_luac and not shutil.which(tts_luac):
        sys.exit('check_include_scopes: TTS_LUAC=%s not found' % tts_luac)
    problems, checked, compiled = [], 0, 0
    # The same script text recurs (copies of an object): checked once, its
    # problems reported under each label.
    seen = {}
    for label, script in scripts(save):
        if 'do -- scope: ' in script:
            checked += 1
        if tts_luac:
            compiled += 1
        if script not in seen:
            found = []
            if 'do -- scope: ' in script:
                found.extend(check('{label}', script, luac))
            if tts_luac:
                _, error = listing(shutil.which(tts_luac), script, full=False)
                if error:
                    found.append('{label} (Lua 5.2, as TTS): %s' % error)
            seen[script] = found
        problems.extend(p.replace('{label}', label, 1) for p in seen[script])
    if tts_luac:
        print('check_include_scopes: %d scripts compiled as Lua 5.2 by %s' % (compiled, tts_luac))
    for p in problems:
        print(p)
    print('check_include_scopes: %d scripts checked, %d problem(s)' % (checked, len(problems)))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
